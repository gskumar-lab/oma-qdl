#include <QClipboard>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTimer>
#include <QUrl>
#include <QtTest>
#include <cstdio>

#include <QJsonDocument>
#include "backend.h"
#include "engine.h"
#include "theme.h"
#include "translator.h"

class SimpleDownloadManagerTests : public QObject {
    Q_OBJECT

    static void collectItems(QQuickItem *item, const QString &name, QList<QQuickItem *> *out)
    {
        if (!item)
            return;
        if (item->objectName() == name)
            out->append(item);
        const QList<QQuickItem *> children = item->childItems();
        for (QQuickItem *child : children)
            collectItems(child, name, out);
    }

    static QList<QQuickItem *> itemsNamed(QQuickItem *root, const QString &name)
    {
        QList<QQuickItem *> result;
        collectItems(root, name, &result);
        return result;
    }

    static QQuickItem *itemNamed(QQuickItem *root, const QString &name)
    {
        const QList<QQuickItem *> found = itemsNamed(root, name);
        return found.isEmpty() ? nullptr : found.first();
    }

    static QStringList textsNamed(QQuickItem *root, const QString &name)
    {
        QStringList result;
        const QList<QQuickItem *> found = itemsNamed(root, name);
        for (QQuickItem *item : found)
            result << item->property("text").toString();
        return result;
    }

    static void click(QQuickItem *item)
    {
        QVERIFY(item);
        QVERIFY(QMetaObject::invokeMethod(item, "clicked"));
        QTest::qWait(50);
    }

private slots:
    void backendReadsTheHeadlessApi()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString body = R"sh(#!/bin/sh
case "$2" in
  snapshot) echo '{"ok":true,"data":{"active":[{"id":"GID1","kind":"aria2","name":"movie.mkv","progress":42,"speed":100,"eta":"1m","state":"active","info":"Downloading","total":1024,"completed":430,"error":""}],"queue":[{"id":"ytjob","kind":"ytjob","label":"job_x","detail":"url","job":"/tmp/job_x"}],"limit":"2M","history":[{"text":"a past download"}],"completed":[{"text":"a finished download","path":"/tmp/a.mkv"}]}}' ;;
  *) echo '{"ok":true}' ;;
esac
)sh";
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Backend backend;
        QTRY_COMPARE(backend.active().size(), 1);
        QCOMPARE(backend.queue().size(), 1);
        QCOMPARE(backend.history().size(), 1);
        QCOMPARE(backend.completed().size(), 1);
        QCOMPARE(backend.completed().first().toMap().value("path").toString(), QString("/tmp/a.mkv"));
        QCOMPARE(backend.speedLimit(), QString("2M"));
        const QVariantMap task = backend.active().first().toMap();
        QCOMPARE(task.value("total").toInt(), 1024);
        QCOMPARE(task.value("state").toString(), QString("active"));
        QCOMPARE(task.value("info").toString(), QString("Downloading"));

        backend.add("https://example.com/file.iso");
        QCOMPARE(backend.status(), QString("Download queued"));
        qunsetenv("SDM_SCRIPT");
    }

    void backendRefreshesWithOneSnapshot()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString calls = dir.filePath("calls.txt");
        const QString body = R"sh(#!/bin/sh
case "$2" in
  snapshot)
    printf '%s\n' "$*" >> )sh" + calls + R"sh(
    echo '{"ok":true,"data":{"active":[{"id":"GID1"}],"queue":[{"id":"GID2"}],"limit":"1048576","history":[{"text":"h"}],"completed":[{"text":"c"}]}}'
    ;;
  *) printf 'unexpected: %s\n' "$*" >> )sh" + calls + R"sh( ;;
esac
)sh";
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Backend backend;
        QTRY_COMPARE(backend.active().size(), 1);
        QCOMPARE(backend.queue().size(), 1);
        QCOMPARE(backend.history().size(), 1);
        QCOMPARE(backend.completed().size(), 1);
        QCOMPARE(backend.speedLimit(), QString("1048576"));

        backend.refresh();
        QTRY_VERIFY_WITH_TIMEOUT([&] {
            QFile file(calls);
            return file.open(QIODevice::ReadOnly) && file.readAll().count("--json snapshot") >= 2;
        }(), 3000);

        QFile file(calls);
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QStringList lines = QString::fromUtf8(file.readAll()).split('\n', Qt::SkipEmptyParts);
        QCOMPARE(lines, QStringList({"--json snapshot", "--json snapshot"}));
        qunsetenv("SDM_SCRIPT");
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
        qputenv("SDM_SCRIPT", script.toUtf8());

        Backend backend;
        backend.pause("GID1");
        QCOMPARE(backend.status(), QString("Error: boom"));
        qunsetenv("SDM_SCRIPT");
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
        qputenv("SDM_SCRIPT", script.toUtf8());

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
        qunsetenv("SDM_SCRIPT");
    }

    void backendIgnoresSupersededFormatRequests()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString body = R"sh(#!/bin/sh
case "$2" in
  snapshot) echo '{"ok":true,"data":{"active":[],"queue":[],"limit":"0","history":[],"completed":[]}}' ;;
  formats)
    if [ "$3" = "slow" ]; then
      sleep 2
      echo '{"ok":true,"data":[{"id":"slow","kind":"video"}]}'
    else
      echo '{"ok":true,"data":[{"id":"fast","kind":"video"}]}'
    fi
    ;;
  *) echo '{"ok":true}' ;;
esac
)sh";
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Backend backend;
        QSignalSpy ready(&backend, &Backend::formatsReady);
        QSignalSpy failed(&backend, &Backend::formatsFailed);

        backend.fetchFormats("slow", false);
        QTest::qWait(100);
        backend.fetchFormats("fast", false);

        QTRY_COMPARE_WITH_TIMEOUT(ready.count(), 1, 5000);
        // Cancelling the first request must not report it as a failure for the
        // second one, and must not clear the formats that arrive later.
        QCOMPARE(failed.count(), 0);
        const QVariantList formats = ready.takeFirst().at(0).value<QVariantList>();
        QCOMPARE(formats.size(), 1);
        QCOMPARE(formats.first().toMap().value("id").toString(), QString("fast"));
        qunsetenv("SDM_SCRIPT");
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
        qputenv("SDM_SCRIPT", script.toUtf8());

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
        qunsetenv("SDM_SCRIPT");
    }

    void backendAnnouncesNewCompletedEntries()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString response = dir.filePath("completed.json");
        QVERIFY(write(response, "[{\"text\":\"old item\"}]"));

        QFile file(script);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("#!/bin/sh\n"
                   "case \"$2\" in\n"
                   "  snapshot) printf '{\"ok\":true,\"data\":{\"active\":[],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":';"
                   " cat '" + response.toUtf8() + "'; printf '}}\\n';;\n"
                   "  *) echo '{\"ok\":true}';;\n"
                   "esac\n");
        file.close();
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Backend backend;
        // Let the first snapshot establish the baseline before a new entry appears.
        QTRY_COMPARE(backend.completed().size(), 1);
        QSignalSpy finished(&backend, &Backend::taskFinished);
        QVERIFY(write(response, "[{\"text\":\"old item\"},{\"text\":\"new item\"}]"));
        backend.refresh();
        QTRY_COMPARE(finished.count(), 1);
        QCOMPARE(finished.takeFirst().at(0).toString(), QString("new item"));
        qunsetenv("SDM_SCRIPT");
    }

    void backendFindsCompletedFilesByName()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        QVERIFY(write(script, "#!/bin/sh\necho '{\"ok\":true,\"data\":{\"active\":[],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}'\n"));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        // The recorded path is missing, so the lookup searches the folders it
        // knows about, including a subfolder of the chosen destination.
        const QString root = dir.filePath("Downloads");
        QVERIFY(QDir().mkpath(root + "/Shows"));
        QVERIFY(write(root + "/Shows/Episode 1.mkv", "video"));
        qputenv("SDM_SEARCH_DIRS", root.toUtf8());

        const QString log = dir.filePath("opens.txt");
        const QString opener = dir.filePath("opener.sh");
        QVERIFY(write(opener, "#!/bin/sh\nprintf '%s\\n' \"$1\" >> \"" + log.toUtf8() + "\"\n"));
        QVERIFY(QFile::setPermissions(opener, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_OPEN", opener.toUtf8());

        Backend backend;
        const QVariantMap item{{"text", QString("2026-11-18 12:00:00 | Episode 1.mkv (+ 2 more)")}};
        backend.openCompleted(item);

        QTRY_VERIFY_WITH_TIMEOUT([&] {
            QFile file(log);
            return file.open(QIODevice::ReadOnly) &&
                   QString::fromUtf8(file.readAll()).trimmed() == root + "/Shows/Episode 1.mkv";
        }(), 3000);

        // Revealing opens the containing folder rather than the file.
        backend.revealCompleted(item);
        QTRY_VERIFY_WITH_TIMEOUT([&] {
            QFile file(log);
            if (!file.open(QIODevice::ReadOnly))
                return false;
            const QStringList lines = QString::fromUtf8(file.readAll()).split('\n', Qt::SkipEmptyParts);
            return !lines.isEmpty() && lines.last() == root + "/Shows";
        }(), 3000);

        // A missing file falls back to copying the log value.
        QGuiApplication::clipboard()->clear();
        backend.copyCompleted({{"text", QString("2026-11-18 12:00:00 | nowhere.iso")}});
        QCOMPARE(QGuiApplication::clipboard()->text(), QString("nowhere.iso"));

        qunsetenv("SDM_OPEN");
        qunsetenv("SDM_SEARCH_DIRS");
        qunsetenv("SDM_SCRIPT");
    }

    void qmlDelegatesShowBackendData()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString body = R"sh(#!/bin/sh
case "$2" in
  snapshot) echo '{"ok":true,"data":{"active":[{"id":"GID1","kind":"aria2","name":"movie.mkv","progress":42,"state":"paused","info":"Downloading"},{"id":"GID2","kind":"aria2","name":"active.mkv","progress":55,"state":"active","info":"Downloading"},{"id":"GID3","kind":"yt","name":"Waiting for metadata…","progress":0,"state":"running","info":"Waiting for metadata…"}],"queue":[{"id":"ytjob","kind":"ytjob","label":"failed-video.mkv","detail":"url","job":"/tmp/job_x"}],"limit":"0","history":[{"text":"a past download"}],"completed":[{"text":"a completed download"}]}}' ;;
  active) echo '{"ok":true,"data":[{"id":"GID1","kind":"aria2","name":"movie.mkv","progress":42,"state":"paused","info":"Downloading"},{"id":"GID2","kind":"aria2","name":"active.mkv","progress":55,"state":"active","info":"Downloading"},{"id":"GID3","kind":"yt","name":"Waiting for metadata…","progress":0,"state":"running","info":"Waiting for metadata…"}]}' ;;
  queue) echo '{"ok":true,"data":[{"id":"ytjob","kind":"ytjob","label":"failed-video.mkv","detail":"url","job":"/tmp/job_x"}]}' ;;
  limit) echo '{"ok":true,"data":{"limit":"0"}}' ;;
  history) echo '{"ok":true,"data":[{"text":"a past download"}]}' ;;
  completed) echo '{"ok":true,"data":[{"text":"a completed download"}]}' ;;
  *) echo '{"ok":true}' ;;
esac
)sh";
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->setWidth(960);
        window->setHeight(680);
        window->show();
        QTest::qWait(300);
        window->grabWindow();

        QQuickItem *content = window->contentItem();
        QVERIFY(content);

        QCOMPARE(backend.active().size(), 3);
        QCOMPARE(textsNamed(content, "activeNameLabel").value(0), QString("movie.mkv"));
        QCOMPARE(textsNamed(content, "activeProgressLabel").value(0), QString("42%"));

        // Every row carries its own status badge. The explicit task state wins
        // over the script's generic `info`, while a specific info string such
        // as "Waiting for metadata…" is preserved.
        QCOMPARE(textsNamed(content, "activeStatusLabel"),
                 QStringList({"Paused", "Downloading", "Waiting for metadata…"}));
        const QStringList details = textsNamed(content, "activeDetailLabel");
        QVERIFY(details.value(0).startsWith("ID: GID1 · "));
        QVERIFY(details.value(1).startsWith("ID: GID2 · "));
        QVERIFY(details.value(2).startsWith("ID: GID3 · "));

        // A running task offers Pause/Cancel; a paused task offers
        // Resume/Cancel. Never show both pause and resume on the same row.
        const QList<QQuickItem *> pauses = itemsNamed(content, "activePauseDirect");
        const QList<QQuickItem *> resumes = itemsNamed(content, "activeResumeDirect");
        const QList<QQuickItem *> cancels = itemsNamed(content, "activeCancelDirect");
        QCOMPARE(pauses.size(), 3);
        QCOMPARE(resumes.size(), 3);
        QCOMPARE(cancels.size(), 3);
        QVERIFY(!pauses.value(0)->isVisible());
        QVERIFY(pauses.value(1)->isVisible());
        QVERIFY(pauses.value(2)->isVisible());
        QVERIFY(resumes.value(0)->isVisible());
        QVERIFY(!resumes.value(1)->isVisible());
        QVERIFY(!resumes.value(2)->isVisible());
        for (QQuickItem *cancel : cancels)
            QVERIFY(cancel->isVisible());

        auto *tabs = itemNamed(content, "tabs");
        QVERIFY(tabs);

        tabs->setProperty("currentIndex", 1);
        QTest::qWait(150);
        window->grabWindow();
        const QStringList queueTitles = textsNamed(content, "queueTitleLabel");
        QVERIFY2(!queueTitles.isEmpty(), "No queue delegate rendered");
        QVERIFY(queueTitles.first().contains("failed-video.mkv"));

        tabs->setProperty("currentIndex", 2);
        QTest::qWait(150);
        window->grabWindow();
        const QStringList historyTexts = textsNamed(content, "historyTextLabel");
        QVERIFY2(!historyTexts.isEmpty(), "No history delegate rendered");
        QVERIFY(historyTexts.first().contains("a past download"));

        tabs->setProperty("currentIndex", 3);
        QTest::qWait(150);
        window->grabWindow();
        const QStringList completedTexts = textsNamed(content, "completedTextLabel");
        QVERIFY2(!completedTexts.isEmpty(), "No completed delegate rendered");
        QVERIFY(completedTexts.first().contains("a completed download"));

        qunsetenv("SDM_SCRIPT");
    }

    void qmlActionsDriveEveryQueue()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString actionsFile = dir.filePath("actions.txt");
        QVERIFY(write(dir.filePath("active.json"), QByteArray(
            "{\"ok\":true,\"data\":[\n"
            "  {\"id\":\"GID1\",\"kind\":\"aria2\",\"name\":\"one.mkv\",\"progress\":10},\n"
            "  {\"id\":\"GID2\",\"kind\":\"yt\",\"name\":\"two.mkv\",\"progress\":20},\n"
            "  {\"id\":\"GID5\",\"kind\":\"yt\",\"name\":\"paused.mkv\",\"progress\":30,\"state\":\"paused\",\"info\":\"Downloading\"}\n"
            "]}\n"
        )));
        QVERIFY(write(dir.filePath("queue.json"), QByteArray(
            "{\"ok\":true,\"data\":[\n"
            "  {\"id\":\"ytjob\",\"kind\":\"ytjob\",\"label\":\"job-video.mkv\",\"detail\":\"https://example.org/watch\",\"job\":\"/tmp/job_x\"},\n"
            "  {\"id\":\"GID3\",\"kind\":\"aria2\",\"label\":\"paused.iso\",\"detail\":\"GID3\"},\n"
            "  {\"id\":\"GID4\",\"kind\":\"error\",\"label\":\"failed.iso\",\"detail\":\"GID4\"},\n"
            "  {\"id\":\"canceled\",\"kind\":\"canceled\",\"label\":\"canceled.iso\",\"detail\":\"https://example.org/canceled.iso\"}\n"
            "]}\n"
        )));
        QVERIFY(write(dir.filePath("limit.json"), QByteArray(
            "{\"ok\":true,\"data\":{\"limit\":\"0\"}}\n"
        )));
        QVERIFY(write(dir.filePath("history.json"), QByteArray(
            "{\"ok\":true,\"data\":[\n"
            "  {\"text\":\"2026-11-18 12:00:00 | https://example.org/a\"},\n"
            "  {\"text\":\"2026-11-18 12:01:00 | https://example.org/b\"}\n"
            "]}\n"
        )));
        const QString videoPath = dir.filePath("video.mp4");
        QVERIFY(write(videoPath, "video"));
        QVERIFY(write(dir.filePath("completed.json"), QByteArray(
            "{\"ok\":true,\"data\":[\n"
            "  {\"text\":\"2026-11-18 12:02:00 | [YT-DLP] Video Processed\",\"path\":\"" + videoPath.toUtf8() + "\"},\n"
            "  {\"text\":\"2026-11-18 12:03:00 | https://example.org/c\"}\n"
            "]}\n"
        )));
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.filePath("theme/colors.toml"), "accent = \"#112233\"\n"));

        const QString opener = dir.filePath("opener.sh");
        QVERIFY(write(opener, "#!/bin/sh\nprintf '%s\\n' \"$1\" >> \"" + dir.filePath("opens.txt").toUtf8() + "\"\n"));
        QVERIFY(QFile::setPermissions(opener, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_OPEN", opener.toUtf8());

        QString body =
            "#!/bin/sh\n"
            "data=\"@DATA@\"\n"
            "case \"$2\" in\n"
            "  snapshot)\n"
            "    jq -n --slurpfile a \"$data/active.json\" --slurpfile q \"$data/queue.json\" --slurpfile l \"$data/limit.json\" --slurpfile h \"$data/history.json\" --slurpfile c \"$data/completed.json\" "
            "'{ok:true,data:{active:$a[0].data,queue:$q[0].data,limit:$l[0].data.limit,history:$h[0].data,completed:$c[0].data}}' ;;\n"
            "  active|queue|history|completed|limit)\n"
            "    cat \"$data/$2.json\" ;;\n"
            "  pause|resume|cancel|retry|clear|history_clear|completed_clear|setlimit)\n"
            "    printf '%s\\n' \"$*\" >> \"$data/actions.txt\"\n"
            "    echo '{\"ok\":true}' ;;\n"
            "  *) echo '{\"ok\":true}' ;;\n"
            "esac\n";
        body.replace("@DATA@", dir.path());
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->setWidth(960);
        window->setHeight(680);
        window->show();
        QTest::qWait(300);
        window->grabWindow();

        QQuickItem *content = window->contentItem();
        QVERIFY(content);
        QObject *root = engine.rootObjects().first();
        QCOMPARE(backend.active().size(), 3);
        QCOMPARE(backend.queue().size(), 4);
        QCOMPARE(backend.history().size(), 2);
        QCOMPARE(backend.completed().size(), 2);

        auto readActions = [&]() {
            QFile file(actionsFile);
            if (!file.open(QIODevice::ReadOnly))
                return QStringList();
            return QString::fromUtf8(file.readAll()).split('\n', Qt::SkipEmptyParts);
        };
        auto readOpens = [&]() {
            QFile file(dir.filePath("opens.txt"));
            if (!file.open(QIODevice::ReadOnly))
                return QStringList();
            return QString::fromUtf8(file.readAll()).split('\n', Qt::SkipEmptyParts);
        };
        auto clickNth = [&](const QString &name, int index) {
            const QList<QQuickItem *> found = itemsNamed(content, name);
            if (index >= found.size())
                return false;
            click(found.at(index));
            return true;
        };
        auto sorted = [](QStringList list) {
            list.sort();
            return list;
        };

        // Active: each row only shows the action that fits its current state.
        const int activeStart = readActions().size();
        const QList<QQuickItem *> pauseButtons = itemsNamed(content, "activePauseDirect");
        const QList<QQuickItem *> resumeButtons = itemsNamed(content, "activeResumeDirect");
        QCOMPARE(pauseButtons.size(), 3);
        QCOMPARE(resumeButtons.size(), 3);
        QVERIFY(pauseButtons.value(0)->isVisible());
        QVERIFY(pauseButtons.value(1)->isVisible());
        QVERIFY(!pauseButtons.value(2)->isVisible());
        QVERIFY(!resumeButtons.value(0)->isVisible());
        QVERIFY(!resumeButtons.value(1)->isVisible());
        QVERIFY(resumeButtons.value(2)->isVisible());
        for (int row = 0; row < 2; ++row) {
            QVERIFY(clickNth("activePauseDirect", row));
            QVERIFY(clickNth("activeCancelDirect", row));
        }
        QVERIFY(clickNth("activeResumeDirect", 2));
        QVERIFY(clickNth("activeCancelDirect", 2));
        QCOMPARE(sorted(readActions().mid(activeStart)), sorted(QStringList({
            "--json pause GID1", "--json cancel GID1",
            "--json pause GID2", "--json cancel GID2",
            "--json resume GID5", "--json cancel GID5"
        })));

        // Row checkboxes toggle one row without touching the rest.
        QVERIFY(clickNth("activeRowCheck", 0));
        QCOMPARE(root->property("selectedActive").toMap().size(), 1);
        QVERIFY(root->property("selectedActive").toMap().contains("GID1"));
        QVERIFY(clickNth("activeRowCheck", 0));
        QCOMPARE(root->property("selectedActive").toMap().size(), 0);

        // Filter narrows Select all to the visible row.
        auto *search = itemNamed(content, "searchField");
        QVERIFY(search);
        search->forceActiveFocus();
        QVERIFY(QMetaObject::invokeMethod(search, "insert", Q_ARG(int, 0), Q_ARG(QString, "two.mkv")));
        QTest::qWait(100);
        QCOMPARE(root->property("shownActive").toList().size(), 1);
        QVERIFY(clickNth("selectAllButton", 0));
        QCOMPARE(root->property("selectedActive").toMap().size(), 1);
        QVERIFY(root->property("selectedActive").toMap().contains("GID2"));
        QVERIFY(clickNth("clearSelectionButton", 0));
        QCOMPARE(root->property("selectedActive").toMap().size(), 0);
        search->setProperty("text", "");
        QVERIFY(QMetaObject::invokeMethod(root, "rebuildViews"));
        QTest::qWait(50);

        // Active: batch actions only receive the tasks they apply to.
        int before = readActions().size();
        QVERIFY(clickNth("selectAllButton", 0));
        QCOMPARE(root->property("selectedActive").toMap().size(), 3);
        auto *pauseSelected = itemNamed(content, "activePauseSelected");
        auto *resumeSelected = itemNamed(content, "activeResumeSelected");
        auto *cancelSelected = itemNamed(content, "activeCancelSelected");
        QVERIFY(pauseSelected->property("enabled").toBool());
        QVERIFY(resumeSelected->property("enabled").toBool());
        QVERIFY(cancelSelected->property("enabled").toBool());
        QVERIFY(clickNth("activePauseSelected", 0));
        QVERIFY(clickNth("activeResumeSelected", 0));
        QVERIFY(clickNth("activeCancelSelected", 0));
        QCOMPARE(sorted(readActions().mid(before)), sorted(QStringList({
            "--json pause GID1", "--json pause GID2",
            "--json resume GID5",
            "--json cancel GID1", "--json cancel GID2", "--json cancel GID5"
        })));

        // A paused-only selection cannot be paused again.
        QVERIFY(clickNth("clearSelectionButton", 0));
        QCOMPARE(root->property("selectedActive").toMap().size(), 0);
        QVERIFY(clickNth("activeRowCheck", 2));
        QCOMPARE(root->property("selectedActive").toMap().size(), 1);
        QVERIFY(root->property("selectedActive").toMap().contains("GID5"));
        QVERIFY(!pauseSelected->property("enabled").toBool());
        QVERIFY(resumeSelected->property("enabled").toBool());
        QVERIFY(cancelSelected->property("enabled").toBool());
        QVERIFY(clickNth("clearSelectionButton", 0));

        auto *tabs = itemNamed(content, "tabs");
        QVERIFY(tabs);

        // Waiting: paused aria2 rows offer Resume; other rows use Retry/Clear.
        tabs->setProperty("currentIndex", 1);
        QTest::qWait(150);
        window->grabWindow();
        const QList<QQuickItem *> queueResumes = itemsNamed(content, "queueResumeDirect");
        QCOMPARE(queueResumes.size(), 4);
        QVERIFY(!queueResumes.value(0)->isVisible());
        QVERIFY(queueResumes.value(1)->isVisible());
        QVERIFY(!queueResumes.value(2)->isVisible());
        QVERIFY(!queueResumes.value(3)->isVisible());
        before = readActions().size();
        for (int row = 0; row < 4; ++row) {
            QVERIFY(clickNth("queueRetryDirect", row));
            QVERIFY(clickNth("queueClearDirect", row));
        }
        click(queueResumes.value(1));
        QCOMPARE(sorted(readActions().mid(before)), sorted(QStringList({
            "--json resume GID3",
            "--json retry ytjob /tmp/job_x", "--json clear ytjob /tmp/job_x",
            "--json retry aria2 GID3", "--json clear aria2 GID3",
            "--json retry error GID4", "--json clear error GID4",
            "--json retry canceled https://example.org/canceled.iso",
            "--json clear canceled https://example.org/canceled.iso"
        })));

        // Waiting: row checkboxes and filter-aware Select all.
        QVERIFY(clickNth("queueRowCheck", 0));
        QCOMPARE(root->property("selectedQueue").toMap().size(), 1);
        QVERIFY(clickNth("queueRowCheck", 0));
        QCOMPARE(root->property("selectedQueue").toMap().size(), 0);
        search->setProperty("text", "paused.iso");
        QVERIFY(QMetaObject::invokeMethod(root, "rebuildViews"));
        QTest::qWait(50);
        QCOMPARE(root->property("shownQueue").toList().size(), 1);
        QVERIFY(clickNth("selectAllButton", 0));
        QCOMPARE(root->property("selectedQueue").toMap().size(), 1);
        QVERIFY(clickNth("clearSelectionButton", 0));
        search->setProperty("text", "");
        QVERIFY(QMetaObject::invokeMethod(root, "rebuildViews"));
        QTest::qWait(50);
        QCOMPARE(root->property("shownQueue").toList().size(), 4);

        // Waiting: batch buttons for every selected row.
        before = readActions().size();
        QVERIFY(clickNth("selectAllButton", 0));
        QCOMPARE(root->property("selectedQueue").toMap().size(), 4);
        auto *queueResumeSelected = itemNamed(content, "queueResumeSelected");
        QVERIFY(queueResumeSelected->property("enabled").toBool());
        QVERIFY(clickNth("queueResumeSelected", 0));
        QVERIFY(clickNth("queueRetrySelected", 0));
        QVERIFY(clickNth("queueClearSelected", 0));
        QVERIFY(clickNth("clearSelectionButton", 0));
        QCOMPARE(root->property("selectedQueue").toMap().size(), 0);
        QCOMPARE(sorted(readActions().mid(before)), sorted(QStringList({
            "--json resume GID3",
            "--json retry ytjob /tmp/job_x", "--json clear ytjob /tmp/job_x",
            "--json retry aria2 GID3", "--json clear aria2 GID3",
            "--json retry error GID4", "--json clear error GID4",
            "--json retry canceled https://example.org/canceled.iso",
            "--json clear canceled https://example.org/canceled.iso"
        })));

        // History: direct and batch deletion pass the exact log line.
        tabs->setProperty("currentIndex", 2);
        QTest::qWait(150);
        window->grabWindow();
        before = readActions().size();
        for (int row = 0; row < 2; ++row)
            QVERIFY(clickNth("historyClearDirect", row));
        QVERIFY(clickNth("historyRowCheck", 0));
        QCOMPARE(root->property("selectedHistory").toMap().size(), 1);
        QVERIFY(clickNth("historyRowCheck", 0));
        QCOMPARE(root->property("selectedHistory").toMap().size(), 0);
        search->setProperty("text", "12:00:00");
        QVERIFY(QMetaObject::invokeMethod(root, "rebuildViews"));
        QTest::qWait(50);
        QCOMPARE(root->property("shownHistory").toList().size(), 1);
        QVERIFY(clickNth("selectAllButton", 0));
        QCOMPARE(root->property("selectedHistory").toMap().size(), 1);
        QVERIFY(clickNth("clearSelectionButton", 0));
        search->setProperty("text", "");
        QVERIFY(QMetaObject::invokeMethod(root, "rebuildViews"));
        QTest::qWait(50);
        QCOMPARE(root->property("shownHistory").toList().size(), 2);
        QVERIFY(clickNth("selectAllButton", 0));
        QCOMPARE(root->property("selectedHistory").toMap().size(), 2);
        QVERIFY(clickNth("historyClearSelected", 0));
        QVERIFY(clickNth("clearSelectionButton", 0));
        QCOMPARE(root->property("selectedHistory").toMap().size(), 0);
        QCOMPARE(sorted(readActions().mid(before)), sorted(QStringList({
            "--json history_clear 2026-11-18 12:00:00 | https://example.org/a",
            "--json history_clear 2026-11-18 12:01:00 | https://example.org/b",
            "--json history_clear 2026-11-18 12:00:00 | https://example.org/a",
            "--json history_clear 2026-11-18 12:01:00 | https://example.org/b"
        })));

        // History rows can open and copy their URL, and Clear all removes both.
        QGuiApplication::clipboard()->clear();
        QVERIFY(clickNth("historyCopyDirect", 0));
        QCOMPARE(QGuiApplication::clipboard()->text(), QString("https://example.org/a"));
        int opensBefore = readOpens().size();
        QVERIFY(clickNth("historyOpenDirect", 0));
        QTRY_COMPARE(readOpens().size(), opensBefore + 1);
        QCOMPARE(readOpens().last(), QString("https://example.org/a"));
        before = readActions().size();
        QVERIFY(clickNth("historyClearAll", 0));
        QCOMPARE(sorted(readActions().mid(before)), sorted(QStringList({
            "--json history_clear 2026-11-18 12:00:00 | https://example.org/a",
            "--json history_clear 2026-11-18 12:01:00 | https://example.org/b"
        })));

        // Completed: direct and batch deletion pass the exact log line.
        tabs->setProperty("currentIndex", 3);
        QTest::qWait(150);
        window->grabWindow();
        // Completed rows show the file name, with the timestamp underneath.
        QCOMPARE(textsNamed(content, "completedTextLabel").value(0), QString("[YT-DLP] Video Processed"));
        QCOMPARE(textsNamed(content, "completedTimeLabel").value(0), QString("2026-11-18 12:02:00"));
        before = readActions().size();
        for (int row = 0; row < 2; ++row)
            QVERIFY(clickNth("completedClearDirect", row));
        QVERIFY(clickNth("completedRowCheck", 0));
        QCOMPARE(root->property("selectedCompleted").toMap().size(), 1);
        QVERIFY(clickNth("completedRowCheck", 0));
        QCOMPARE(root->property("selectedCompleted").toMap().size(), 0);
        search->setProperty("text", "Video Processed");
        QVERIFY(QMetaObject::invokeMethod(root, "rebuildViews"));
        QTest::qWait(50);
        QCOMPARE(root->property("shownCompleted").toList().size(), 1);
        QVERIFY(clickNth("selectAllButton", 0));
        QCOMPARE(root->property("selectedCompleted").toMap().size(), 1);
        QVERIFY(clickNth("clearSelectionButton", 0));
        search->setProperty("text", "");
        QVERIFY(QMetaObject::invokeMethod(root, "rebuildViews"));
        QTest::qWait(50);
        QCOMPARE(root->property("shownCompleted").toList().size(), 2);
        QVERIFY(clickNth("selectAllButton", 0));
        QCOMPARE(root->property("selectedCompleted").toMap().size(), 2);
        QVERIFY(clickNth("completedClearSelected", 0));
        QVERIFY(clickNth("clearSelectionButton", 0));
        QCOMPARE(root->property("selectedCompleted").toMap().size(), 0);
        QCOMPARE(sorted(readActions().mid(before)), sorted(QStringList({
            "--json completed_clear 2026-11-18 12:02:00 | [YT-DLP] Video Processed",
            "--json completed_clear 2026-11-18 12:03:00 | https://example.org/c",
            "--json completed_clear 2026-11-18 12:02:00 | [YT-DLP] Video Processed",
            "--json completed_clear 2026-11-18 12:03:00 | https://example.org/c"
        })));

        // Completed rows can open, reveal, and copy the recorded destination.
        QGuiApplication::clipboard()->clear();
        QVERIFY(clickNth("completedCopyDirect", 0));
        QCOMPARE(QGuiApplication::clipboard()->text(), videoPath);
        opensBefore = readOpens().size();
        QVERIFY(clickNth("completedOpenDirect", 0));
        QTRY_COMPARE(readOpens().size(), opensBefore + 1);
        QCOMPARE(readOpens().last(), videoPath);
        opensBefore = readOpens().size();
        QVERIFY(clickNth("completedRevealDirect", 0));
        QTRY_COMPARE(readOpens().size(), opensBefore + 1);
        QCOMPARE(readOpens().last(), dir.path());
        before = readActions().size();
        QVERIFY(clickNth("completedClearAll", 0));
        QCOMPARE(sorted(readActions().mid(before)), sorted(QStringList({
            "--json completed_clear 2026-11-18 12:02:00 | [YT-DLP] Video Processed",
            "--json completed_clear 2026-11-18 12:03:00 | https://example.org/c"
        })));

        // The bottom bar owns the speed and status controls.
        auto *bottomBar = itemNamed(content, "bottomBar");
        auto *limitField = itemNamed(content, "limitField");
        auto *statusLabel = itemNamed(content, "statusLabel");
        QVERIFY(bottomBar);
        QVERIFY(limitField);
        QVERIFY(statusLabel);
        QVERIFY(bottomBar->mapToScene(QPointF(0, 0)).y() > tabs->mapToScene(QPointF(0, 0)).y());

        // Applying a limit drives the headless command and reports it. The
        // action is disabled while the field is empty, so Enter/Apply cannot
        // send a meaningless setlimit command.
        auto *applyButton = itemNamed(content, "applyLimitButton");
        QVERIFY(applyButton);
        limitField->setProperty("text", "");
        QVERIFY(!applyButton->property("enabled").toBool());
        before = readActions().size();
        limitField->setProperty("text", "2M");
        QVERIFY(applyButton->property("enabled").toBool());
        QVERIFY(clickNth("applyLimitButton", 0));
        QCOMPARE(readActions().mid(before), QStringList({"--json setlimit 2M"}));
        QCOMPARE(statusLabel->property("text").toString(), QString("Speed limit set to 2M"));

        // Preset buttons set common limits without typing.
        before = readActions().size();
        QVERIFY(clickNth("presetLimit1M", 0));
        QVERIFY(clickNth("presetLimit5M", 0));
        QVERIFY(clickNth("presetLimitUnlimited", 0));
        QCOMPARE(readActions().mid(before), QStringList({
            "--json setlimit 1M", "--json setlimit 5M", "--json setlimit 0"
        }));

        // Refresh is intentionally absent; the app refreshes as part of every
        // snapshot instead of exposing a redundant button.
        QVERIFY(!itemNamed(content, "refreshButton"));

        // Speed presets stay on the left with the rest of the speed controls.
        auto *preset = itemNamed(content, "presetLimitUnlimited");
        QVERIFY(preset);
        const qreal centerX = content->mapToScene(QPointF(content->width() / 2, 0)).x();
        QVERIFY(preset->mapToScene(QPointF(0, 0)).x() < centerX);

        // The dropdown changes the persisted UI text size.
        auto *textCombo = itemNamed(content, "textSizeCombo");
        auto *textLabel = itemNamed(content, "textSizeLabel");
        QVERIFY(textCombo);
        QVERIFY(textLabel);
        QCOMPARE(textLabel->property("text").toString(), QString("Text size"));
        QCOMPARE(theme.textSize(), 14);
        QCOMPARE(textCombo->property("currentIndex").toInt(), 1);
        QCOMPARE(textCombo->property("displayText").toString(), QString("Default (14)"));
        textCombo->setProperty("currentIndex", 3);
        QCOMPARE(theme.textSize(), 18);
        QCOMPARE(textCombo->property("displayText").toString(), QString("Extra large (18)"));
        textCombo->setProperty("currentIndex", 0);
        QCOMPARE(theme.textSize(), 12);
        textCombo->setProperty("currentIndex", 1);
        QCOMPARE(theme.textSize(), 14);

        qunsetenv("SDM_OPEN");
        qunsetenv("SDM_SCRIPT");
    }

    void qmlMediaFormatsAndPaste()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString actionsFile = dir.filePath("actions.txt");
        QVERIFY(write(dir.filePath("formats.json"), QByteArray(
            "{\"ok\":true,\"data\":[\n"
            "  {\"id\":\"137\",\"kind\":\"video\",\"label\":\"1080p · 1920x1080 · 60 fps · mp4 · 100 MiB · avc1 · default\","
            "\"fps\":60,\"size\":104857600,\"channels\":0,\"language\":\"\",\"is_default\":true},\n"
            "  {\"id\":\"140\",\"kind\":\"audio\",\"label\":\"medium · m4a · 2 ch · 128 kbps · 4 MiB · en · default\","
            "\"fps\":0,\"size\":4194304,\"channels\":2,\"language\":\"en\",\"abr\":128,\"is_default\":true}\n"
            "]}\n"
        )));

        QString body =
            "#!/bin/sh\n"
            "data=\"@DATA@\"\n"
            "case \"$2\" in\n"
            "  formats) cat \"$data/formats.json\" ;;\n"
            "  add|pause|resume|cancel|retry|clear|history_clear|completed_clear|media_options)\n"
            "    printf '%s\\n' \"$*\" >> \"$data/actions.txt\"\n"
            "    echo '{\"ok\":true}' ;;\n"
            "  active|queue|history|completed) echo '{\"ok\":true,\"data\":[]}' ;;\n"
            "  limit) echo '{\"ok\":true,\"data\":{\"limit\":\"0\"}}' ;;\n"
            "  *) echo '{\"ok\":true}' ;;\n"
            "esac\n";
        body.replace("@DATA@", dir.path());
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->setWidth(960);
        window->setHeight(680);
        window->show();
        QTest::qWait(300);
        window->grabWindow();

        QQuickItem *content = window->contentItem();
        QVERIFY(content);
        QObject *root = engine.rootObjects().first();

        auto *urlField = itemNamed(content, "urlField");
        auto *browseButton = itemNamed(content, "browseTorrentButton");
        auto *pasteButton = itemNamed(content, "pasteButton");
        auto *addButton = itemNamed(content, "addButton");
        auto *torrentDialog = root->findChild<QObject *>("torrentFileDialog");
        QVERIFY(urlField);
        QVERIFY(browseButton);
        QVERIFY(pasteButton);
        QVERIFY(addButton);
        QVERIFY(torrentDialog);

        // Both browse (+) and paste buttons are drawn cleanly inside the URL field.
        const QRectF fieldRect(urlField->mapToScene(QPointF(0, 0)), urlField->size());
        const QRectF browseRect(browseButton->mapToScene(QPointF(0, 0)), browseButton->size());
        const QRectF pasteRect(pasteButton->mapToScene(QPointF(0, 0)), pasteButton->size());
        QVERIFY(fieldRect.contains(browseRect));
        QVERIFY(fieldRect.contains(pasteRect));
        QVERIFY(!browseRect.intersects(pasteRect));

        // Selecting a .torrent file from the file browser populates the URL box.
        const QString torrentPath = dir.filePath("example.torrent");
        QVERIFY(write(torrentPath, "d8:announce0:e"));
        torrentDialog->setProperty("selectedFile", QUrl::fromLocalFile(torrentPath));
        QVERIFY(QMetaObject::invokeMethod(torrentDialog, "accepted"));
        QCOMPARE(urlField->property("text").toString(), torrentPath);
        urlField->setProperty("text", "");

        // The paste button fills the field from the clipboard.
        QGuiApplication::clipboard()->setText("https://example.org/pasted.iso");
        click(pasteButton);
        QCOMPARE(urlField->property("text").toString(), QString("https://example.org/pasted.iso"));

        // Adding clears the URL box again.
        click(addButton);
        QCOMPARE(urlField->property("text").toString(), QString());
        QFile actions(actionsFile);
        QVERIFY(actions.open(QIODevice::ReadOnly));
        const QStringList sent = QString::fromUtf8(actions.readAll()).split('\n', Qt::SkipEmptyParts);
        QVERIFY(sent.contains("--json add https://example.org/pasted.iso"));

        // Media format pickers expose fps, size, channels, language, and default.
        urlField->setProperty("text", "https://example.org/watch?v=1");
        QVERIFY(QMetaObject::invokeMethod(root, "openMediaDialog"));
        QTest::qWait(50);
        auto *mediaUrl = itemNamed(content, "mediaUrlField");
        auto *fetch = itemNamed(content, "fetchFormatsButton");
        auto *video = itemNamed(content, "videoCombo");
        auto *audio = itemNamed(content, "audioCombo");
        auto *start = itemNamed(content, "startMediaButton");
        QVERIFY(mediaUrl);
        QVERIFY(fetch);
        QVERIFY(video);
        QVERIFY(audio);
        QVERIFY(start);
        QCOMPARE(mediaUrl->property("text").toString(), QString("https://example.org/watch?v=1"));
        click(fetch);
        QTRY_COMPARE(video->property("count").toInt(), 1);
        QTRY_COMPARE(audio->property("count").toInt(), 1);
        // Fetching must not silently pick the first row.
        QCOMPARE(video->property("currentIndex").toInt(), -1);
        QCOMPARE(audio->property("currentIndex").toInt(), -1);
        QCOMPARE(video->property("displayText").toString(), QString("Best available"));

        video->setProperty("currentIndex", 0);
        audio->setProperty("currentIndex", 0);
        QTest::qWait(50);
        QVERIFY(video->property("currentText").toString().contains("60 fps"));
        QVERIFY(video->property("currentText").toString().contains("100 MiB"));
        QVERIFY(audio->property("currentText").toString().contains("2 ch"));
        QVERIFY(audio->property("currentText").toString().contains("128 kbps"));

        auto *videoMeta = itemNamed(content, "videoFormatMeta");
        auto *audioMeta = itemNamed(content, "audioFormatMeta");
        QVERIFY(videoMeta);
        QVERIFY(audioMeta);
        const QString videoText = videoMeta->property("text").toString();
        const QString audioText = audioMeta->property("text").toString();
        QVERIFY(videoText.contains("60 fps"));
        QVERIFY(videoText.contains("100.0 MiB"));
        QVERIFY(videoText.contains("default"));
        QVERIFY(audioText.contains("2 ch"));
        QVERIFY(audioText.contains("128 kbps"));
        QVERIFY(audioText.contains("4.0 MiB"));
        QVERIFY(audioText.contains("en"));
        QVERIFY(audioText.contains("default"));

        // Starting a media download also clears the main URL box.
        click(start);
        QCOMPARE(urlField->property("text").toString(), QString());

        qunsetenv("SDM_SCRIPT");
    }

    void qmlTypingKeepsShortcutKeysInTheField()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        // A valid fuzzy subsequence far from the start used to score below
        // zero and disappear from the filtered list.
        const QString longName = QString(100, 'x') + "az";
        const QString body = "#!/bin/sh\n"
            "case \"$2\" in\n"
            "  snapshot) echo '{\"ok\":true,\"data\":{\"active\":[{\"id\":\"GID1\",\"name\":\"" + longName + "\"}],"
            "\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}' ;;\n"
            "  *) echo '{\"ok\":true}' ;;\n"
            "esac\n";
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->setWidth(960);
        window->setHeight(680);
        window->show();
        window->requestActivate();
        QTest::qWait(300);

        QQuickItem *content = window->contentItem();
        QObject *root = engine.rootObjects().first();
        auto *urlField = itemNamed(content, "urlField");
        auto *searchField = itemNamed(content, "searchField");
        auto *addButton = itemNamed(content, "addButton");
        auto *quitShortcut = root->findChild<QObject *>("quitShortcut");
        QVERIFY(urlField);
        QVERIFY(searchField);
        QVERIFY(addButton);
        QVERIFY(quitShortcut);

        urlField->forceActiveFocus();
        const QString url = "https://example.org/watch?v=1";
        urlField->setProperty("text", url);
        QTest::qWait(50);
        QVERIFY(urlField->hasActiveFocus());
        QVERIFY(!quitShortcut->property("enabled").toBool());

        // "/" and "?" are ordinary URL characters, not shortcuts, while the
        // URL field is being edited.
        QTest::keyClick(window, Qt::Key_Slash);
        QTest::keyClick(window, Qt::Key_Question);
        QTest::qWait(50);
        QVERIFY(urlField->hasActiveFocus());
        QVERIFY(!searchField->hasActiveFocus());
        QCOMPARE(root->property("settingsDialogVisible").toBool(), false);
        QVERIFY(urlField->property("text").toString().startsWith(url));

        // The same keys still work once focus leaves a text field.
        addButton->forceActiveFocus();
        QTest::qWait(50);
        QVERIFY(quitShortcut->property("enabled").toBool());
        QTest::keyClick(window, Qt::Key_Question);
        QTest::qWait(50);
        QCOMPARE(root->property("settingsDialogVisible").toBool(), true);
        QTest::keyClick(window, Qt::Key_Escape);
        QTest::qWait(50);
        QCOMPARE(root->property("settingsDialogVisible").toBool(), false);

        // Escape also closes the media dialog.
        QVERIFY(QMetaObject::invokeMethod(root, "openMediaDialog"));
        QTest::qWait(100);
        QCOMPARE(root->property("mediaDialogVisible").toBool(), true);
        QTest::keyClick(window, Qt::Key_Escape);
        QTest::qWait(50);
        QCOMPARE(root->property("mediaDialogVisible").toBool(), false);

        // A poor but valid subsequence match is still shown.
        searchField->setProperty("text", "az");
        QVERIFY(QMetaObject::invokeMethod(root, "rebuildViews"));
        QTest::qWait(50);
        QCOMPARE(root->property("shownActive").toList().size(), 1);

        qunsetenv("SDM_SCRIPT");
    }

    void qmlTextSizeShortcuts()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        QVERIFY(write(script, QByteArray("#!/bin/sh\n"
                                         "echo '{\"ok\":true,\"data\":{\"active\":[],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}'\n")));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->show();
        window->requestActivate();
        QTest::qWait(200);

        QCOMPARE(theme.textSize(), 14);
        QTest::keyClick(window, Qt::Key_Plus, Qt::ControlModifier);
        QTest::qWait(50);
        QCOMPARE(theme.textSize(), 16);
        QTest::keyClick(window, Qt::Key_0, Qt::ControlModifier);
        QTest::qWait(50);
        QCOMPARE(theme.textSize(), 14);
        QTest::keyClick(window, Qt::Key_Plus, Qt::ControlModifier);
        QTest::qWait(50);
        QCOMPARE(theme.textSize(), 16);
        QTest::keyClick(window, Qt::Key_Minus, Qt::ControlModifier);
        QTest::qWait(50);
        QCOMPARE(theme.textSize(), 14);

        qunsetenv("SDM_SCRIPT");
    }

    void qmlFooterBoxAlignment()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        QVERIFY(write(script, QByteArray("#!/bin/sh\n"
                                         "echo '{\"ok\":true,\"data\":{\"active\":[],\"queue\":[],\"limit\":\"2M\",\"history\":[],\"completed\":[]}}'\n")));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);

        auto sceneRect = [](QQuickItem *item) {
            return QRectF(item->mapToScene(QPointF(0, 0)), item->size());
        };
        auto checkAlignment = [&](int width, int height, int textSize) {
            theme.setTextSize(textSize);
            window->setWidth(width);
            window->setHeight(height);
            window->show();
            QTest::qWait(150);
            window->grabWindow();

            QQuickItem *content = window->contentItem();
            QVERIFY(content);

            auto *bottomBar = itemNamed(content, "bottomBar");
            auto *statusDot = itemNamed(content, "statusDot");
            auto *statusLabel = itemNamed(content, "statusLabel");
            auto *textSizeLabel = itemNamed(content, "textSizeLabel");
            auto *textSizeCombo = itemNamed(content, "textSizeCombo");
            auto *limitLabel = itemNamed(content, "limitLabel");
            auto *limitField = itemNamed(content, "limitField");
            auto *applyLimitButton = itemNamed(content, "applyLimitButton");
            auto *presetBox = itemNamed(content, "presetLimitBox");
            auto *presetUnlimited = itemNamed(content, "presetLimitUnlimited");
            auto *preset1M = itemNamed(content, "presetLimit1M");
            auto *preset2M = itemNamed(content, "presetLimit2M");
            auto *preset5M = itemNamed(content, "presetLimit5M");

            const QList<QQuickItem *> row1 = {statusDot, statusLabel, textSizeLabel, textSizeCombo};
            const QList<QQuickItem *> row2 = {limitLabel, limitField, applyLimitButton, presetBox};
            const QList<QQuickItem *> presets = {presetUnlimited, preset1M, preset2M, preset5M};

            QVERIFY(bottomBar);
            const QRectF barRect = sceneRect(bottomBar);
            for (QQuickItem *item : row1 + row2 + presets) {
                QVERIFY(item);
                QVERIFY2(barRect.contains(sceneRect(item)),
                         qPrintable(QString("Item %1 overflows bottomBar").arg(item->objectName())));
            }

            // Equal-height footer boxes across both rows.
            QCOMPARE(textSizeCombo->height(), limitField->height());
            QCOMPARE(applyLimitButton->height(), limitField->height());
            QCOMPARE(presetBox->height(), limitField->height());

            // Row 1 items align vertically on center and stay ordered left-to-right without overlap.
            const qreal row1Center = sceneRect(textSizeCombo).center().y();
            for (int i = 0; i < row1.size(); ++i) {
                const QRectF r = sceneRect(row1[i]);
                QVERIFY(qAbs(r.center().y() - row1Center) <= 1.5);
                if (i > 0)
                    QVERIFY(sceneRect(row1[i - 1]).right() <= r.left() + 0.5);
            }

            // Row 2 items align vertically on center, stay below row 1, and do not overlap.
            const qreal row2Center = sceneRect(limitField).center().y();
            for (int i = 0; i < row2.size(); ++i) {
                const QRectF r = sceneRect(row2[i]);
                QVERIFY(qAbs(r.center().y() - row2Center) <= 1.5);
                QVERIFY(sceneRect(textSizeCombo).bottom() < r.top());
                if (i > 0)
                    QVERIFY(sceneRect(row2[i - 1]).right() <= r.left() + 0.5);
            }

            // Preset buttons are centered inside presetBox without overlapping each other.
            const QRectF boxRect = sceneRect(presetBox);
            for (int i = 0; i < presets.size(); ++i) {
                const QRectF r = sceneRect(presets[i]);
                QVERIFY(boxRect.contains(r));
                QVERIFY(qAbs(r.center().y() - boxRect.center().y()) <= 1.0);
                if (i > 0)
                    QVERIFY(sceneRect(presets[i - 1]).right() <= r.left() + 0.5);
            }
        };

        checkAlignment(960, 680, 14);
        checkAlignment(720, 520, 18);

        qunsetenv("SDM_SCRIPT");
    }

    void themeFallsBack()
    {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QString("black"));
        QCOMPARE(theme.textSize(), 14);
    }

    void themeReadsAccent()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        QVERIFY(write(dir.path() + "/theme/colors.toml",
                      "accent = \"#112233\"\n"
                      "background = \"#1e1e2e\"\n"
                      "darker_background = \"#101019\"\n"
                      "lighter_background = \"#313244\"\n"
                      "foreground = \"#cdd6f4\"\n"
                      "muted = \"#585b70\"\n"
                      "red = \"#f38ba8\"\n"
                      "green = \"#a6e3a1\"\n"
                      "yellow = \"#f9e2af\"\n"
                      "blue = \"#89b4fa\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#112233"));
        QCOMPARE(theme.accentForeground(), QString("white"));
        QCOMPARE(theme.background(), QString("#1e1e2e"));
        QCOMPARE(theme.darkerBackground(), QString("#101019"));
        QCOMPARE(theme.panel(), QString("#313244"));
        QCOMPARE(theme.foreground(), QString("#cdd6f4"));
        QCOMPARE(theme.muted(), QString("#585b70"));
        QCOMPARE(theme.red(), QString("#f38ba8"));
        QCOMPARE(theme.green(), QString("#a6e3a1"));
        QCOMPARE(theme.yellow(), QString("#f9e2af"));
        QCOMPARE(theme.blue(), QString("#89b4fa"));
    }

    void themeToggleUsesDefaultAndPersists()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        QVERIFY(write(dir.path() + "/theme/colors.toml", "accent = \"#112233\"\n"));
        const QString config = dir.filePath("settings.json");

        Theme theme(dir.path(), nullptr, QString(), config);
        QCOMPARE(theme.followOmarchy(), true);
        QCOMPARE(theme.accent(), QString("#112233"));

        theme.setFollowOmarchy(false);
        QCOMPARE(theme.followOmarchy(), false);
        QCOMPARE(theme.accent(), QString("#FFD60A"));
        QCOMPARE(theme.radius(), 0);

        Theme reloaded(dir.path(), nullptr, QString(), config);
        QCOMPARE(reloaded.followOmarchy(), false);
        QCOMPARE(reloaded.accent(), QString("#FFD60A"));

        reloaded.setFollowOmarchy(true);
        QCOMPARE(reloaded.followOmarchy(), true);
        QCOMPARE(reloaded.accent(), QString("#112233"));
    }

    void themeTextSizePersistsAndClamps()
    {
        QTemporaryDir dir;
        const QString config = dir.filePath("settings.json");
        Theme theme(dir.path(), nullptr, QString(), config);
        QSignalSpy changed(&theme, &Theme::changed);
        QCOMPARE(theme.textSize(), 14);

        theme.setTextSize(16);
        QCOMPARE(theme.textSize(), 16);
        QCOMPARE(changed.count(), 1);

        Theme reloaded(dir.path(), nullptr, QString(), config);
        QCOMPARE(reloaded.textSize(), 16);
        reloaded.setTextSize(99);
        QCOMPARE(reloaded.textSize(), 18);
        reloaded.setTextSize(0);
        QCOMPARE(reloaded.textSize(), 12);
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

    void rendersReadmeScreenshot()
    {
        const QString out = qEnvironmentVariable("SDM_SCREENSHOT_DIR");
        if (out.isEmpty())
            QSKIP("Set SDM_SCREENSHOT_DIR to render the README screenshot");

        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString snapshot = dir.filePath("snapshot.json");
        QFile fixture(QFileInfo("../../tests/screenshot-snapshot.json").absoluteFilePath());
        QVERIFY(fixture.open(QIODevice::ReadOnly));
        QVERIFY(write(snapshot, fixture.readAll()));
        const QString body = QStringLiteral(
            "#!/bin/sh\n"
            "case \"$2\" in\n"
            "  snapshot) cat '%1' ;;\n"
            "  *) echo '{\"ok\":true}' ;;\n"
            "esac\n").arg(snapshot);
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        // Defaults match the README. The overrides make it possible to inspect
        // the window at its minimum size and in a longer language.
        const QString language = qEnvironmentVariable("SDM_SCREENSHOT_LANGUAGE");
        const QString languageFile = dir.filePath("language");
        if (!language.isEmpty())
            QVERIFY(write(languageFile, language.toUtf8() + "\n"));

        Translator translator(languageFile, QDir::currentPath() + "/../../src/i18n");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        if (qEnvironmentVariableIsSet("SDM_SCREENSHOT_TEXT_SIZE"))
            theme.setTextSize(qEnvironmentVariableIntValue("SDM_SCREENSHOT_TEXT_SIZE"));
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        const int width = qEnvironmentVariableIntValue("SDM_SCREENSHOT_WIDTH");
        const int height = qEnvironmentVariableIntValue("SDM_SCREENSHOT_HEIGHT");
        window->setWidth(width > 0 ? width : 1100);
        window->setHeight(height > 0 ? height : 720);
        window->show();
        QTRY_COMPARE(backend.active().size(), 2);
        QTest::qWait(400);
        QVERIFY(window->grabWindow().save(out + "/screenshot.png"));

        QCoreApplication::removeTranslator(&translator);
        qunsetenv("SDM_SCRIPT");
    }

    void rendersReadmeMediaScreenshot()
    {
        const QString out = qEnvironmentVariable("SDM_SCREENSHOT_DIR");
        if (out.isEmpty())
            QSKIP("Set SDM_SCREENSHOT_DIR to render the README screenshot");

        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString snapshot = dir.filePath("snapshot.json");
        const QString formats = dir.filePath("formats.json");
        QFile snapshotFixture(QFileInfo("../../tests/screenshot-snapshot.json").absoluteFilePath());
        QVERIFY(snapshotFixture.open(QIODevice::ReadOnly));
        QVERIFY(write(snapshot, snapshotFixture.readAll()));
        QFile formatsFixture(QFileInfo("../../tests/screenshot-formats.json").absoluteFilePath());
        QVERIFY(formatsFixture.open(QIODevice::ReadOnly));
        QVERIFY(write(formats, formatsFixture.readAll()));
        const QString body = QStringLiteral(
            "#!/bin/sh\n"
            "case \"$2\" in\n"
            "  snapshot) cat '%1' ;;\n"
            "  formats) cat '%2' ;;\n"
            "  *) echo '{\"ok\":true}' ;;\n"
            "esac\n").arg(snapshot, formats);
        QVERIFY(write(script, body.toUtf8()));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        const QString language = qEnvironmentVariable("SDM_SCREENSHOT_LANGUAGE");
        const QString languageFile = dir.filePath("language");
        if (!language.isEmpty())
            QVERIFY(write(languageFile, language.toUtf8() + "\n"));

        Translator translator(languageFile, QDir::currentPath() + "/../../src/i18n");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        if (qEnvironmentVariableIsSet("SDM_SCREENSHOT_TEXT_SIZE"))
            theme.setTextSize(qEnvironmentVariableIntValue("SDM_SCREENSHOT_TEXT_SIZE"));
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        const int width = qEnvironmentVariableIntValue("SDM_SCREENSHOT_WIDTH");
        const int height = qEnvironmentVariableIntValue("SDM_SCREENSHOT_HEIGHT");
        window->setWidth(width > 0 ? width : 1100);
        window->setHeight(height > 0 ? height : 720);
        window->show();
        QTRY_COMPARE(backend.active().size(), 2);
        QTest::qWait(300);

        QObject *root = engine.rootObjects().first();
        QVERIFY(QMetaObject::invokeMethod(root, "openMediaDialog"));
        QTest::qWait(50);
        auto *mediaUrl = itemNamed(window->contentItem(), "mediaUrlField");
        auto *fetch = itemNamed(window->contentItem(), "fetchFormatsButton");
        auto *video = itemNamed(window->contentItem(), "videoCombo");
        auto *audio = itemNamed(window->contentItem(), "audioCombo");
        QVERIFY(mediaUrl);
        QVERIFY(fetch);
        QVERIFY(video);
        QVERIFY(audio);
        mediaUrl->setProperty("text", "https://example.org/watch?v=omarchy");
        click(fetch);
        QTRY_COMPARE(video->property("count").toInt(), 1);
        QTRY_COMPARE(audio->property("count").toInt(), 1);
        video->setProperty("currentIndex", 0);
        audio->setProperty("currentIndex", 0);
        QTest::qWait(300);
        QVERIFY(window->grabWindow().save(out + "/screenshot-media.png"));

        QCoreApplication::removeTranslator(&translator);
        qunsetenv("SDM_SCRIPT");
    }

    void backendChecksAndVerifiesDependencies()
    {
        const QByteArray originalPath = qgetenv("PATH");
        QTemporaryDir binDir;
        QVERIFY(binDir.isValid());
        auto makeExe = [&](const QString &name) {
            const QString p = binDir.filePath(name);
            QVERIFY(write(p, "#!/bin/sh\nexit 0\n"));
            QVERIFY(QFile::setPermissions(p, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        };
        makeExe("aria2c");
        makeExe("curl");
        makeExe("jq");
        qputenv("PATH", binDir.path().toUtf8());

        Backend backend;
        QCOMPARE(backend.dependencies().size(), 7);
        QCOMPARE(backend.missingRequiredCount(), 2);
        QCOMPARE(backend.missingOptionalCount(), 2);
        QVERIFY(!backend.dependenciesReady());

        const QJsonObject report = backend.dependencyReport();
        QVERIFY(report.value("ok").toBool());
        QCOMPARE(report.value("data").toObject().value("missingRequired").toInt(), 2);

        makeExe("yt-dlp");
        makeExe("ffmpeg");
        backend.verifyDependencies();
        QCOMPARE(backend.missingRequiredCount(), 0);
        QCOMPARE(backend.missingOptionalCount(), 2);
        QVERIFY(backend.dependenciesReady());

        // Outdated yt-dlp (pre-2026) is flagged when checkDependencyVersions runs.
        QVERIFY(write(binDir.filePath("yt-dlp"), "#!/bin/sh\necho 2025.10.22\n"));
        QVERIFY(QFile::setPermissions(binDir.filePath("yt-dlp"),
                                      QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        QMetaObject::invokeMethod(&backend, "updateYtDlpVersionInfo", Qt::DirectConnection,
                                  Q_ARG(QString, "2025.10.22"), Q_ARG(QString, "2026.12.13"));
        QCOMPARE(backend.outdatedCount(), 1);
        QCOMPARE(backend.dependencyReport().value("data").toObject().value("outdatedCount").toInt(), 1);

        qputenv("PATH", originalPath);
    }

    void qmlDependenciesDialogShowsStatusAndVerifies()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        QVERIFY(write(script, QByteArray("#!/bin/sh\n"
                                         "echo '{\"ok\":true,\"data\":{\"active\":[],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}'\n")));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->setWidth(960);
        window->setHeight(700);
        window->show();
        QTest::qWait(100);

        QQuickItem *content = window->contentItem();
        auto *depsButton = itemNamed(content, "depsButton");
        auto *depsDialog = itemNamed(content, "depsDialog");
        auto *verifyButton = itemNamed(content, "verifyDepsButton");
        auto *closeButton = itemNamed(content, "closeDepsButton");
        QVERIFY(depsButton);
        QVERIFY(depsDialog);
        QVERIFY(verifyButton);
        QVERIFY(closeButton);
        QVERIFY(!depsDialog->isVisible());

        click(depsButton);
        QTRY_VERIFY(depsDialog->isVisible());
        click(verifyButton);
        QTest::qWait(50);
        click(closeButton);
        QTRY_VERIFY(!depsDialog->isVisible());

        qunsetenv("SDM_SCRIPT");
    }

    void qmlUrlClearAndDependencyBanner()
    {
        const QByteArray originalPath = qgetenv("PATH");
        QTemporaryDir emptyBin;
        QVERIFY(emptyBin.isValid());
        qputenv("PATH", emptyBin.path().toUtf8());

        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        QVERIFY(write(script, QByteArray("#!/bin/sh\n"
                                         "echo '{\"ok\":true,\"data\":{\"active\":[],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}'\n")));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->setWidth(960);
        window->setHeight(700);
        window->show();
        QTest::qWait(100);

        QQuickItem *content = window->contentItem();
        auto *banner = itemNamed(content, "dependencyBanner");
        auto *urlField = itemNamed(content, "urlField");
        auto *pasteButton = itemNamed(content, "pasteButton");
        auto *clearUrlButton = itemNamed(content, "clearUrlButton");
        QVERIFY(banner);
        QVERIFY(urlField);
        QVERIFY(pasteButton);
        QVERIFY(clearUrlButton);

        QVERIFY(banner->isVisible());
        QVERIFY(pasteButton->isVisible());
        QVERIFY(!clearUrlButton->isVisible());

        urlField->setProperty("text", "https://example.org/file.zip");
        QTRY_VERIFY(!pasteButton->isVisible());
        QTRY_VERIFY(clearUrlButton->isVisible());

        click(clearUrlButton);
        QTRY_COMPARE(urlField->property("text").toString(), QString());
        QTRY_VERIFY(pasteButton->isVisible());

        qputenv("PATH", originalPath);
        qunsetenv("SDM_SCRIPT");
    }

    void backendPersistsSettingsAndPassesEnv()
    {
        const QByteArray originalConfig = qgetenv("XDG_CONFIG_HOME");
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());
        qputenv("XDG_CONFIG_HOME", cfgDir.path().toUtf8());

        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString envDump = dir.filePath("env.txt");
        QVERIFY(write(script, QByteArray("#!/bin/sh\n"
                                         "printf '%s|%s|%s|%s\\n' \"$QDL_DOWNLOAD_DIR\" \"$QDL_MAX_CONCURRENT\" \"$QDL_COOKIES_BROWSER\" \"$QDL_PROXY_URL\" > \"") +
                                  envDump.toUtf8() + QByteArray("\"\n"
                                         "echo '{\"ok\":true,\"data\":{\"active\":[],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}'\n")));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        {
            Backend backend;
            QCOMPARE(backend.defaultDownloadDir(), QString("~/Downloads"));
            QCOMPARE(backend.maxConcurrentDownloads(), 3);
            QCOMPARE(backend.cookiesBrowser(), QString("none"));
            QCOMPARE(backend.proxyUrl(), QString());

            backend.setDefaultDownloadDir("~/Videos/Downloads");
            backend.setMaxConcurrentDownloads(6);
            backend.setCookiesBrowser("firefox");
            backend.setProxyUrl("http://127.0.0.1:8080");

            QString err;
            backend.command({"--json", "snapshot"}, &err);
            QVERIFY(err.isEmpty());
        }

        // Reloading Backend reads the persisted QSettings values.
        Backend reloaded;
        QCOMPARE(reloaded.defaultDownloadDir(), QString("~/Videos/Downloads"));
        QCOMPARE(reloaded.maxConcurrentDownloads(), 6);
        QCOMPARE(reloaded.cookiesBrowser(), QString("firefox"));
        QCOMPARE(reloaded.proxyUrl(), QString("http://127.0.0.1:8080"));

        QFile dumpFile(envDump);
        QVERIFY(dumpFile.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(dumpFile.readAll()).trimmed(),
                 QString("~/Videos/Downloads|6|firefox|http://127.0.0.1:8080"));

        reloaded.resetSettings();
        QCOMPARE(reloaded.defaultDownloadDir(), QString("~/Downloads"));
        QCOMPARE(reloaded.maxConcurrentDownloads(), 3);

        if (originalConfig.isEmpty())
            qunsetenv("XDG_CONFIG_HOME");
        else
            qputenv("XDG_CONFIG_HOME", originalConfig);
        qunsetenv("SDM_SCRIPT");
    }

    void qmlSettingsDialogAndTypeBadges()
    {
        const QByteArray originalConfig = qgetenv("XDG_CONFIG_HOME");
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());
        qputenv("XDG_CONFIG_HOME", cfgDir.path().toUtf8());

        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        QVERIFY(write(script, QByteArray("#!/bin/sh\n"
                                         "echo '{\"ok\":true,\"data\":{\"active\":[{\"id\":\"1\",\"kind\":\"yt\",\"name\":\"video.mp4\",\"progress\":50,\"total\":100,\"speed\":\"1M\",\"eta\":\"10s\"}],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}'\n")));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->setWidth(960);
        window->setHeight(700);
        window->show();
        QTRY_COMPARE(backend.active().size(), 1);

        QQuickItem *content = window->contentItem();
        auto *badge = itemNamed(content, "activeTypeBadge");
        QVERIFY(badge);
        QCOMPARE(badge->property("typeLabel").toString(), QString("yt-dlp"));

        auto *settingsButton = itemNamed(content, "settingsButton");
        auto *settingsDialog = itemNamed(content, "settingsDialog");
        auto *settingsDirField = itemNamed(content, "settingsDirField");
        auto *saveButton = itemNamed(content, "saveSettingsButton");
        QVERIFY(settingsButton);
        QVERIFY(settingsDialog);
        QVERIFY(settingsDirField);
        QVERIFY(saveButton);
        QVERIFY(!settingsDialog->isVisible());

        click(settingsButton);
        QTRY_VERIFY(settingsDialog->isVisible());
        settingsDirField->setProperty("text", "~/Music/Saved");
        click(saveButton);
        QTRY_VERIFY(!settingsDialog->isVisible());
        QCOMPARE(backend.defaultDownloadDir(), QString("~/Music/Saved"));

        if (originalConfig.isEmpty())
            qunsetenv("XDG_CONFIG_HOME");
        else
            qputenv("XDG_CONFIG_HOME", originalConfig);
        qunsetenv("SDM_SCRIPT");
    }

    void qmlCloseConfirmAndFolderSignals()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        QVERIFY(write(script, QByteArray("#!/bin/sh\n"
                                         "echo '{\"ok\":true,\"data\":{\"active\":[{\"id\":\"1\",\"kind\":\"aria2\",\"name\":\"ubuntu.iso\",\"progress\":25,\"total\":100,\"speed\":\"2M\",\"eta\":\"30s\"}],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}'\n")));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->setWidth(960);
        window->setHeight(700);
        window->show();
        QTRY_COMPARE(backend.active().size(), 1);

        QQuickItem *content = window->contentItem();
        auto *closeDialog = itemNamed(content, "closeConfirmDialog");
        auto *cancelClose = itemNamed(content, "cancelCloseConfirmButton");
        QVERIFY(closeDialog);
        QVERIFY(cancelClose);
        QVERIFY(!closeDialog->isVisible());

        // Attempting to close while downloads are active opens the confirmation sheet.
        window->close();
        QTRY_VERIFY(closeDialog->isVisible());
        click(cancelClose);
        QTRY_VERIFY(!closeDialog->isVisible());

        // Portal folderPicked updates the target directory fields.
        emit backend.folderPicked("settings", "/tmp/custom-downloads");
        auto *settingsButton = itemNamed(content, "settingsButton");
        QVERIFY(settingsButton);
        click(settingsButton);
        auto *settingsDirField = itemNamed(content, "settingsDirField");
        QVERIFY(settingsDirField);
        // openSettingsDialog resets to backend.defaultDownloadDir; verify folderPicked updates it while open.
        emit backend.folderPicked("settings", "/tmp/custom-downloads");
        QTRY_COMPARE(settingsDirField->property("text").toString(), QString("/tmp/custom-downloads"));

        // Verify checkUpdatesButton exists in Settings.
        QVERIFY(itemNamed(content, "checkUpdatesButton"));
        QVERIFY(itemNamed(content, "browseSettingsDirButton"));

        qunsetenv("SDM_SCRIPT");
    }

    void backendHandlesCustomUriScheme()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        const QString argsDump = dir.filePath("uri_args.txt");
        QVERIFY(write(script, QByteArray("#!/bin/sh\n"
                                         "printf '%s\\n' \"$*\" >> \"") +
                                  argsDump.toUtf8() + QByteArray("\"\n"
                                         "echo '{\"ok\":true,\"data\":{\"active\":[],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}'\n")));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Backend backend;
        backend.handleUri("simple-download-manager://add?url=https%3A%2F%2Fexample.org%2Ffile.iso");
        backend.handleUri("simple-download-manager://media?url=https%3A%2F%2Fexample.org%2Fwatch%3Fv%3D1");

        QFile dump(argsDump);
        QVERIFY(dump.open(QIODevice::ReadOnly));
        const QString logged = QString::fromUtf8(dump.readAll());
        QVERIFY(logged.contains("--json add https://example.org/file.iso"));
        QVERIFY(logged.contains("--json media https://example.org/watch?v=1"));

        qunsetenv("SDM_SCRIPT");
    }

    void qmlExtensionHelpDialogOpensFromHelp()
    {
        QTemporaryDir dir;
        const QString script = dir.filePath("downloader.sh");
        QVERIFY(write(script, QByteArray("#!/bin/sh\n"
                                         "echo '{\"ok\":true,\"data\":{\"active\":[],\"queue\":[],\"limit\":\"0\",\"history\":[],\"completed\":[]}}'\n")));
        QVERIFY(QFile::setPermissions(script, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("SDM_SCRIPT", script.toUtf8());

        Translator translator("/nonexistent", QDir::currentPath() + "/../../src/i18n");
        Theme theme(dir.path());
        Backend backend;
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl::fromLocalFile(QFileInfo("../../src/Main.qml").absoluteFilePath()));
        QVERIFY2(!engine.rootObjects().isEmpty(), "Main.qml failed to load");
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->setWidth(960);
        window->setHeight(700);
        window->show();
        QTest::qWait(100);

        QVERIFY(!backend.extensionFolderPath().isEmpty());
        QVERIFY(!backend.troubleshootingLog().isEmpty());

        QQuickItem *content = window->contentItem();
        auto *settingsButton = itemNamed(content, "settingsButton");
        auto *settingsTabs = itemNamed(content, "settingsTabs");
        auto *helpExtButton = itemNamed(content, "helpExtensionButton");
        auto *extDialog = itemNamed(content, "extensionDialog");
        auto *closeExtButton = itemNamed(content, "closeExtensionDialogButton");
        auto *logArea = itemNamed(content, "troubleshootingLogArea");
        QVERIFY(settingsButton);
        QVERIFY(settingsTabs);
        QVERIFY(helpExtButton);
        QVERIFY(extDialog);
        QVERIFY(closeExtButton);
        QVERIFY(logArea);
        QVERIFY(!extDialog->isVisible());

        click(settingsButton);
        QTRY_VERIFY(settingsTabs->isVisible());
        settingsTabs->setProperty("currentIndex", 2);
        QTRY_VERIFY(logArea->isVisible());
        QVERIFY(!logArea->property("text").toString().isEmpty());

        settingsTabs->setProperty("currentIndex", 1);
        QTRY_VERIFY(helpExtButton->isVisible());
        click(helpExtButton);
        QTRY_VERIFY(extDialog->isVisible());
        click(closeExtButton);
        QTRY_VERIFY(!extDialog->isVisible());

        // mediaOptionsRequested opens Media dialog pre-filled with the requested URL.
        QObject *root = engine.rootObjects().first();
        emit backend.mediaOptionsRequested("https://example.org/watch?v=ext123");
        QTRY_VERIFY(root->property("mediaDialogVisible").toBool());
        auto *mediaUrl = itemNamed(content, "mediaUrlField");
        QVERIFY(mediaUrl);
        QCOMPARE(mediaUrl->property("text").toString(), QString("https://example.org/watch?v=ext123"));

        qunsetenv("SDM_SCRIPT");
    }

    void nativeEngineSnapshotLogsAndParsers()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString qdlDir = dir.path() + "/qdl";
        QDir().mkpath(qdlDir + "/yt-dlp/job_test1");
        QVERIFY(write(qdlDir + "/yt-dlp/job_test1/url.txt", "https://example.org/watch?v=123\n"));
        QVERIFY(write(qdlDir + "/history.log", "2026-12-31 21:00 | https://example.org/a.iso\n"));
        QVERIFY(write(qdlDir + "/completed.log", "2026-12-31 21:05 | done.mkv\n"));
        QVERIFY(write(qdlDir + "/completed_paths.log",
                      ("2026-12-31 21:05 | done.mkv\t" + dir.path() + "/done.mkv\n").toUtf8()));
        QVERIFY(write(qdlDir + "/canceled.txt", "https://example.org/canceled.zip\n"));

        DownloaderEngine engine;
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert("QDL_DIR", qdlDir);
        env.insert("QDL_DOWNLOAD_DIR", dir.path());
        env.insert("QDL_RPC_PORT", "16899"); // unused port so aria2 probe returns fast
        engine.setEnvironment(env);

        QString err;
        QVERIFY(!engine.execute({"--json", "setlimit", "invalid"}, &err).isObject());
        QVERIFY(!err.isEmpty());
        err.clear();
        QVERIFY(engine.execute({"--json", "setlimit", "2M"}, &err).isObject());
        QVERIFY(err.isEmpty());

        const QJsonObject snap = engine.execute({"--json", "snapshot"}, &err).toObject();
        QVERIFY(err.isEmpty());
        QCOMPARE(snap.value("limit").toString(), QString("2M"));
        QCOMPARE(snap.value("history").toArray().size(), 1);
        QCOMPARE(snap.value("completed").toArray().size(), 1);
        QCOMPARE(snap.value("completed").toArray().first().toObject().value("path").toString(),
                 dir.path() + "/done.mkv");
        QCOMPARE(snap.value("queue").toArray().size(), 2);

        QVERIFY(engine.execute({"--json", "history_clear", "2026-12-31 21:00 | https://example.org/a.iso"}, &err).isObject());
        QCOMPARE(engine.execute({"--json", "history"}).toArray().size(), 0);
        QVERIFY(engine.execute({"--json", "completed_clear", "2026-12-31 21:05 | done.mkv"}, &err).isObject());
        QCOMPARE(engine.execute({"--json", "completed"}).toArray().size(), 0);
        QVERIFY(engine.execute({"--json", "clear", "canceled", "https://example.org/canceled.zip"}, &err).isObject());
        QVERIFY(engine.execute({"--json", "clear", "ytjob", qdlDir + "/yt-dlp/job_test1"}, &err).isObject());
        QCOMPARE(engine.execute({"--json", "queue"}).toArray().size(), 0);

        const QByteArray fmtJson = R"({
            "_type": "playlist",
            "entries": [{
                "format_id": "137",
                "formats": [
                    {"format_id": "sb0", "format_note": "storyboard", "ext": "mhtml"},
                    {"format_id": "137", "format_note": "1080p", "width": 1920, "height": 1080, "fps": 30, "ext": "mp4", "vcodec": "avc1", "acodec": "none", "filesize": 10485760},
                    {"format_id": "140", "format_note": "medium", "ext": "m4a", "vcodec": "none", "acodec": "mp4a", "abr": 128, "filesize_approx": 2097152}
                ]
            }]
        })";
        const QVariantList fmts = DownloaderEngine::parseFormatsJson(fmtJson);
        QCOMPARE(fmts.size(), 2);
        QCOMPARE(fmts.at(0).toMap().value("id").toString(), QString("137"));
        QCOMPARE(fmts.at(0).toMap().value("kind").toString(), QString("video"));
        QCOMPARE(fmts.at(0).toMap().value("is_default").toBool(), true);
        QCOMPARE(fmts.at(1).toMap().value("kind").toString(), QString("audio"));

        double prog = 0; qint64 spd = 0; qint64 eta = 0; qint64 tot = 0; QString dest;
        QVERIFY(DownloaderEngine::parseYtDlpProgressLine(
            "[download]  42.5% of   100.00MiB at    2.00MiB/s ETA 00:25",
            &prog, &spd, &eta, &tot, &dest));
        QCOMPARE(qRound(prog * 10), 425);
        QCOMPARE(spd, qint64(2048));
        QCOMPARE(eta, qint64(25));
        QVERIFY(DownloaderEngine::parseYtDlpProgressLine(
            "[Merger] Merging formats into \"/tmp/Video.mkv\"",
            &prog, &spd, &eta, &tot, &dest));
        QCOMPARE(dest, QString("/tmp/Video.mkv"));

        // Windows managed tool dir and PowerShell dependency installer generation
        QVERIFY(!Backend::managedBinDir().isEmpty());
        const QString psAll = Backend::windowsDepsInstallerScript("C:/Users/O'Neil/AppData/Local/bin", true, true, true);
        QVERIFY(psAll.contains("C:/Users/O''Neil/AppData/Local/bin"));
        QVERIFY(psAll.contains("yt-dlp.exe"));
        QVERIFY(psAll.contains("aria2c.exe"));
        QVERIFY(psAll.contains("ffmpeg.exe"));
        const QString psYtOnly = Backend::windowsDepsInstallerScript("C:/bin", false, true, false);
        QVERIFY(psYtOnly.contains("yt-dlp.exe"));
        QVERIFY(!psYtOnly.contains("aria2c.exe"));
        QVERIFY(!psYtOnly.contains("ffmpeg.exe"));
        QVERIFY(Backend::singleInstanceServerName().startsWith("simple-download-manager-"));
        QCOMPARE(Backend::logValue("2026-12-31 22:00 | movie.mkv"), QString("movie.mkv"));
        const QString psUpd = Backend::windowsSelfUpdateScript(
            "C:/Program Files/Simple Download Manager",
            "C:/Program Files/Simple Download Manager/simple-download-manager.exe");
        QVERIFY(psUpd.contains("gskumar-lab/oma-qdl/releases/latest"));
        QVERIFY(psUpd.contains("win64-setup"));
        QVERIFY(psUpd.contains("win64\\.zip"));
    }

    void nativeEngineDownloadManagerEdgeCases()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString qdlDir = dir.path() + "/qdl";
        const QString dlDir = dir.path() + "/Downloads";
        QDir().mkpath(dlDir);
        // Pre-existing file to exercise collision-safe renaming (file (1).ext / archive (1).tar.gz)
        QVERIFY(write(dlDir + "/ubuntu.iso", "existing"));
        QVERIFY(write(dlDir + "/archive.tar.gz", "existing"));
        QCOMPARE(DownloaderEngine::uniqueDestinationPath(dlDir, "ubuntu.iso"), dlDir + "/ubuntu (1).iso");
        QCOMPARE(DownloaderEngine::uniqueDestinationPath(dlDir, "archive.tar.gz"), dlDir + "/archive (1).tar.gz");

        // Progress parser edge cases: already downloaded & trailing speed after "in 00:02"
        double prog = 0; qint64 spd = 0; qint64 eta = 0; qint64 tot = 0; QString dest;
        QVERIFY(DownloaderEngine::parseYtDlpProgressLine(
            "[download] /tmp/clip.mp4 has already been downloaded",
            &prog, &spd, &eta, &tot, &dest));
        QCOMPARE(qRound(prog), 100);
        QCOMPARE(dest, QString("/tmp/clip.mp4"));

        prog = 0; spd = 0;
        QVERIFY(DownloaderEngine::parseYtDlpProgressLine(
            "[download] 100% of   50.00MiB in 00:02 at   25.00MiB/s",
            &prog, &spd, &eta, &tot, &dest));
        QCOMPARE(qRound(prog), 100);
        QCOMPARE(spd, qint64(25600));

        // Create a completed file inside qdl temp dir + valid .torrent file
        const QString tempJobDir = qdlDir + "/temp/done1";
        QDir().mkpath(tempJobDir);
        QVERIFY(write(tempJobDir + "/ubuntu.iso", "new-download-payload"));
        const QString torrentFile = dir.path() + "/sample.torrent";
        QVERIFY(write(torrentFile, "d8:announce17:http://a.test/anne"));

        // Mock aria2 JSON-RPC HTTP server
        QTcpServer rpcServer;
        QVERIFY(rpcServer.listen(QHostAddress::LocalHost, 0));
        QStringList rpcMethods;
        bool removedComplete = false;
        QString lastGlobalLimit;

        QObject::connect(&rpcServer, &QTcpServer::newConnection, &rpcServer, [&]() {
            while (QTcpSocket *sock = rpcServer.nextPendingConnection()) {
                QObject::connect(sock, &QTcpSocket::readyRead, sock, [&, sock]() {
                    const QByteArray raw = sock->readAll();
                    const int idx = raw.indexOf("\r\n\r\n");
                    if (idx < 0) return;
                    const QJsonObject req = QJsonDocument::fromJson(raw.mid(idx + 4)).object();
                    const QString method = req.value("method").toString();
                    rpcMethods.append(method);

                    QJsonValue result;
                    if (method == "aria2.getVersion") {
                        result = QJsonObject{{"version", "1.37.0"}};
                    } else if (method == "aria2.addUri" || method == "aria2.addTorrent") {
                        result = QString("GID_NEW");
                    } else if (method == "aria2.tellActive") {
                        result = QJsonArray{QJsonObject{
                            {"gid", "GID_ACT"}, {"status", "active"},
                            {"totalLength", "1000"}, {"completedLength", "250"},
                            {"downloadSpeed", "2048"},
                            {"files", QJsonArray{QJsonObject{{"path", dlDir + "/running.bin"}}}}
                        }};
                    } else if (method == "aria2.tellWaiting") {
                        result = QJsonArray{};
                    } else if (method == "aria2.tellStopped") {
                        result = removedComplete ? QJsonArray{} : QJsonArray{QJsonObject{
                            {"gid", "GID_DONE"}, {"status", "complete"}, {"errorCode", "0"},
                            {"dir", tempJobDir},
                            {"files", QJsonArray{QJsonObject{{"path", tempJobDir + "/ubuntu.iso"}}}}
                        }};
                    } else if (method == "aria2.removeDownloadResult") {
                        removedComplete = true;
                        result = QString("OK");
                    } else if (method == "aria2.changeGlobalOption") {
                        lastGlobalLimit = req.value("params").toArray().at(1).toObject()
                                              .value("max-overall-download-limit").toString();
                        result = QString("OK");
                    } else if (method == "aria2.tellStatus") {
                        result = QJsonObject{{"files", QJsonArray{QJsonObject{
                            {"uris", QJsonArray{QJsonObject{{"uri", "https://example.org/dup.zip"}}}}
                        }}}};
                    } else {
                        result = QString("OK");
                    }

                    const QByteArray json = QJsonDocument(QJsonObject{
                        {"jsonrpc", "2.0"}, {"id", "qdl"}, {"result", result}
                    }).toJson(QJsonDocument::Compact);
                    sock->write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: "
                                + QByteArray::number(json.size()) + "\r\nConnection: close\r\n\r\n" + json);
                    sock->disconnectFromHost();
                });
                QObject::connect(sock, &QTcpSocket::disconnected, sock, &QObject::deleteLater);
            }
        });

        DownloaderEngine engine;
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert("QDL_DIR", qdlDir);
        env.insert("QDL_DOWNLOAD_DIR", dlDir);
        env.insert("QDL_RPC_PORT", QString::number(rpcServer.serverPort()));
        engine.setEnvironment(env);

        QString err;
        // Batch URLs + file:// .torrent URI in a single add call
        const QString batch = "https://example.org/one.bin\n" + QUrl::fromLocalFile(torrentFile).toString();
        QVERIFY(engine.execute({"--json", "add", batch}, &err).isObject());
        QVERIFY(err.isEmpty());
        QVERIFY(rpcMethods.contains("aria2.addUri"));
        QVERIFY(rpcMethods.contains("aria2.addTorrent"));
        QCOMPARE(engine.execute({"--json", "history"}).toArray().size(), 2);

        // Live speed limit & runtime option sync propagate to aria2.changeGlobalOption
        QVERIFY(engine.execute({"--json", "setlimit", "3M"}, &err).isObject());
        QCOMPARE(lastGlobalLimit, QString("3M"));
        env.insert("QDL_MAX_CONCURRENT", "6");
        env.insert("QDL_PROXY_URL", "http://127.0.0.1:8080");
        engine.setEnvironment(env);
        engine.syncRuntimeOptions();

        // Proxy validation & online reachability defaults
        QVERIFY(Backend::isValidProxyUrl(""));
        QVERIFY(Backend::isValidProxyUrl("http://127.0.0.1:8080"));
        QVERIFY(Backend::isValidProxyUrl("socks5://user:pass@127.0.0.1:1080"));
        QVERIFY(!Backend::isValidProxyUrl("ftp://127.0.0.1:21"));
        QVERIFY(!Backend::isValidProxyUrl("http://127.0.0.1"));
        QVERIFY(!Backend::isValidProxyUrl("not-a-url"));

        // Snapshot harvests completed aria2 item, renames safely around existing file, removes temp dir
        const QJsonObject snap = engine.execute({"--json", "snapshot"}, &err).toObject();
        QVERIFY(err.isEmpty());
        QVERIFY(removedComplete);
        QVERIFY(QFileInfo::exists(dlDir + "/ubuntu (1).iso"));
        QVERIFY(!QFileInfo::exists(tempJobDir));
        const QJsonArray completed = snap.value("completed").toArray();
        QCOMPARE(completed.size(), 1);
        QCOMPARE(completed.first().toObject().value("path").toString(), dlDir + "/ubuntu (1).iso");
        QCOMPARE(snap.value("active").toArray().size(), 1);

        // Canceling the same GID twice deduplicates canceled.txt
        QVERIFY(engine.execute({"--json", "cancel", "GID_DUP"}, &err).isObject());
        QVERIFY(engine.execute({"--json", "cancel", "GID_DUP"}, &err).isObject());
        QCOMPARE(engine.execute({"--json", "queue"}).toArray().size(), 1);

        // Verify Bridge HTTP server guards against invalid JSON / negative Content-Length
        Backend bridgeBackend;
        auto *bridgeObj = bridgeBackend.findChild<QTcpServer *>();
        QVERIFY(bridgeObj && bridgeObj->serverPort() > 0);
        {
            QTcpSocket client;
            client.connectToHost(QHostAddress::LocalHost, bridgeObj->serverPort());
            QTRY_VERIFY_WITH_TIMEOUT(client.state() == QAbstractSocket::ConnectedState, 1000);
            client.write("POST /add HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 4\r\n\r\n{bad");
            client.flush();
            QTRY_VERIFY_WITH_TIMEOUT(client.bytesAvailable() > 0, 1000);
            QVERIFY(client.readAll().startsWith("HTTP/1.1 400"));
        }
        {
            QTcpSocket client;
            client.connectToHost(QHostAddress::LocalHost, bridgeObj->serverPort());
            QTRY_VERIFY_WITH_TIMEOUT(client.state() == QAbstractSocket::ConnectedState, 1000);
            client.write("POST /add HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: -5\r\n\r\n");
            client.flush();
            QTRY_VERIFY_WITH_TIMEOUT(client.bytesAvailable() > 0, 1000);
            QVERIFY(client.readAll().startsWith("HTTP/1.1 400"));
        }
    }

private:
    static bool write(const QString &path, const QByteArray &contents)
    {
        QFile file(path);
        return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
    }
};

QTEST_MAIN(SimpleDownloadManagerTests)
#include "simple-download-manager_tests.moc"
