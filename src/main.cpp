// simple-download-manager — a small desktop window for Simple Download Manager.

#include <QAction>
#include <QApplication>
#include <QCoreApplication>
#include <QDir>
#include <QIcon>
#include <QLocalServer>
#include <QLocalSocket>
#include <QMenu>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSystemTrayIcon>
#include <QUrl>
#include <cstdio>

#include "backend.h"
#include "cli.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    // Read argv directly: QCoreApplication::arguments() is empty before the
    // application object exists, which would misroute --version to the GUI.
    QStringList arguments;
    for (int i = 0; i < argc; ++i) {
        const QString arg = QString::fromLocal8Bit(argv[i]);
        if (i > 0 && (arg == QLatin1String("--debug") || arg == QLatin1String("-d"))) {
            qputenv("SDM_DEBUG", "1");
            continue;
        }
        arguments << arg;
    }
    const QString first = arguments.value(1);
    const QString uriArg = first.startsWith(QStringLiteral("simple-download-manager://"), Qt::CaseInsensitive)
                               ? first
                               : (first == QLatin1String("open") &&
                                  arguments.value(2).startsWith(QStringLiteral("simple-download-manager://"), Qt::CaseInsensitive)
                                      ? arguments.value(2)
                                      : QString());
    const bool graphical = first.isEmpty() || first == "open" || !uriArg.isEmpty();

    if (first == "-v" || first == "--version") {
        std::fputs("simple-download-manager 1.5.2\n", stdout);
        return 0;
    }
    if (first == "-h" || first == "--help") {
        std::fputs(
            "Usage: simple-download-manager [open | COMMAND] ...\n"
            "\n"
            "  open                    Show the window (default)\n"
            "  active | queue          List downloads as JSON\n"
            "  history | completed     List log entries as JSON\n"
            "  snapshot                All lists and the speed limit in one call\n"
            "  history-clear LINE | completed-clear LINE\n"
            "  add URL                 Queue a standard download\n"
            "  media URL [flags]       Queue media: --playlist --video ID --audio ID\n"
            "                          --subs --chapters --description --dir PATH\n"
            "  formats URL [--playlist]\n"
            "  pause ID | resume ID | cancel ID\n"
            "  retry KIND VALUE | clear KIND VALUE\n"
            "  limit | setlimit SPEED\n"
            "  deps [verify | install] Check or install runtime dependencies\n"
            "  logs [--clear]          Show or clear troubleshooting logs\n"
            "  skill install           Install the agent skill\n"
            "\n"
            "Add --json to any command to be explicit; output is always JSON.\n"
            "Pass --debug (or SDM_DEBUG=1) to print debug logs to stderr.\n",
            stdout);
        return 0;
    }

    // Headless commands never need a Wayland connection.
    if (!graphical) {
        qputenv("QT_QPA_PLATFORM", "offscreen");
        QCoreApplication app(argc, argv);
        Backend backend;
        return runCli(backend, arguments.mid(1));
    }

    // Keep the application object alive until every QObject with Qt-owned
    // state — especially the QML engine and its shortcuts — has been destroyed.
    QApplication app(argc, argv);
    app.setApplicationName("simple-download-manager");
    app.setApplicationVersion("1.5.2");
#ifndef Q_OS_WIN
    app.setDesktopFileName("simple-download-manager");
#endif
    const QIcon appIcon = QIcon::fromTheme("simple-download-manager", QIcon(":/simple-download-manager.svg"));
    app.setWindowIcon(appIcon);
    QQuickStyle::setStyle("Material");

    const QString serverName = Backend::singleInstanceServerName();
    if (qEnvironmentVariableIsEmpty("SDM_ALLOW_MULTI_INSTANCE")) {
        QLocalSocket probe;
        probe.connectToServer(serverName);
        if (probe.waitForConnected(250)) {
            const QByteArray payload = (uriArg.isEmpty() ? QStringLiteral("SHOW") : uriArg).toUtf8();
            probe.write(payload);
            probe.flush();
            probe.waitForBytesWritten(250);
            probe.disconnectFromServer();
            return 0;
        }
    }

    Translator translator;
    app.installTranslator(&translator);

    Backend backend;
#ifdef Q_OS_WIN
    Backend::registerWindowsUriScheme(QCoreApplication::applicationFilePath());
#endif
    Theme theme;
#ifndef Q_OS_WIN
    theme.setFollowOmarchy(QDir(QDir::homePath() + QStringLiteral("/.local/state/omarchy/current")).exists());
#endif
    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    auto *mainWindow = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    auto showWindow = [mainWindow]() {
        if (!mainWindow)
            return;
        mainWindow->show();
        mainWindow->raise();
        mainWindow->requestActivate();
    };

    QLocalServer instanceServer;
    if (qEnvironmentVariableIsEmpty("SDM_ALLOW_MULTI_INSTANCE")) {
        QLocalServer::removeServer(serverName);
        if (instanceServer.listen(serverName)) {
            QObject::connect(&instanceServer, &QLocalServer::newConnection, &app, [&]() {
                while (QLocalSocket *client = instanceServer.nextPendingConnection()) {
                    QObject::connect(client, &QLocalSocket::readyRead, &app, [client, &backend, showWindow]() {
                        const QString msg = QString::fromUtf8(client->readAll()).trimmed();
                        if (msg.startsWith(QStringLiteral("simple-download-manager://"), Qt::CaseInsensitive))
                            backend.handleUri(msg);
                        showWindow();
                        client->disconnectFromServer();
                    });
                    QObject::connect(client, &QLocalSocket::disconnected, client, &QObject::deleteLater);
                }
            });
        }
    }

    QSystemTrayIcon *trayIcon = nullptr;
    if (QSystemTrayIcon::isSystemTrayAvailable()) {
        trayIcon = new QSystemTrayIcon(appIcon, &app);
        trayIcon->setToolTip(QStringLiteral("Simple Download Manager"));
        auto *trayMenu = new QMenu();
        QObject::connect(&app, &QCoreApplication::aboutToQuit, trayMenu, &QObject::deleteLater);
        QAction *showAction = trayMenu->addAction(QObject::tr("Show Window"));
        QAction *quitAction = trayMenu->addAction(QObject::tr("Quit"));
        QObject::connect(showAction, &QAction::triggered, &app, showWindow);
        QObject::connect(quitAction, &QAction::triggered, &app, &QCoreApplication::quit);
        trayIcon->setContextMenu(trayMenu);
        QObject::connect(trayIcon, &QSystemTrayIcon::activated, &app, [showWindow](QSystemTrayIcon::ActivationReason reason) {
            if (reason == QSystemTrayIcon::Trigger || reason == QSystemTrayIcon::DoubleClick)
                showWindow();
        });
        trayIcon->show();

        QObject::connect(&backend, &Backend::taskFinished, trayIcon, [trayIcon](const QString &text) {
#ifdef Q_OS_WIN
            trayIcon->showMessage(QObject::tr("Download completed"), Backend::logValue(text),
                                  QSystemTrayIcon::Information, 5000);
#else
            if (qEnvironmentVariable("SDM_NATIVE_ENGINE") == QStringLiteral("1")) {
                trayIcon->showMessage(QObject::tr("Download completed"), Backend::logValue(text),
                                      QSystemTrayIcon::Information, 5000);
            }
#endif
        });
    }

    if (!uriArg.isEmpty())
        backend.handleUri(uriArg);

    return app.exec();
}
