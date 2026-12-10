#include "cli.h"

#include "backend.h"

#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <cstdio>

namespace {

QString readBundledSkill() {
    QFile file(":/agent-skill.md");
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(file.readAll());
}

int print(const QJsonObject &object) {
    std::fputs(QJsonDocument(object).toJson(QJsonDocument::Indented).constData(), stdout);
    return 0;
}

int fail(const QString &message) {
    std::fputs(qPrintable(message + "\n"), stderr);
    return 1;
}

} // namespace

int runCli(Backend &backend, const QStringList &arguments) {
    QStringList args = arguments;
    args.removeAll("--json");
    if (args.isEmpty())
        return fail("Missing command. Try 'simple-download-manager open' for the window.");

    const QString command = args.takeFirst();

    if (command == "skill" && args.value(0) == "install") {
        const QString contents = readBundledSkill();
        if (contents.isEmpty())
            return fail("The bundled agent skill is missing");

        const QString directory = QDir::homePath() + "/.agents/skills/simple-download-manager";
        if (!QDir().mkpath(directory))
            return fail("Could not create " + directory);

        const QString path = directory + "/SKILL.md";
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(contents.toUtf8()) != contents.toUtf8().size())
            return fail("Could not write " + path);
        if (!file.commit())
            return fail("Could not save " + path);

        return print(QJsonObject{{"ok", true}, {"path", path}});
    }

    QStringList scriptArgs{"--json", command};
    if (command == "queue")
        scriptArgs[1] = "queue";
    else if (command == "completed" || command == "active" || command == "history" ||
             command == "limit" || command == "snapshot")
        scriptArgs[1] = command;
    else if (command == "formats") {
        if (args.isEmpty())
            return fail("formats needs a URL");
        const QString playlist = args.contains("--playlist") ? "true" : "false";
        scriptArgs = {"--json", "formats", args.first(), playlist};
    } else if (command == "media") {
        if (args.isEmpty())
            return fail("media needs a URL");
        QString playlist = "false", video, audio, subtitles = "false", chapters = "false", description = "false", directory;
        for (int i = 1; i < args.size(); ++i) {
            const QString flag = args.at(i);
            if (flag == "--playlist") playlist = "true";
            else if (flag == "--subs") subtitles = "true";
            else if (flag == "--chapters") chapters = "true";
            else if (flag == "--description") description = "true";
            else if (flag == "--video" || flag == "--audio" || flag == "--dir") {
                if (++i >= args.size())
                    return fail(flag + " needs a value");
                if (flag == "--video") video = args.at(i);
                else if (flag == "--audio") audio = args.at(i);
                else directory = args.at(i);
            } else {
                return fail("Unknown media option: " + flag);
            }
        }
        scriptArgs = {"--json", "media_options", args.first(), playlist, video, audio,
                      subtitles, chapters, description, directory};
    } else if (command == "history-clear" || command == "completed-clear") {
        if (args.isEmpty())
            return fail(command + " needs a line");
        scriptArgs = {"--json", command == "history-clear" ? "history_clear"
                                                          : "completed_clear", args.first()};
    } else if (command == "add" || command == "pause" || command == "resume" ||
               command == "cancel" || command == "retry" || command == "clear" || command == "setlimit") {
        const int expected = command == "retry" || command == "clear" ? 2 : 1;
        if (args.size() < expected)
            return fail(command + " needs " + QString::number(expected) + " argument(s)");
        scriptArgs.append(args.mid(0, expected));
    } else {
        return fail("Unknown command: " + command);
    }

    QString error;
    const QJsonObject result = backend.command(scriptArgs, &error);
    if (!error.isEmpty())
        return fail(error);
    if (result.isEmpty())
        return fail("No response from the downloader script");
    return print(result);
}
