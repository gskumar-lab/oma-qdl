// simple-download-manager — a small desktop window for Simple Download Manager.

#include <QCoreApplication>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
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
    for (int i = 0; i < argc; ++i)
        arguments << QString::fromLocal8Bit(argv[i]);
    const QString first = arguments.value(1);
    const bool graphical = first.isEmpty() || first == "open";

    if (first == "-v" || first == "--version") {
        std::fputs("simple-download-manager 1.3.3\n", stdout);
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
            "  skill install           Install the agent skill\n"
            "\n"
            "Add --json to any command to be explicit; output is always JSON.\n",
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
    QGuiApplication app(argc, argv);
    app.setApplicationName("simple-download-manager");
    app.setApplicationVersion("1.3.3");
    app.setDesktopFileName("simple-download-manager");
    app.setWindowIcon(QIcon::fromTheme("simple-download-manager", QIcon(":/simple-download-manager.svg")));
    QQuickStyle::setStyle("Material");

    Translator translator;
    app.installTranslator(&translator);

    Backend backend;
    Theme theme;
    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    return app.exec();
}
