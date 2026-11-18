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
        return fail("Missing command. Try 'oma-qdl open' for the window.");

    const QString command = args.takeFirst();

    if (command == "skill" && args.value(0) == "install") {
        const QString contents = readBundledSkill();
        if (contents.isEmpty())
            return fail("The bundled agent skill is missing");

        const QString directory = QDir::homePath() + "/.agents/skills/oma-qdl";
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
    else if (command == "completed" || command == "active" || command == "history" || command == "limit")
        scriptArgs[1] = command;
    else if (command == "add" || command == "media" || command == "pause" || command == "resume" ||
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
