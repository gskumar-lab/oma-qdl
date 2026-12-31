#include "cli.h"

#include "backend.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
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

    if (command == "logs") {
        if (args.contains("--clear")) {
            backend.clearTroubleshootingLog();
            return print(QJsonObject{{"ok", true}, {"cleared", true}, {"path", backend.logFilePath()}});
        }
        QJsonArray lines;
        QFile file(backend.logFilePath());
        if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
            while (!file.atEnd()) {
                const QString line = QString::fromUtf8(file.readLine()).trimmed();
                if (!line.isEmpty())
                    lines.append(line);
            }
        }
        return print(QJsonObject{{"ok", true}, {"data", QJsonObject{{"path", backend.logFilePath()}, {"lines", lines}}}});
    }

    if (command == "deps") {
        const QString sub = args.value(0);
        if (sub.isEmpty() || sub == "status" || sub == "verify") {
            backend.verifyDependencies();
            return print(backend.dependencyReport());
        }
        if (sub == "install") {
#ifdef Q_OS_WIN
            backend.verifyDependencies();
            const QVariantList deps = backend.dependencies();
            bool needAria2 = false, needYtdlp = false, needFfmpeg = false;
            for (const QVariant &v : deps) {
                const QVariantMap m = v.toMap();
                const QString id = m.value("id").toString();
                const bool ok = m.value("installed").toBool() && !m.value("outdated").toBool();
                if (id == "aria2c" && !ok) needAria2 = true;
                if (id == "yt-dlp" && !ok) needYtdlp = true;
                if (id == "ffmpeg" && !ok) needFfmpeg = true;
            }
            if (needAria2 || needYtdlp || needFfmpeg) {
                const QString ps = Backend::windowsDepsInstallerScript(
                    Backend::managedBinDir(), needAria2, needYtdlp, needFfmpeg);
                QProcess process;
                process.setProcessChannelMode(QProcess::MergedChannels);
                process.start(QStringLiteral("powershell.exe"),
                              {QStringLiteral("-NoProfile"), QStringLiteral("-NonInteractive"),
                               QStringLiteral("-ExecutionPolicy"), QStringLiteral("Bypass"),
                               QStringLiteral("-Command"), ps});
                if (!process.waitForStarted(3000))
                    return fail("Could not start PowerShell installer");
                if (!process.waitForFinished(-1))
                    return fail("Dependency installer did not finish");
                if (process.exitCode() != 0) {
                    const QString output = QString::fromUtf8(process.readAll()).trimmed();
                    return fail(output.isEmpty() ? "Dependency installation failed" : output);
                }
            }
            backend.verifyDependencies();
            return print(backend.dependencyReport());
#else
            const QString program = backend.scriptPath();
            if (program.isEmpty())
                return fail("The downloader script is not installed");
            QProcess process;
            process.setProcessChannelMode(QProcess::MergedChannels);
            process.start("bash", QStringList{program, "--install-deps", "--yes"});
            if (!process.waitForStarted(3000))
                return fail("Could not start dependency installer");
            if (!process.waitForFinished(-1))
                return fail("Dependency installer did not finish");
            if (process.exitCode() != 0) {
                const QString output = QString::fromUtf8(process.readAll()).trimmed();
                return fail(output.isEmpty() ? "Dependency installation failed" : output);
            }
            backend.verifyDependencies();
            return print(backend.dependencyReport());
#endif
        }
        return fail("Unknown deps subcommand: " + sub);
    }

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
