// oma-qdl — a small desktop window for the Quick Downloader script.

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
        std::fputs("oma-qdl 1.1.0\n", stdout);
        return 0;
    }
    if (first == "-h" || first == "--help") {
        std::fputs(
            "Usage: oma-qdl [open | COMMAND] ...\n"
            "\n"
            "  open                    Show the window (default)\n"
            "  active | queue          List downloads as JSON\n"
            "  history | completed     List log entries as JSON\n"
            "  add URL                 Queue a standard download\n"
            "  media URL [flags]       Queue media: --playlist --video ID --audio ID\n"
            "                          --subs --chapters --description --dir PATH\n"
            "  formats URL [--playlist]\n"
            "  pause ID | resume ID | cancel ID\n"
            "  retry KIND VALUE | clear KIND VALUE\n"
            "  limit | setlimit SPEED\n"
            "  skill install           Install the agent skill\n"
            "\n"
            "Add --json to any command to be explicit; output is always JSON.\n",
            stdout);
        return 0;
    }

    // Headless commands never need a Wayland connection.
    if (!graphical)
        qputenv("QT_QPA_PLATFORM", "offscreen");

    QCoreApplication *core = graphical
        ? static_cast<QCoreApplication *>(new QGuiApplication(argc, argv))
        : new QCoreApplication(argc, argv);

    Backend backend;

    if (!graphical) {
        const int result = runCli(backend, arguments.mid(1));
        delete core;
        return result;
    }

    auto *app = static_cast<QGuiApplication *>(core);
    app->setApplicationName("oma-qdl");
    app->setApplicationVersion("1.1.0");
    app->setDesktopFileName("oma-qdl");
    app->setWindowIcon(QIcon::fromTheme("oma-qdl"));
    QQuickStyle::setStyle("Material");

    Translator translator;
    app->installTranslator(&translator);

    Theme theme;
    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty()) {
        delete core;
        return 1;
    }

    const int result = app->exec();
    delete core;
    return result;
}
