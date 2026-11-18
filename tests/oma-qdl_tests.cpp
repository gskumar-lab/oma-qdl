#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "theme.h"
#include "translator.h"

class OmaQdlTests : public QObject {
    Q_OBJECT

private slots:
    void backendReadsTheHeadlessApi()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString body = R"sh(#!/bin/sh
case "$2" in
  active) echo '{"ok":true,"data":[{"id":"GID1","kind":"aria2","name":"movie.mkv","progress":42,"speed":100,"eta":"1m","state":"active","info":"Downloading","total":1024,"completed":430,"error":""}]}' ;;
  queue) echo '{"ok":true,"data":[{"id":"ytjob","kind":"ytjob","label":"job_x","detail":"url","job":"/tmp/job_x"}]}' ;;
  limit) echo '{"ok":true,"data":{"limit":"2M"}}' ;;
  history) echo '{"ok":true,"data":[{"text":"a past download"}]}' ;;
  completed) echo '{"ok":true,"data":[{"text":"a finished download"}]}' ;;
  *) echo '{"ok":true}' ;;
esac
)sh";
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("OMA_QDL_SCRIPT", script.toUtf8());

        Backend backend;
        QCOMPARE(backend.active().size(), 1);
        QCOMPARE(backend.queue().size(), 1);
        QCOMPARE(backend.history().size(), 1);
        QCOMPARE(backend.completed().size(), 1);
        QCOMPARE(backend.speedLimit(), QString("2M"));
        const QVariantMap task = backend.active().first().toMap();
        QCOMPARE(task.value("total").toInt(), 1024);
        QCOMPARE(task.value("state").toString(), QString("active"));
        QCOMPARE(task.value("info").toString(), QString("Downloading"));

        backend.add("https://example.com/file.iso");
        QCOMPARE(backend.status(), QString("Download queued"));
        qunsetenv("OMA_QDL_SCRIPT");
    }

    void backendShowsErrorsInTheWindow()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString body = R"sh(#!/bin/sh
if [ "$2" = "pause" ]; then echo 'boom' >&2; exit 1; fi
case "$2" in
  active|queue|history|completed) echo '{"ok":true,"data":[]}' ;;
  limit) echo '{"ok":true,"data":{"limit":"0"}}' ;;
  *) echo '{"ok":true}' ;;
esac
)sh";
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("OMA_QDL_SCRIPT", script.toUtf8());

        Backend backend;
        backend.pause("GID1");
        QCOMPARE(backend.status(), QString("Error: boom"));
        qunsetenv("OMA_QDL_SCRIPT");
    }

    void backendFetchesFormatsAndMediaOptions()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh"), argsFile = dir.filePath("args.txt");
        const QString body = R"sh(#!/bin/sh
case "$2" in
  active|queue|history|completed) echo '{"ok":true,"data":[]}' ;;
  limit) echo '{"ok":true,"data":{"limit":"0"}}' ;;
  formats) echo '{"ok":true,"data":[{"id":"248","kind":"video","label":"1080p"},{"id":"140","kind":"audio","label":"audio only"}]}' ;;
  media_options) printf '%s\n' "$@" > ')sh" + argsFile + R"sh('; echo '{"ok":true}' ;;
  *) echo '{"ok":true}' ;;
esac
)sh";
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("OMA_QDL_SCRIPT", script.toUtf8());

        Backend backend;
        const QString url = "https://example.org/watch?v=1";

        QCOMPARE(backend.formats(url, true).size(), 2);

        QSignalSpy ready(&backend, &Backend::formatsReady);
        backend.fetchFormats(url, false);
        QTRY_COMPARE(ready.count(), 1);
        const QVariantList asyncFormats = ready.takeFirst().at(0).value<QVariantList>();
        QCOMPARE(asyncFormats.size(), 2);
        QCOMPARE(asyncFormats.at(0).toMap().value("id").toString(), QString("248"));

        backend.addMediaOptions(url, true, "248", "140", true, true, false, "~/Movies");
        QCOMPARE(backend.status(), QString("Media download started"));

        QFile file(argsFile);
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QStringList args = QString::fromUtf8(file.readAll()).trimmed().split('\n');
        QCOMPARE(args, QStringList({"--json", "media_options", url, "true", "248", "140",
                                    "true", "true", "false", "~/Movies"}));
        qunsetenv("OMA_QDL_SCRIPT");
    }

    void backendSupportsBatchManagement()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh"), actionsFile = dir.filePath("actions.txt");
        const QString body = R"sh(#!/bin/sh
case "$2" in
  active|queue|history|completed) echo '{"ok":true,"data":[]}' ;;
  limit) echo '{"ok":true,"data":{"limit":"0"}}' ;;
  pause|resume|cancel|retry|clear|history_clear|completed_clear)
    printf '%s\n' "$*" >> ')sh" + actionsFile + R"sh('
    echo '{"ok":true}'
    ;;
  *) echo '{"ok":true}' ;;
esac
)sh";
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("OMA_QDL_SCRIPT", script.toUtf8());

        Backend backend;
        backend.pauseMany({"GID1", "GID2"});
        backend.resumeMany({"YTDLP-9"});
        backend.cancelMany({"GID3"});
        backend.retryItems({"ytjob", "canceled"}, {"/tmp/job_x", "https://example.org/a"});
        backend.clearItems({"error"}, {"GID4"});
        backend.clearHistory({"h1", "h2"});
        backend.clearCompleted({"c1"});

        QCOMPARE(backend.status(), QString("Completed cleared"));

        QFile file(actionsFile);
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QStringList calls = QString::fromUtf8(file.readAll()).trimmed().split('\n');
        QCOMPARE(calls, QStringList({
            "--json pause GID1",
            "--json pause GID2",
            "--json resume YTDLP-9",
            "--json cancel GID3",
            "--json retry ytjob /tmp/job_x",
            "--json retry canceled https://example.org/a",
            "--json clear error GID4",
            "--json history_clear h1",
            "--json history_clear h2",
            "--json completed_clear c1"
        }));
        qunsetenv("OMA_QDL_SCRIPT");
    }

    void backendAnnouncesNewCompletedEntries()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString response = dir.filePath("completed.json");
        QVERIFY(write(response, "{\"ok\":true,\"data\":[{\"text\":\"old item\"}]}\n"));

        QFile file(script);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("#!/bin/sh\n"
                   "case \"$2\" in\n"
                   "  active|queue|history) echo '{\"ok\":true,\"data\":[]}';;\n"
                   "  limit) echo '{\"ok\":true,\"data\":{\"limit\":\"0\"}}';;\n"
                   "  completed) cat '" + response.toUtf8() + "';;\n"
                   "  *) echo '{\"ok\":true}';;\n"
                   "esac\n");
        file.close();
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("OMA_QDL_SCRIPT", script.toUtf8());

        Backend backend;
        QSignalSpy finished(&backend, &Backend::taskFinished);
        QVERIFY(write(response, "{\"ok\":true,\"data\":[{\"text\":\"old item\"},{\"text\":\"new item\"}]}\n"));
        backend.refresh();
        QCOMPARE(finished.count(), 1);
        QCOMPARE(finished.takeFirst().at(0).toString(), QString("new item"));
        qunsetenv("OMA_QDL_SCRIPT");
    }

    void themeFallsBack()
    {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QString("black"));
    }

    void themeReadsAccent()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        QVERIFY(write(dir.path() + "/theme/colors.toml", "accent = \"#112233\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#112233"));
        QCOMPARE(theme.accentForeground(), QString("white"));
    }

    void themeFollowsHyprlandRounding()
    {
        QTemporaryDir dir;
        const QString response = dir.filePath("response.json"), command = dir.filePath("hyprctl");
        auto writeCommand = [&] {
            return write(command, "#!/bin/sh\ncat '" + response.toUtf8() + "'\n");
        };
        QVERIFY(writeCommand());
        QVERIFY(QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        QVERIFY(write(response, "{\"int\":0}"));

        Theme theme(dir.path(), nullptr, command);
        QCOMPARE(theme.radius(), 0);
        QVERIFY(write(response, "{\"int\":6}"));
        QTRY_COMPARE(theme.radius(), 6);
    }

    void translatorFallsBackToEnglish()
    {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile()
    {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorPicksPluralForms()
    {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n active": {"one": "%n active", "other": "%n active"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n active": {"one": "%n активен", "few": "%n активных", "many": "%n активных", "other": "%n активна"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n active", nullptr, 21), QString("%n активен"));
        QCOMPARE(translator.translate("Main", "%n active", nullptr, 22), QString("%n активных"));
        QCOMPARE(Translator::pluralCategory("ar", 11), QString("many"));
        QCOMPARE(Translator::pluralCategory("ja", 1), QString("other"));
    }

private:
    static bool write(const QString &path, const QByteArray &contents)
    {
        QFile file(path);
        return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
    }
};

QTEST_MAIN(OmaQdlTests)
#include "oma-qdl_tests.moc"
