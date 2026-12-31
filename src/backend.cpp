#include "backend.h"
#include "engine.h"
#include "portalpicker.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkInformation>
#include <QNetworkProxy>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QSettings>
#include <QStandardPaths>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTimer>
#include <QUrlQuery>
#include <QVersionNumber>
#include <cstdio>

Backend::Backend(QObject *parent) : QObject(parent) {
    m_engine = new DownloaderEngine(this);
    loadSettings();
    scanDependencies();
    logMessage(QStringLiteral("Started (script: %1, required missing: %2)")
                   .arg(scriptPath().isEmpty() ? QStringLiteral("none") : scriptPath())
                   .arg(m_missingRequiredCount));
    m_portalPicker = new PortalPicker(this);
    connect(m_portalPicker, &PortalPicker::folderPicked, this, &Backend::folderPicked);
    connect(m_portalPicker, &PortalPicker::filePicked, this, &Backend::torrentPicked);
    connect(m_engine, &DownloaderEngine::jobFinished, this, [this]() { refreshQuietly(); });
    // Headless CLI commands construct a QCoreApplication and never run an
    // event loop, so there is no point starting a background snapshot there.
    if (qobject_cast<QGuiApplication *>(QCoreApplication::instance())) {
        initNetworkMonitor();
        refresh();
        startBridgeServer();
        QTimer::singleShot(250, this, &Backend::checkDependencyVersions);
        QTimer::singleShot(1500, this, [this]() { checkForUpdates(true); });
    }
}

Backend::~Backend() {
    if (m_refreshProcess && m_refreshProcess->state() != QProcess::NotRunning) {
        m_refreshProcess->kill();
        m_refreshProcess->waitForFinished(1000);
    }
    if (m_formatsProcess && m_formatsProcess->state() != QProcess::NotRunning) {
        m_formatsProcess->kill();
        m_formatsProcess->waitForFinished(1000);
    }
    if (m_depsInstallProcess && m_depsInstallProcess->state() != QProcess::NotRunning) {
        m_depsInstallProcess->kill();
        m_depsInstallProcess->waitForFinished(1000);
    }
    if (m_ytdlpVersionProcess && m_ytdlpVersionProcess->state() != QProcess::NotRunning) {
        m_ytdlpVersionProcess->kill();
        m_ytdlpVersionProcess->waitForFinished(1000);
    }
    if (m_updateProcess && m_updateProcess->state() != QProcess::NotRunning) {
        m_updateProcess->kill();
        m_updateProcess->waitForFinished(1000);
    }
}

namespace {

QString envOverride(const char *primary, const char *legacy) {
    const QString value = qEnvironmentVariable(primary);
    return value.isEmpty() ? qEnvironmentVariable(legacy) : value;
}

} // namespace

QString Backend::scriptPath() const {
    const QString fromEnvironment = envOverride("SDM_SCRIPT", "OMA_QDL_SCRIPT");
    if (!fromEnvironment.isEmpty() && QFile::exists(fromEnvironment))
        return fromEnvironment;

    // Installed location first, then the source tree next to a dev build.
    const QString candidates[] = {
        "/usr/share/simple-download-manager/integrated-downloader.sh",
        "/usr/local/share/simple-download-manager/integrated-downloader.sh",
        "/usr/share/oma-qdl/integrated-downloader.sh",
        "/usr/local/share/oma-qdl/integrated-downloader.sh",
        QCoreApplication::applicationDirPath() + "/../data/integrated-downloader.sh",
        QCoreApplication::applicationDirPath() + "/../../data/integrated-downloader.sh"
    };
    for (const auto &path : candidates)
        if (QFile::exists(path))
            return QFileInfo(path).absoluteFilePath();
    return {};
}

bool Backend::useNativeEngine() const {
#ifdef Q_OS_WIN
    return envOverride("SDM_SCRIPT", "OMA_QDL_SCRIPT").isEmpty();
#else
    return qEnvironmentVariable("SDM_NATIVE_ENGINE") == QStringLiteral("1")
           && envOverride("SDM_SCRIPT", "OMA_QDL_SCRIPT").isEmpty();
#endif
}

QJsonObject Backend::command(const QStringList &args, QString *error, int timeoutMs) {
    if (useNativeEngine() && m_engine) {
        m_engine->setEnvironment(scriptEnvironment());
        QString engineErr;
        const QJsonValue res = m_engine->execute(args, &engineErr);
        if (!engineErr.isEmpty()) {
            logMessage(QStringLiteral("CMD failed (%1): %2").arg(args.join(' '), engineErr));
            if (error)
                *error = engineErr;
            return {};
        }
        return QJsonObject{{QStringLiteral("ok"), true}, {QStringLiteral("data"), res}};
    }

    const QString program = scriptPath();
    if (program.isEmpty()) {
        if (error)
            *error = tr("The downloader script is not installed");
        return {};
    }

    QProcess process;
    process.setProcessEnvironment(scriptEnvironment());
    process.start("bash", QStringList{program} + args);
    if (!process.waitForStarted(3000)) {
        if (error)
            *error = tr("Could not start the downloader script");
        return {};
    }
    if (!process.waitForFinished(timeoutMs)) {
        process.kill();
        process.waitForFinished(1000);
        if (error)
            *error = tr("The downloader script did not respond");
        return {};
    }

    const QString standardError = QString::fromUtf8(process.readAllStandardError()).trimmed();
    if (process.exitCode() != 0) {
        const QString err = standardError.isEmpty() ? tr("The downloader script failed") : standardError;
        logMessage(QStringLiteral("CMD failed (%1): %2").arg(args.join(' '), err));
        if (error)
            *error = err;
        return {};
    }
    if (!qEnvironmentVariableIsEmpty("SDM_DEBUG"))
        logMessage(QStringLiteral("CMD ok: %1").arg(args.join(' ')));

    QJsonParseError parseError;
    const QJsonDocument document = QJsonDocument::fromJson(process.readAllStandardOutput(), &parseError);
    if (parseError.error != QJsonParseError::NoError || !document.isObject()) {
        if (error)
            *error = tr("Invalid response from the downloader script");
        return {};
    }
    const QJsonObject object = document.object();
    if (!object.value("ok").toBool(false)) {
        if (error)
            *error = standardError.isEmpty() ? tr("The downloader script failed") : standardError;
        return {};
    }
    return object;
}

QJsonValue Backend::data(const QStringList &args, QString *error, int timeoutMs) {
    return command(args, error, timeoutMs).value("data");
}

void Backend::setStatus(const QString &message) {
    if (m_status == message)
        return;
    m_status = message;
    if (!message.isEmpty())
        logMessage(QStringLiteral("Status: ") + message);
    emit statusChanged();
}

void Backend::setBusy(bool busy) {
    if (m_busy == busy)
        return;
    m_busy = busy;
    emit busyChanged();
}

void Backend::refresh() {
    requestRefresh(false, false);
}

// The 2.5 s background refresh should not flash the busy spinner; it is not
// something the user asked for and the window stays usable while it runs.
void Backend::refreshQuietly() {
    requestRefresh(true, false);
}

void Backend::refreshAfterAction() {
    requestRefresh(false, true);
}

void Backend::requestRefresh(bool quiet, bool afterAction) {
    // One snapshot at a time. Actions may request a refresh while a snapshot
    // is still running; coalesce those into a single follow-up. If an action
    // changed state, the in-flight snapshot is stale and must not be applied.
    if (m_refreshProcess) {
        if (m_refreshPending)
            m_pendingQuiet = m_pendingQuiet && quiet;
        else
            m_pendingQuiet = quiet;
        m_refreshPending = true;
        if (afterAction)
            m_discardCurrentRefresh = true;
        return;
    }
    m_refreshQuiet = quiet;
    startRefresh();
}

void Backend::startRefresh() {
    if (useNativeEngine() && m_engine) {
        setBusy(!m_refreshQuiet);
        m_engine->setEnvironment(scriptEnvironment());
        QString err;
        const QJsonValue snap = m_engine->execute({QStringLiteral("--json"), QStringLiteral("snapshot")}, &err);
        if (err.isEmpty() && snap.isObject() && !m_discardCurrentRefresh)
            applySnapshot(snap.toObject());
        m_discardCurrentRefresh = false;
        m_refreshPending = false;
        setBusy(false);
        return;
    }

    const QString program = scriptPath();
    if (program.isEmpty()) {
        setBusy(false);
        return;
    }

    setBusy(!m_refreshQuiet);
    auto *process = new QProcess(this);
    m_refreshProcess = process;

    auto finish = [this, process]() {
        if (m_refreshProcess != process)
            return false;
        m_refreshProcess = nullptr;
        process->deleteLater();
        return true;
    };

    connect(process, &QProcess::errorOccurred, this, [this, finish] {
        if (!finish())
            return;
        if (!m_discardCurrentRefresh)
            refreshLegacy();
        m_discardCurrentRefresh = false;
        if (m_refreshPending) {
            m_refreshPending = false;
            m_refreshQuiet = m_pendingQuiet;
            startRefresh();
        } else {
            setBusy(false);
        }
    });

    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, finish](int code, QProcess::ExitStatus status) {
        if (!finish())
            return;

        const QByteArray output = process->readAllStandardOutput();
        QJsonParseError parseError;
        const QJsonDocument document = QJsonDocument::fromJson(output, &parseError);
        const QJsonObject envelope = document.object();
        if (m_discardCurrentRefresh) {
            // An action already changed the state this snapshot describes.
        } else if (code == 0 && status == QProcess::NormalExit &&
                   parseError.error == QJsonParseError::NoError && document.isObject() &&
                   envelope.value("ok").toBool(false) && envelope.value("data").isObject()) {
            applySnapshot(envelope.value("data").toObject());
        } else {
            // Older script versions do not have the snapshot command.
            refreshLegacy();
        }
        m_discardCurrentRefresh = false;

        if (m_refreshPending) {
            m_refreshPending = false;
            m_refreshQuiet = m_pendingQuiet;
            startRefresh();
        } else {
            setBusy(false);
        }
    });

    process->setProcessEnvironment(scriptEnvironment());
    process->start("bash", {program, "--json", "snapshot"});
}

void Backend::applySnapshot(const QJsonObject &data) {
    m_active = data.value("active").toArray().toVariantList();
    emit activeChanged();

    m_queue = data.value("queue").toArray().toVariantList();
    emit queueChanged();

    const QString limit = data.value("limit").toString("0");
    if (limit != m_speedLimit) {
        m_speedLimit = limit;
        emit speedLimitChanged();
    }

    m_history = data.value("history").toArray().toVariantList();
    emit historyChanged();

    const QVariantList previous = m_completed;
    const QVariantList next = data.value("completed").toArray().toVariantList();
    if (m_haveCompletedSnapshot) {
        QSet<QString> seen;
        for (const auto &entry : previous)
            seen.insert(entry.toMap().value("text").toString());
        for (const auto &entry : next) {
            const QString text = entry.toMap().value("text").toString();
            if (!text.isEmpty() && !seen.contains(text)) {
                seen.insert(text);
                emit taskFinished(text);
            }
        }
    }
    m_completed = next;
    m_haveCompletedSnapshot = true;
    emit completedChanged();

    if (m_finishInBackground && m_active.isEmpty()) {
        m_finishInBackground = false;
        emit finishInBackgroundChanged();
        emit backgroundWorkFinished();
    }
}

void Backend::refreshLegacy() {
    QString error;
    const QJsonValue activeValue = data({"--json", "active"}, &error);
    if (error.isEmpty()) {
        m_active = activeValue.toArray().toVariantList();
        emit activeChanged();
    }

    error.clear();
    const QJsonValue queueValue = data({"--json", "queue"}, &error);
    if (error.isEmpty()) {
        m_queue = queueValue.toArray().toVariantList();
        emit queueChanged();
    }

    error.clear();
    const QJsonValue limitValue = data({"--json", "limit"}, &error);
    if (error.isEmpty()) {
        const QString limit = limitValue.toObject().value("limit").toString("0");
        if (limit != m_speedLimit) {
            m_speedLimit = limit;
            emit speedLimitChanged();
        }
    }

    error.clear();
    const QJsonValue historyValue = data({"--json", "history"}, &error);
    if (error.isEmpty()) {
        m_history = historyValue.toArray().toVariantList();
        emit historyChanged();
    }

    error.clear();
    const QJsonValue completedValue = data({"--json", "completed"}, &error);
    if (error.isEmpty()) {
        const QVariantList previous = m_completed;
        const QVariantList next = completedValue.toArray().toVariantList();
        if (m_haveCompletedSnapshot) {
            QSet<QString> seen;
            for (const auto &entry : previous)
                seen.insert(entry.toMap().value("text").toString());
            for (const auto &entry : next) {
                const QString text = entry.toMap().value("text").toString();
                if (!text.isEmpty() && !seen.contains(text)) {
                    seen.insert(text);
                    emit taskFinished(text);
                }
            }
        }
        m_completed = next;
        m_haveCompletedSnapshot = true;
        emit completedChanged();
    }
}

void Backend::runAction(const QStringList &args, const QString &message) {
    QString error;
    command(args, &error);
    refreshAfterAction();
    setStatus(error.isEmpty() ? message : tr("Error: %1").arg(error));
}

void Backend::runActions(const QList<QStringList> &commands, const QString &message) {
    if (commands.isEmpty())
        return;

    QString error;
    for (const auto &args : commands) {
        QString stepError;
        command(args, &stepError);
        if (!stepError.isEmpty())
            error = stepError;
    }
    refreshAfterAction();
    setStatus(error.isEmpty() ? message : tr("Error: %1").arg(error));
}

void Backend::add(const QString &url) {
    if (url.trimmed().isEmpty()) {
        setStatus(tr("Enter a URL first"));
        return;
    }
    runAction({"--json", "add", url.trimmed()}, tr("Download queued"));
}

void Backend::addMedia(const QString &url) {
    if (url.trimmed().isEmpty()) {
        setStatus(tr("Enter a URL first"));
        return;
    }
    runAction({"--json", "media", url.trimmed()}, tr("Media download started"));
}

QVariantList Backend::formats(const QString &url, bool playlist) {
    if (url.trimmed().isEmpty()) {
        setStatus(tr("Enter a URL first"));
        return {};
    }
    QString error;
    const QJsonValue value = data({"--json", "formats", url.trimmed(),
                                   playlist ? "true" : "false"}, &error, 30000);
    if (!error.isEmpty()) {
        setStatus(tr("Error: %1").arg(error));
        return {};
    }
    const QVariantList result = value.toArray().toVariantList();
    if (result.isEmpty())
        setStatus(tr("No formats found for this URL"));
    return result;
}

// Fetching with -J can take several seconds, so the dialog uses this instead
// of the blocking helper above.
void Backend::fetchFormats(const QString &url, bool playlist) {
    const QString trimmed = url.trimmed();
    if (useNativeEngine() && m_engine) {
        if (trimmed.isEmpty()) {
            const QString message = tr("Enter a URL first");
            setStatus(message);
            emit formatsFailed(message);
            return;
        }
        m_engine->setEnvironment(scriptEnvironment());
        m_engine->fetchFormats(
            trimmed, playlist,
            [this](const QVariantList &list) { emit formatsReady(list); },
            [this](const QString &message) {
                setStatus(message);
                emit formatsFailed(message);
            });
        return;
    }

    const QString program = scriptPath();
    if (trimmed.isEmpty() || program.isEmpty()) {
        const QString message = trimmed.isEmpty() ? tr("Enter a URL first")
                                                  : tr("The downloader script is not installed");
        setStatus(message);
        emit formatsFailed(message);
        return;
    }

    if (m_formatsProcess) {
        // A newer request supersedes the old one. Disconnect it before killing
        // so its failure cannot clear the formats (or the spinner) of the new
        // request while we are waiting for the old process to die.
        QProcess *previous = m_formatsProcess;
        m_formatsProcess = nullptr;
        previous->disconnect(this);
        previous->kill();
        previous->waitForFinished(1000);
        previous->deleteLater();
    }

    auto *process = new QProcess(this);
    m_formatsProcess = process;
    auto *timeout = new QTimer(process);
    timeout->setSingleShot(true);
    timeout->setInterval(30000);
    connect(timeout, &QTimer::timeout, process, [process] { process->kill(); });

    auto fail = [this, process](const QString &message) {
        if (m_formatsProcess != process)
            return;
        m_formatsProcess = nullptr;
        setStatus(message);
        emit formatsFailed(message);
        process->deleteLater();
    };

    connect(process, &QProcess::errorOccurred, process, [this, process, fail] {
        process->disconnect(this);
        fail(tr("Could not fetch formats for this URL"));
    });
    connect(process, &QProcess::finished, this, [this, process, fail](int code, QProcess::ExitStatus status) {
        // A superseded process is disconnected, but guard anyway so a late
        // signal cannot overwrite the current request.
        if (m_formatsProcess != process) {
            process->deleteLater();
            return;
        }
        if (code != 0 || status != QProcess::NormalExit) {
            const QString fromScript = QString::fromUtf8(process->readAllStandardError()).trimmed();
            fail(fromScript.isEmpty() ? tr("Could not fetch formats for this URL")
                                      : tr("Error: %1").arg(fromScript));
            return;
        }

        QJsonParseError parseError;
        const QJsonDocument document = QJsonDocument::fromJson(process->readAllStandardOutput(), &parseError);
        m_formatsProcess = nullptr;
        process->deleteLater();

        if (parseError.error != QJsonParseError::NoError || !document.isObject() ||
            !document.object().value("ok").toBool(false)) {
            const QString message = tr("Could not fetch formats for this URL");
            setStatus(message);
            emit formatsFailed(message);
            return;
        }

        const QVariantList result = document.object().value("data").toArray().toVariantList();
        if (result.isEmpty()) {
            const QString message = tr("No formats found for this URL");
            setStatus(message);
            emit formatsFailed(message);
            return;
        }
        emit formatsReady(result);
    });

    process->setProcessEnvironment(scriptEnvironment());
    process->start("bash", {program, "--json", "formats", trimmed,
                            playlist ? "true" : "false"});
    timeout->start();
}

void Backend::addMediaOptions(const QString &url, bool playlist, const QString &video,
                              const QString &audio, bool subtitles, bool chapters,
                              bool description, const QString &directory) {
    if (url.trimmed().isEmpty()) {
        setStatus(tr("Enter a URL first"));
        return;
    }
    const auto yesNo = [](bool value) { return value ? QString("true") : QString("false"); };
    runAction({"--json", "media_options", url.trimmed(),
               yesNo(playlist), video.trimmed(), audio.trimmed(),
               yesNo(subtitles), yesNo(chapters), yesNo(description), directory.trimmed()},
              tr("Media download started"));
}

void Backend::pause(const QString &id) {
    runAction({"--json", "pause", id}, tr("Paused"));
}

void Backend::resume(const QString &id) {
    runAction({"--json", "resume", id}, tr("Resumed"));
}

void Backend::cancel(const QString &id) {
    runAction({"--json", "cancel", id}, tr("Canceled"));
}

void Backend::retry(const QString &kind, const QString &value) {
    runAction({"--json", "retry", kind, value}, tr("Queued again"));
}

void Backend::clearItem(const QString &kind, const QString &value) {
    runAction({"--json", "clear", kind, value}, tr("Cleared"));
}

void Backend::pauseMany(const QStringList &ids) {
    QList<QStringList> commands;
    for (const auto &id : ids)
        commands.append({"--json", "pause", id});
    runActions(commands, tr("Paused"));
}

void Backend::resumeMany(const QStringList &ids) {
    QList<QStringList> commands;
    for (const auto &id : ids)
        commands.append({"--json", "resume", id});
    runActions(commands, tr("Resumed"));
}

void Backend::cancelMany(const QStringList &ids) {
    QList<QStringList> commands;
    for (const auto &id : ids)
        commands.append({"--json", "cancel", id});
    runActions(commands, tr("Canceled"));
}

void Backend::retryItems(const QStringList &kinds, const QStringList &values) {
    QList<QStringList> commands;
    const int count = kinds.size() < values.size() ? kinds.size() : values.size();
    for (int i = 0; i < count; ++i)
        if (!kinds.at(i).isEmpty() && !values.at(i).isEmpty())
            commands.append({"--json", "retry", kinds.at(i), values.at(i)});
    runActions(commands, tr("Queued again"));
}

void Backend::clearItems(const QStringList &kinds, const QStringList &values) {
    QList<QStringList> commands;
    const int count = kinds.size() < values.size() ? kinds.size() : values.size();
    for (int i = 0; i < count; ++i)
        if (!kinds.at(i).isEmpty() && !values.at(i).isEmpty())
            commands.append({"--json", "clear", kinds.at(i), values.at(i)});
    runActions(commands, tr("Cleared"));
}

void Backend::clearHistory(const QStringList &texts) {
    QList<QStringList> commands;
    for (const auto &text : texts)
        commands.append({"--json", "history_clear", text});
    runActions(commands, tr("History cleared"));
}

void Backend::clearCompleted(const QStringList &texts) {
    QList<QStringList> commands;
    for (const auto &text : texts)
        commands.append({"--json", "completed_clear", text});
    runActions(commands, tr("Completed cleared"));
}

void Backend::setSpeedLimit(const QString &value) {
    const QString speed = value.trimmed();
    if (speed.isEmpty()) {
        setStatus(tr("Enter a speed such as 2M or 500K"));
        return;
    }
    runAction({"--json", "setlimit", speed}, tr("Speed limit set to %1").arg(speed));
}

QString Backend::logValue(const QString &text) {
    const int separator = text.indexOf(" | ");
    return separator >= 0 ? text.mid(separator + 3) : text;
}

QString Backend::resolveCompletedPath(const QVariantMap &item) const {
    const QString stored = item.value("path").toString();
    if (!stored.isEmpty() && QFileInfo::exists(stored))
        return stored;

    QString name = logValue(item.value("text").toString());
    static const QRegularExpression more(QStringLiteral(" \\(\\+ \\d+ more\\)$"));
    name.remove(more);
    if (name.isEmpty())
        return {};

    QStringList roots;
    // Tests and custom layouts can point the lookup at extra folders.
    const QString overrides = envOverride("SDM_SEARCH_DIRS", "OMA_QDL_SEARCH_DIRS");
    if (!overrides.isEmpty())
        roots << overrides.split(QDir::listSeparator(), Qt::SkipEmptyParts);
    roots << QStandardPaths::writableLocation(QStandardPaths::DownloadLocation)
          << QStandardPaths::writableLocation(QStandardPaths::MoviesLocation)
          << QStandardPaths::writableLocation(QStandardPaths::MusicLocation)
          << QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
    roots.removeAll(QString());

    for (const QString &root : roots) {
        const QString direct = root + "/" + name;
        if (QFileInfo::exists(direct))
            return direct;

        // Media can be saved in a subfolder of the chosen destination.
        const QDir directory(root);
        const QStringList subdirectories = directory.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString &subdirectory : subdirectories) {
            const QString nested = root + "/" + subdirectory + "/" + name;
            if (QFileInfo::exists(nested))
                return nested;
        }
    }
    return {};
}

void Backend::launch(const QString &target) {
    const QString override = envOverride("SDM_OPEN", "OMA_QDL_OPEN");
    if (!override.isEmpty()) {
        if (!QProcess::startDetached(override, {target}))
            setStatus(tr("Could not open %1").arg(target));
        return;
    }
#ifdef Q_OS_WIN
    const QUrl url = QFileInfo::exists(target) ? QUrl::fromLocalFile(target) : QUrl::fromUserInput(target);
    if (!QDesktopServices::openUrl(url))
        setStatus(tr("Could not open %1").arg(target));
#else
    if (!QProcess::startDetached(QStringLiteral("xdg-open"), {target})) {
        const QUrl url = QFileInfo::exists(target) ? QUrl::fromLocalFile(target) : QUrl::fromUserInput(target);
        if (!QDesktopServices::openUrl(url))
            setStatus(tr("Could not open %1").arg(target));
    }
#endif
}

void Backend::copyText(const QString &text) {
    if (text.isEmpty()) {
        setStatus(tr("Nothing to copy"));
        return;
    }
    auto *gui = qobject_cast<QGuiApplication *>(QCoreApplication::instance());
    if (!gui) {
        setStatus(tr("Clipboard is not available"));
        return;
    }
    gui->clipboard()->setText(text);
    setStatus(tr("Copied to clipboard"));
}

QString Backend::localFilePath(const QUrl &url) const {
    return url.isLocalFile() ? url.toLocalFile() : url.toString();
}

void Backend::openCompleted(const QVariantMap &item) {
    const QString path = resolveCompletedPath(item);
    if (path.isEmpty()) {
        setStatus(tr("File not found"));
        return;
    }
    launch(path);
    setStatus(tr("Opening %1").arg(QFileInfo(path).fileName()));
}

void Backend::revealCompleted(const QVariantMap &item) {
    const QString path = resolveCompletedPath(item);
    if (path.isEmpty()) {
        setStatus(tr("File not found"));
        return;
    }
    const QFileInfo info(path);
#ifdef Q_OS_WIN
    if (envOverride("SDM_OPEN", "OMA_QDL_OPEN").isEmpty() && !info.isDir()) {
        const QString arg = QStringLiteral("/select,") + QDir::toNativeSeparators(info.absoluteFilePath());
        if (!QProcess::startDetached(QStringLiteral("explorer.exe"), {arg}))
            launch(info.absolutePath());
        setStatus(tr("Showing %1").arg(info.fileName()));
        return;
    }
#endif
    launch(info.isDir() ? info.absoluteFilePath() : info.absolutePath());
    setStatus(tr("Showing %1").arg(info.fileName()));
}

void Backend::copyCompleted(const QVariantMap &item) {
    QString value = resolveCompletedPath(item);
    if (value.isEmpty())
        value = logValue(item.value("text").toString());
    copyText(value);
}

void Backend::openHistory(const QVariantMap &item) {
    const QString value = logValue(item.value("text").toString());
    if (value.isEmpty()) {
        setStatus(tr("Nothing to open"));
        return;
    }
    if (QFileInfo::exists(value)) {
        launch(value);
        setStatus(tr("Opening %1").arg(QFileInfo(value).fileName()));
        return;
    }
    if (value.startsWith("http://") || value.startsWith("https://") ||
        value.startsWith("ftp://") || value.startsWith("magnet:")) {
        launch(value);
        setStatus(tr("Opening link"));
        return;
    }
    setStatus(tr("File not found"));
}

void Backend::copyHistory(const QVariantMap &item) {
    copyText(logValue(item.value("text").toString()));
}

void Backend::setInstallingDependencies(bool installing) {
    if (m_installingDependencies == installing)
        return;
    m_installingDependencies = installing;
    emit installingDependenciesChanged();
}

static QString settingsFilePath() {
    const QString base = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation);
    return base + QStringLiteral("/simple-download-manager/settings.ini");
}

void Backend::loadSettings() {
    QSettings settings(settingsFilePath(), QSettings::IniFormat);
    const QString dir = settings.value(QStringLiteral("defaultDownloadDir"), QStringLiteral("~/Downloads")).toString().trimmed();
    m_defaultDownloadDir = dir.isEmpty() ? QStringLiteral("~/Downloads") : dir;
    m_maxConcurrentDownloads = qBound(1, settings.value(QStringLiteral("maxConcurrentDownloads"), 3).toInt(), 10);
    const QString browser = settings.value(QStringLiteral("cookiesBrowser"), QStringLiteral("none")).toString().trimmed().toLower();
    m_cookiesBrowser = browser.isEmpty() ? QStringLiteral("none") : browser;
    m_proxyUrl = settings.value(QStringLiteral("proxyUrl"), QString()).toString().trimmed();
    m_lastUpdateCheck = settings.value(QStringLiteral("lastUpdateCheck"), 0).toLongLong();
}

void Backend::saveSettings() const {
    QSettings settings(settingsFilePath(), QSettings::IniFormat);
    settings.setValue(QStringLiteral("defaultDownloadDir"), m_defaultDownloadDir);
    settings.setValue(QStringLiteral("maxConcurrentDownloads"), m_maxConcurrentDownloads);
    settings.setValue(QStringLiteral("cookiesBrowser"), m_cookiesBrowser);
    settings.setValue(QStringLiteral("proxyUrl"), m_proxyUrl);
    settings.setValue(QStringLiteral("lastUpdateCheck"), m_lastUpdateCheck);
    settings.sync();
}

QString Backend::managedBinDir() {
    return QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/bin");
}

QString Backend::singleInstanceServerName() {
    QString user = qEnvironmentVariable("USER");
    if (user.isEmpty())
        user = qEnvironmentVariable("USERNAME");
    if (user.isEmpty())
        user = QStringLiteral("default");
    static const QRegularExpression bad(QStringLiteral("[^A-Za-z0-9_-]"));
    user.replace(bad, QStringLiteral("_"));
    return QStringLiteral("simple-download-manager-") + user;
}

void Backend::registerWindowsUriScheme(const QString &exePath) {
#ifdef Q_OS_WIN
    if (exePath.isEmpty())
        return;
    const QString nativeExe = QDir::toNativeSeparators(exePath);
    QSettings reg(QStringLiteral("HKEY_CURRENT_USER\\Software\\Classes\\simple-download-manager"),
                  QSettings::NativeFormat);
    reg.setValue(QStringLiteral("."), QStringLiteral("URL:Simple Download Manager Protocol"));
    reg.setValue(QStringLiteral("URL Protocol"), QString());
    reg.setValue(QStringLiteral("DefaultIcon/."), QStringLiteral("\"%1\",0").arg(nativeExe));
    reg.setValue(QStringLiteral("shell/open/command/."),
                 QStringLiteral("\"%1\" ").arg(nativeExe) + QStringLiteral("\"%1\""));
    reg.sync();
#else
    Q_UNUSED(exePath)
#endif
}

QString Backend::windowsDepsInstallerScript(const QString &binDir, bool installAria2,
                                            bool installYtdlp, bool installFfmpeg) {
    QString quotedBin = binDir;
    quotedBin.replace(QLatin1Char('\''), QStringLiteral("''"));
    QString script = QStringLiteral(
        "$ErrorActionPreference = 'Stop'\n"
        "$binDir = '%1'\n"
        "New-Item -ItemType Directory -Force -Path $binDir | Out-Null\n"
        "$tmp = Join-Path $env:TEMP ('sdm-deps-' + [guid]::NewGuid().ToString('N').Substring(0,8))\n"
        "New-Item -ItemType Directory -Force -Path $tmp | Out-Null\n"
        "try {\n").arg(quotedBin);
    if (installYtdlp) {
        script += QStringLiteral(
            "  Write-Output 'Installing latest yt-dlp.exe...'\n"
            "  $ytUrl = 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe'\n"
            "  Invoke-WebRequest -Uri $ytUrl -OutFile (Join-Path $binDir 'yt-dlp.exe')\n");
    }
    if (installAria2) {
        script += QStringLiteral(
            "  Write-Output 'Installing aria2c.exe...'\n"
            "  $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/aria2/aria2/releases/latest'\n"
            "  $asset = $rel.assets | Where-Object { $_.name -match 'win-64bit.*\\.zip$' } | Select-Object -First 1\n"
            "  if (-not $asset) { throw 'aria2 Windows archive not found' }\n"
            "  $zip = Join-Path $tmp 'aria2.zip'\n"
            "  Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip\n"
            "  Expand-Archive -Path $zip -DestinationPath (Join-Path $tmp 'aria2') -Force\n"
            "  $exe = Get-ChildItem -Path (Join-Path $tmp 'aria2') -Recurse -Filter 'aria2c.exe' | Select-Object -First 1\n"
            "  if (-not $exe) { throw 'aria2c.exe missing from archive' }\n"
            "  Copy-Item -Path $exe.FullName -Destination (Join-Path $binDir 'aria2c.exe') -Force\n");
    }
    if (installFfmpeg) {
        script += QStringLiteral(
            "  Write-Output 'Installing ffmpeg.exe...'\n"
            "  $ffUrl = 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip'\n"
            "  $zip = Join-Path $tmp 'ffmpeg.zip'\n"
            "  Invoke-WebRequest -Uri $ffUrl -OutFile $zip\n"
            "  Expand-Archive -Path $zip -DestinationPath (Join-Path $tmp 'ffmpeg') -Force\n"
            "  foreach ($name in @('ffmpeg.exe', 'ffprobe.exe')) {\n"
            "    $exe = Get-ChildItem -Path (Join-Path $tmp 'ffmpeg') -Recurse -Filter $name | Select-Object -First 1\n"
            "    if ($exe) { Copy-Item -Path $exe.FullName -Destination (Join-Path $binDir $name) -Force }\n"
            "  }\n");
    }
    script += QStringLiteral(
        "} finally {\n"
        "  Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $tmp\n"
        "}\n");
    return script;
}

QProcessEnvironment Backend::scriptEnvironment() const {
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
#ifdef Q_OS_WIN
    const QStringList extraDirs = {
        managedBinDir(),
        QCoreApplication::applicationDirPath(),
        QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("bin")),
    };
    const QString existingPath = env.value(QStringLiteral("PATH"));
    QStringList parts = extraDirs;
    if (!existingPath.isEmpty())
        parts << existingPath;
    env.insert(QStringLiteral("PATH"), parts.join(QDir::listSeparator()));
#endif
    if (!m_defaultDownloadDir.isEmpty())
        env.insert(QStringLiteral("QDL_DOWNLOAD_DIR"), m_defaultDownloadDir);
    env.insert(QStringLiteral("QDL_MAX_CONCURRENT"), QString::number(m_maxConcurrentDownloads));
    if (!m_cookiesBrowser.isEmpty() && m_cookiesBrowser != QLatin1String("none"))
        env.insert(QStringLiteral("QDL_COOKIES_BROWSER"), m_cookiesBrowser);
    else
        env.remove(QStringLiteral("QDL_COOKIES_BROWSER"));
    if (!m_proxyUrl.isEmpty())
        env.insert(QStringLiteral("QDL_PROXY_URL"), m_proxyUrl);
    else
        env.remove(QStringLiteral("QDL_PROXY_URL"));
    return env;
}

void Backend::setDefaultDownloadDir(const QString &dir) {
    const QString normalized = dir.trimmed().isEmpty() ? QStringLiteral("~/Downloads") : dir.trimmed();
    if (m_defaultDownloadDir == normalized)
        return;
    m_defaultDownloadDir = normalized;
    saveSettings();
    emit settingsChanged();
}

bool Backend::isValidProxyUrl(const QString &url) {
    const QString trimmed = url.trimmed();
    if (trimmed.isEmpty())
        return true;
    const QUrl parsed(trimmed);
    const QString scheme = parsed.scheme().toLower();
    return (scheme == QLatin1String("http") || scheme == QLatin1String("https")
            || scheme == QLatin1String("socks5"))
           && !parsed.host().isEmpty() && parsed.port() > 0;
}

void Backend::applyNetworkProxy() {
    if (!m_network)
        return;
    if (m_proxyUrl.isEmpty() || !isValidProxyUrl(m_proxyUrl)) {
        m_network->setProxy(QNetworkProxy::DefaultProxy);
        return;
    }
    const QUrl parsed(m_proxyUrl);
    const QNetworkProxy::ProxyType type =
        (parsed.scheme().compare(QLatin1String("socks5"), Qt::CaseInsensitive) == 0)
            ? QNetworkProxy::Socks5Proxy
            : QNetworkProxy::HttpProxy;
    QNetworkProxy proxy(type, parsed.host(), static_cast<quint16>(parsed.port()));
    if (!parsed.userName().isEmpty())
        proxy.setUser(parsed.userName());
    if (!parsed.password().isEmpty())
        proxy.setPassword(parsed.password());
    m_network->setProxy(proxy);
}

QString Backend::friendlyNetworkError(const QNetworkReply *reply) {
    if (!reply)
        return tr("Network error");
    switch (reply->error()) {
    case QNetworkReply::TimeoutError:
        return tr("Request timed out — check your internet connection");
    case QNetworkReply::HostNotFoundError:
        return tr("Host not found — check DNS or internet connection");
    case QNetworkReply::ConnectionRefusedError:
        return tr("Connection refused by remote server");
    case QNetworkReply::ProxyConnectionRefusedError:
    case QNetworkReply::ProxyConnectionClosedError:
    case QNetworkReply::ProxyNotFoundError:
    case QNetworkReply::ProxyTimeoutError:
        return tr("Proxy connection failed — verify proxy settings");
    case QNetworkReply::SslHandshakeFailedError:
        return tr("TLS/SSL handshake failed");
    default:
        return reply->errorString();
    }
}

void Backend::initNetworkMonitor() {
    if (!QNetworkInformation::loadDefaultBackend())
        return;
    auto *netInfo = QNetworkInformation::instance();
    if (!netInfo)
        return;
    auto updateReachability = [this, netInfo](bool announce) {
        const auto r = netInfo->reachability();
        const bool nowOnline = (r != QNetworkInformation::Reachability::Disconnected);
        if (m_online == nowOnline)
            return;
        m_online = nowOnline;
        emit onlineChanged();
        if (!nowOnline) {
            if (announce)
                setStatus(tr("Offline — waiting for network connection"));
            logMessage(QStringLiteral("Network disconnected"));
        } else if (announce) {
            setStatus(tr("Back online"));
            logMessage(QStringLiteral("Network reachable"));
            refreshQuietly();
        }
    };
    updateReachability(false);
    connect(netInfo, &QNetworkInformation::reachabilityChanged, this, [updateReachability](auto) {
        updateReachability(true);
    });
}

void Backend::syncEngineOptions() {
    if (useNativeEngine() && m_engine) {
        m_engine->setEnvironment(scriptEnvironment());
        m_engine->syncRuntimeOptions();
    } else if (qobject_cast<QGuiApplication *>(QCoreApplication::instance())
               && !scriptPath().isEmpty()
               && envOverride("SDM_SCRIPT", "OMA_QDL_SCRIPT").isEmpty()) {
        QString err;
        command({QStringLiteral("--json"), QStringLiteral("setoptions")}, &err, 2000);
    }
}

void Backend::setMaxConcurrentDownloads(int count) {
    const int clamped = qBound(1, count, 10);
    if (m_maxConcurrentDownloads == clamped)
        return;
    m_maxConcurrentDownloads = clamped;
    saveSettings();
    emit settingsChanged();
    syncEngineOptions();
}

void Backend::setCookiesBrowser(const QString &browser) {
    const QString normalized = browser.trimmed().isEmpty() ? QStringLiteral("none") : browser.trimmed().toLower();
    if (m_cookiesBrowser == normalized)
        return;
    m_cookiesBrowser = normalized;
    saveSettings();
    emit settingsChanged();
}

void Backend::setProxyUrl(const QString &url) {
    const QString normalized = url.trimmed();
    if (!isValidProxyUrl(normalized)) {
        setStatus(tr("Invalid proxy URL — use http://host:port or socks5://host:port"));
        return;
    }
    if (m_proxyUrl == normalized)
        return;
    m_proxyUrl = normalized;
    saveSettings();
    applyNetworkProxy();
    emit settingsChanged();
    syncEngineOptions();
}

void Backend::resetSettings() {
    m_defaultDownloadDir = QStringLiteral("~/Downloads");
    m_maxConcurrentDownloads = 3;
    m_cookiesBrowser = QStringLiteral("none");
    m_proxyUrl.clear();
    saveSettings();
    applyNetworkProxy();
    emit settingsChanged();
    syncEngineOptions();
    setStatus(tr("Settings reset to defaults"));
}

void Backend::setFinishInBackground(bool enabled) {
    if (m_finishInBackground == enabled)
        return;
    m_finishInBackground = enabled;
    emit finishInBackgroundChanged();
}

bool Backend::chooseFolder(const QString &target, const QString &currentPath) {
    if (!m_portalPicker)
        return false;
    return m_portalPicker->chooseFolder(tr("Choose Download Folder"), currentPath, target);
}

bool Backend::chooseTorrentFile(const QString &currentPath) {
    if (!m_portalPicker)
        return false;
    return m_portalPicker->chooseTorrentFile(tr("Select .torrent file"), currentPath);
}

void Backend::pauseAllAndQuit() {
    for (const QVariant &item : m_active) {
        const QVariantMap map = item.toMap();
        const QString id = map.value(QStringLiteral("id")).toString();
        const QString state = map.value(QStringLiteral("state")).toString().toLower();
        if (!id.isEmpty() && state != QLatin1String("paused") && state != QLatin1String("done") &&
            state != QLatin1String("complete")) {
            QString err;
            command({"--json", "pause", id}, &err, 5000);
        }
    }
    QCoreApplication::quit();
}

QString Backend::appVersion() const {
    const QString v = QCoreApplication::applicationVersion().trimmed();
    return v.isEmpty() ? QStringLiteral("1.5.1") : v;
}

void Backend::checkForUpdates(bool automatic) {
    if (m_checkingUpdate || m_updatingApp)
        return;
    if (!m_online) {
        if (!automatic) {
            m_updateStatus = tr("Offline — connect to the internet to check for updates");
            emit updateStateChanged();
        }
        return;
    }
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    if (automatic && m_lastUpdateCheck > 0 && (now - m_lastUpdateCheck) < 86400)
        return;

    m_checkingUpdate = true;
    if (!automatic)
        m_updateStatus = tr("Checking for updates…");
    emit updateStateChanged();

    if (!m_network) {
        m_network = new QNetworkAccessManager(this);
        applyNetworkProxy();
    }

    auto finishWith = [this, automatic, now](const QString &latest, const QString &errorMsg) {
        m_checkingUpdate = false;
        if (!errorMsg.isEmpty()) {
            if (!automatic)
                m_updateStatus = errorMsg;
            emit updateStateChanged();
            return;
        }
        if (latest.isEmpty()) {
            if (!automatic)
                m_updateStatus = tr("No releases found yet");
            emit updateStateChanged();
            return;
        }
        m_lastUpdateCheck = now;
        saveSettings();
        m_latestVersion = latest;
        const QVersionNumber latestVer = QVersionNumber::fromString(latest);
        const QVersionNumber currentVer = QVersionNumber::fromString(appVersion());
        m_updateAvailable = !latestVer.isNull() && !currentVer.isNull() && (latestVer > currentVer);
        if (m_updateAvailable)
            m_updateStatus = tr("Update available: v%1").arg(latest);
        else if (!automatic)
            m_updateStatus = tr("Up to date (v%1)").arg(appVersion());
        emit updateStateChanged();
    };

    QNetworkRequest req(QUrl(QStringLiteral("https://github.com/gskumar-lab/oma-qdl/releases/latest")));
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("simple-download-manager/%1").arg(appVersion()));
    req.setTransferTimeout(6000);

    QNetworkReply *reply = m_network->head(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, finishWith]() {
        const auto err = reply->error();
        const QUrl location = reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
        reply->deleteLater();

        if (err == QNetworkReply::NoError) {
            const QString locStr = location.toString();
            const int tagIdx = locStr.lastIndexOf(QStringLiteral("/tag/"));
            if (tagIdx >= 0) {
                QString latest = locStr.mid(tagIdx + 5).trimmed();
                if (latest.startsWith(QLatin1Char('v')))
                    latest.remove(0, 1);
                if (!latest.isEmpty()) {
                    finishWith(latest, {});
                    return;
                }
            }
        }

        // Fall back to repository tags when no GitHub Release object is published.
        QNetworkRequest tagReq(QUrl(QStringLiteral("https://api.github.com/repos/gskumar-lab/oma-qdl/tags?per_page=10")));
        tagReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("simple-download-manager/%1").arg(appVersion()));
        tagReq.setRawHeader("Accept", "application/vnd.github+json");
        tagReq.setTransferTimeout(6000);
        QNetworkReply *tagReply = m_network->get(tagReq);
        connect(tagReply, &QNetworkReply::finished, this, [tagReply, finishWith]() {
            const auto tagErr = tagReply->error();
            const QString friendlyErr = friendlyNetworkError(tagReply);
            const QByteArray body = tagReply->readAll();
            tagReply->deleteLater();

            if (tagErr != QNetworkReply::NoError) {
                finishWith({}, tr("Could not check for updates: %1").arg(friendlyErr));
                return;
            }

            const QJsonDocument doc = QJsonDocument::fromJson(body);
            if (!doc.isArray()) {
                finishWith({}, tr("Invalid update response"));
                return;
            }

            QString bestStr;
            QVersionNumber bestVer;
            for (const QJsonValue &val : doc.array()) {
                QString name = val.toObject().value(QStringLiteral("name")).toString().trimmed();
                if (name.startsWith(QLatin1Char('v')))
                    name.remove(0, 1);
                const QVersionNumber parsed = QVersionNumber::fromString(name);
                if (!parsed.isNull() && (bestVer.isNull() || parsed > bestVer)) {
                    bestVer = parsed;
                    bestStr = name;
                }
            }
            finishWith(bestStr, {});
        });
    });
}

QString Backend::windowsSelfUpdateScript(const QString &installDir, const QString &exePath) {
    QString qInstall = installDir;
    QString qExe = exePath;
    qInstall.replace(QLatin1Char('\''), QStringLiteral("''"));
    qExe.replace(QLatin1Char('\''), QStringLiteral("''"));
    return QStringLiteral(
        "$ErrorActionPreference = 'Stop'\n"
        "$installDir = '%1'\n"
        "$exePath = '%2'\n"
        "$rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/gskumar-lab/oma-qdl/releases/latest'\n"
        "$setup = $rel.assets | Where-Object { $_.name -match 'win64-setup\\.exe$' } | Select-Object -First 1\n"
        "if ($setup) {\n"
        "  $out = Join-Path $env:TEMP $setup.name\n"
        "  Write-Output ('Downloading ' + $setup.name + '...')\n"
        "  Invoke-WebRequest -Uri $setup.browser_download_url -OutFile $out\n"
        "  Start-Process -FilePath $out -ArgumentList '/SP- /VERYSILENT /NORESTART /CLOSEAPPLICATIONS'\n"
        "  exit 0\n"
        "}\n"
        "$zipAsset = $rel.assets | Where-Object { $_.name -match 'win64\\.zip$' } | Select-Object -First 1\n"
        "if (-not $zipAsset) { throw 'No Windows release asset found on GitHub' }\n"
        "$tmp = Join-Path $env:TEMP ('sdm-upd-' + [guid]::NewGuid().ToString('N').Substring(0,8))\n"
        "New-Item -ItemType Directory -Force -Path $tmp | Out-Null\n"
        "$zip = Join-Path $tmp $zipAsset.name\n"
        "Write-Output ('Downloading ' + $zipAsset.name + '...')\n"
        "Invoke-WebRequest -Uri $zipAsset.browser_download_url -OutFile $zip\n"
        "Expand-Archive -Path $zip -DestinationPath (Join-Path $tmp 'stage') -Force\n"
        "$stageExe = Get-ChildItem -Path (Join-Path $tmp 'stage') -Recurse -Filter 'simple-download-manager.exe' | Select-Object -First 1\n"
        "if (-not $stageExe) { throw 'Executable missing from release archive' }\n"
        "$stageRoot = $stageExe.DirectoryName\n"
        "$bat = Join-Path $tmp 'apply_update.cmd'\n"
        "$batBody = \"@echo off`r`nping -n 2 127.0.0.1 >nul`r`nxcopy /E /I /Y `\"$stageRoot\\*`\" `\"$installDir\\`\" >nul`r`nstart `\"`\" `\"$exePath`\"`r`nrmdir /S /Q `\"$tmp`\"`r`n\"\n"
        "Set-Content -Path $bat -Value $batBody -Encoding ASCII\n"
        "Start-Process -FilePath 'cmd.exe' -ArgumentList \"/c `\"$bat`\"\" -WindowStyle Hidden\n").arg(qInstall, qExe);
}

void Backend::applyWindowsUpdate() {
    m_updatingApp = true;
    m_updateInstalled = false;
    m_updateStatus = tr("Downloading Windows update from GitHub…");
    emit updateStateChanged();
    logMessage(QStringLiteral("Starting Windows self-update"));

    delete m_updateProcess;
    m_updateProcess = new QProcess(this);
    m_updateProcess->setProcessChannelMode(QProcess::MergedChannels);
    connect(m_updateProcess, &QProcess::readyReadStandardOutput, this, [this]() {
        if (!m_updateProcess)
            return;
        const QString chunk = QString::fromUtf8(m_updateProcess->peek(m_updateProcess->bytesAvailable()));
        for (const QString &line : chunk.split(QLatin1Char('\n'), Qt::SkipEmptyParts))
            logMessage(QStringLiteral("Update: ") + line.trimmed());
    });
    connect(m_updateProcess, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this](int exitCode, QProcess::ExitStatus status) {
                const QString out = QString::fromUtf8(m_updateProcess->readAllStandardOutput()).trimmed();
                m_updatingApp = false;
                if (status == QProcess::NormalExit && exitCode == 0) {
                    m_updateInstalled = true;
                    m_updateAvailable = false;
                    const QString targetVer = m_latestVersion.isEmpty() ? appVersion() : m_latestVersion;
                    m_updateStatus = tr("Update v%1 ready. Restarting…").arg(targetVer);
                    emit updateStateChanged();
                    QTimer::singleShot(400, qApp, &QCoreApplication::quit);
                    return;
                }
                const QStringList lines = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
                const QString tail = lines.isEmpty() ? tr("Update failed") : lines.last();
                m_updateStatus = tr("Update failed: %1").arg(tail);
                emit updateStateChanged();
            });

    const QString psScript = windowsSelfUpdateScript(QCoreApplication::applicationDirPath(),
                                                     QCoreApplication::applicationFilePath());
    m_updateProcess->start(QStringLiteral("powershell.exe"),
                           {QStringLiteral("-NoProfile"), QStringLiteral("-NonInteractive"),
                            QStringLiteral("-ExecutionPolicy"), QStringLiteral("Bypass"),
                            QStringLiteral("-Command"), psScript});
}

void Backend::applyAppUpdate() {
    if (m_updatingApp || m_checkingUpdate)
        return;

#ifdef Q_OS_WIN
    applyWindowsUpdate();
    return;
#endif

    QString repoDir;
#ifdef SDM_SOURCE_DIR
    const QString compiledDir = QStringLiteral(SDM_SOURCE_DIR);
    if (!compiledDir.isEmpty() && QDir(compiledDir + QStringLiteral("/.git")).exists())
        repoDir = compiledDir;
#endif
    if (repoDir.isEmpty()) {
        const QString parentDir = QDir(QCoreApplication::applicationDirPath() + QStringLiteral("/..")).absolutePath();
        if (QDir(parentDir + QStringLiteral("/.git")).exists())
            repoDir = parentDir;
    }
    if (repoDir.isEmpty()) {
        m_updateStatus = tr("Source repository not found. Update via your package manager or ./bin/install.");
        emit updateStateChanged();
        return;
    }

    m_updatingApp = true;
    m_updateInstalled = false;
    m_updateStatus = tr("Pulling latest changes and rebuilding…");
    emit updateStateChanged();
    logMessage(QStringLiteral("Starting app update in %1").arg(repoDir));

    delete m_updateProcess;
    m_updateProcess = new QProcess(this);
    m_updateProcess->setProcessChannelMode(QProcess::MergedChannels);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("SDM_USE_PKEXEC"), QStringLiteral("1"));
    m_updateProcess->setProcessEnvironment(env);
    connect(m_updateProcess, &QProcess::readyReadStandardOutput, this, [this]() {
        if (!m_updateProcess)
            return;
        const QString chunk = QString::fromUtf8(m_updateProcess->peek(m_updateProcess->bytesAvailable()));
        for (const QString &line : chunk.split(QLatin1Char('\n'), Qt::SkipEmptyParts))
            logMessage(QStringLiteral("Update: ") + line.trimmed());
    });
    connect(m_updateProcess, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, repoDir](int exitCode, QProcess::ExitStatus status) {
                const QString out = QString::fromUtf8(m_updateProcess->readAllStandardOutput()).trimmed();
                m_updatingApp = false;
                if (status == QProcess::NormalExit && exitCode == 0) {
                    m_updateInstalled = true;
                    m_updateAvailable = false;
                    const QString targetVer = m_latestVersion.isEmpty() ? appVersion() : m_latestVersion;
                    m_updateStatus = tr("Updated to v%1. Restart to apply.").arg(targetVer);
                } else if (exitCode == 2 || out.contains(QStringLiteral("SDM_DIRTY_REPO"))) {
                    m_updateStatus = tr("Local changes detected in %1. Commit or stash before updating.").arg(repoDir);
                } else {
                    const QStringList lines = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
                    const QString tail = lines.isEmpty() ? tr("Update failed") : lines.last();
                    m_updateStatus = tr("Update failed: %1").arg(tail);
                }
                emit updateStateChanged();
            });

    const QString script = QStringLiteral(
        "set -e\n"
        "repo=\"$1\"\n"
        "if [ -n \"$(git -C \"$repo\" status --porcelain)\" ]; then\n"
        "  echo SDM_DIRTY_REPO\n"
        "  exit 2\n"
        "fi\n"
        "git -C \"$repo\" fetch --tags origin\n"
        "git -C \"$repo\" pull --ff-only origin main\n"
        "\"$repo/bin/install\"\n");
    m_updateProcess->start(QStringLiteral("bash"), {QStringLiteral("-c"), script, QStringLiteral("sdm-update"), repoDir});
}

void Backend::restartApp() {
    QProcess::startDetached(QCoreApplication::applicationFilePath(), {});
    QCoreApplication::quit();
}

void Backend::handleUri(const QString &uri) {
    const QString trimmed = uri.trimmed();
    if (!trimmed.startsWith(QStringLiteral("simple-download-manager://"), Qt::CaseInsensitive))
        return;

    const QUrl parsed(trimmed);
    const QString host = parsed.host().toLower();
    const QUrlQuery query(parsed);
    QString targetUrl = query.queryItemValue(QStringLiteral("url"), QUrl::FullyDecoded).trimmed();
    if (targetUrl.isEmpty()) {
        // Fallback: simple-download-manager://<encoded-url>
        targetUrl = QUrl::fromPercentEncoding(trimmed.mid(QStringLiteral("simple-download-manager://").size()).toUtf8()).trimmed();
    }
    if (targetUrl.isEmpty())
        return;

    if (host == QLatin1String("media-options"))
        emit mediaOptionsRequested(targetUrl);
    else if (host == QLatin1String("media"))
        addMedia(targetUrl);
    else
        add(targetUrl);
}

QString Backend::extensionFolderPath() const {
    const QString candidates[] = {
        QStringLiteral("/usr/share/simple-download-manager/extension"),
        QStringLiteral("/usr/local/share/simple-download-manager/extension"),
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/extension"),
        QCoreApplication::applicationDirPath() + QStringLiteral("/extension"),
        QCoreApplication::applicationDirPath() + QStringLiteral("/../extension"),
        QCoreApplication::applicationDirPath() + QStringLiteral("/../../extension"),
#ifdef SDM_SOURCE_DIR
        QStringLiteral(SDM_SOURCE_DIR) + QStringLiteral("/extension"),
#endif
    };
    for (const QString &dir : candidates) {
        if (QFileInfo::exists(dir + QStringLiteral("/manifest.json")))
            return QFileInfo(dir).absoluteFilePath();
    }
    return {};
}

void Backend::openExtensionFolder() {
    const QString path = extensionFolderPath();
    if (path.isEmpty()) {
        setStatus(tr("Browser extension folder not found"));
        return;
    }
    launch(path);
    setStatus(tr("Opening extension folder"));
}

QString Backend::logFilePath() const {
#ifdef Q_OS_WIN
    const QString dataRoot = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
#else
    const QString dataRoot = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
#endif
    return dataRoot + QStringLiteral("/qdl/app.log");
}

QString Backend::troubleshootingLog() const {
    return m_logs.join(QLatin1Char('\n'));
}

void Backend::logMessage(const QString &message) {
    const QString line = QStringLiteral("[%1] %2")
                             .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss")),
                                  message);
    m_logs.append(line);
    while (m_logs.size() > 250)
        m_logs.removeFirst();

    const QString path = logFilePath();
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile file(path);
    if (file.open(QIODevice::Append | QIODevice::Text)) {
        file.write(line.toUtf8());
        file.write("\n");
    }
    if (qobject_cast<QGuiApplication *>(QCoreApplication::instance()) ||
        !qEnvironmentVariableIsEmpty("SDM_DEBUG")) {
        std::fputs(qPrintable(line + QLatin1Char('\n')), stderr);
    }
    emit troubleshootingLogChanged();
}

void Backend::clearTroubleshootingLog() {
    m_logs.clear();
    QFile::remove(logFilePath());
    emit troubleshootingLogChanged();
    setStatus(tr("Troubleshooting log cleared"));
}

void Backend::openLogFolder() {
    const QString dir = QFileInfo(logFilePath()).absolutePath();
    QDir().mkpath(dir);
    launch(dir);
    setStatus(tr("Opening log folder"));
}

void Backend::startBridgeServer() {
    if (m_bridgeServer)
        return;

    auto *server = new QTcpServer(this);
    bool listening = false;
    for (quint16 port = 38572; port <= 38576; ++port) {
        if (server->listen(QHostAddress::LocalHost, port)) {
            listening = true;
            break;
        }
    }
    if (!listening) {
        server->deleteLater();
        return;
    }
    m_bridgeServer = server;
    logMessage(QStringLiteral("Local bridge listening on 127.0.0.1:%1").arg(server->serverPort()));

    connect(server, &QTcpServer::newConnection, this, [this, server]() {
        while (QTcpSocket *socket = server->nextPendingConnection()) {
            connect(socket, &QTcpSocket::readyRead, this, [this, socket]() {
                QByteArray buf = socket->property("sdm_buf").toByteArray();
                buf.append(socket->readAll());
                socket->setProperty("sdm_buf", buf);

                auto sendJson = [socket](int code, const QByteArray &statusText, const QByteArray &jsonBody) {
                    QByteArray resp;
                    resp += "HTTP/1.1 " + QByteArray::number(code) + " " + statusText + "\r\n";
                    resp += "Content-Type: application/json\r\n";
                    resp += "Access-Control-Allow-Origin: *\r\n";
                    resp += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n";
                    resp += "Access-Control-Allow-Headers: Content-Type\r\n";
                    resp += "Content-Length: " + QByteArray::number(jsonBody.size()) + "\r\n";
                    resp += "Connection: close\r\n\r\n";
                    resp += jsonBody;
                    socket->write(resp);
                    socket->disconnectFromHost();
                };

                if (buf.size() > 1024 * 1024) {
                    sendJson(413, "Payload Too Large", "{\"ok\":false,\"error\":\"Request too large\"}");
                    return;
                }

                const int headerEnd = buf.indexOf("\r\n\r\n");
                if (headerEnd < 0)
                    return;

                const QByteArray headerBlock = buf.left(headerEnd);
                const QList<QByteArray> lines = headerBlock.split('\n');
                if (lines.isEmpty()) {
                    socket->disconnectFromHost();
                    return;
                }

                const QList<QByteArray> reqLine = lines.first().trimmed().split(' ');
                const QByteArray method = reqLine.value(0).toUpper();
                const QByteArray path = reqLine.value(1);

                int contentLength = 0;
                for (const QByteArray &line : lines) {
                    if (line.toLower().startsWith("content-length:")) {
                        bool ok = false;
                        contentLength = line.mid(15).trimmed().toInt(&ok);
                        if (!ok || contentLength < 0 || contentLength > 1024 * 1024) {
                            sendJson(400, "Bad Request", "{\"ok\":false,\"error\":\"Invalid Content-Length\"}");
                            return;
                        }
                    }
                }
                const QByteArray body = buf.mid(headerEnd + 4);
                if (body.size() < contentLength)
                    return;

                if (method == "OPTIONS") {
                    sendJson(204, "No Content", {});
                    return;
                }
                if (method == "GET" && path == "/ping") {
                    const QByteArray payload = QJsonDocument(QJsonObject{
                        {"app", "simple-download-manager"},
                        {"version", appVersion()}
                    }).toJson(QJsonDocument::Compact);
                    sendJson(200, "OK", payload);
                    return;
                }
                if (method == "POST" && path == "/add") {
                    QJsonParseError jsonErr;
                    const QJsonDocument doc = QJsonDocument::fromJson(body.left(contentLength), &jsonErr);
                    if (jsonErr.error != QJsonParseError::NoError || !doc.isObject()) {
                        sendJson(400, "Bad Request", "{\"ok\":false,\"error\":\"Invalid JSON\"}");
                        return;
                    }
                    const QJsonObject obj = doc.object();
                    const QString mode = obj.value(QStringLiteral("mode")).toString(QStringLiteral("standard"));
                    QStringList targets;
                    const QString singleUrl = obj.value(QStringLiteral("url")).toString().trimmed();
                    if (!singleUrl.isEmpty())
                        targets.append(singleUrl);
                    const QJsonArray urlArray = obj.value(QStringLiteral("urls")).toArray();
                    for (const QJsonValue &val : urlArray) {
                        const QString u = val.toString().trimmed();
                        if (!u.isEmpty() && !targets.contains(u))
                            targets.append(u);
                    }
                    if (targets.isEmpty()) {
                        sendJson(400, "Bad Request", "{\"ok\":false,\"error\":\"Missing url\"}");
                        return;
                    }
                    if (mode == QLatin1String("media-options")) {
                        emit mediaOptionsRequested(targets.first());
                    } else {
                        for (const QString &u : targets) {
                            if (mode == QLatin1String("media"))
                                addMedia(u);
                            else
                                add(u);
                        }
                    }
                    sendJson(200, "OK",
                             QJsonDocument(QJsonObject{{"ok", true}, {"count", targets.size()}}).toJson(QJsonDocument::Compact));
                    return;
                }
                sendJson(404, "Not Found", "{\"ok\":false,\"error\":\"Not found\"}");
            });
            connect(socket, &QTcpSocket::disconnected, socket, &QTcpSocket::deleteLater);
        }
    });
}

void Backend::scanDependencies() {
    struct DependencySpec {
        const char *id;
        const char *name;
        const char *role;
        bool required;
        const char *candidates[3];
    };

    static const DependencySpec specs[] = {
        {"aria2c", "aria2c", QT_TR_NOOP("Core downloader (HTTP, magnet, torrent)"), true, {"aria2c", nullptr, nullptr}},
        {"yt-dlp", "yt-dlp", QT_TR_NOOP("Media downloader"), true, {"yt-dlp", nullptr, nullptr}},
        {"ffmpeg", "ffmpeg", QT_TR_NOOP("Audio/video stream merging"), true, {"ffmpeg", nullptr, nullptr}},
#ifndef Q_OS_WIN
        {"jq", "jq", QT_TR_NOOP("JSON processor for downloader script"), true, {"jq", nullptr, nullptr}},
        {"curl", "curl", QT_TR_NOOP("HTTP client for aria2 RPC"), true, {"curl", nullptr, nullptr}},
        {"fzf", "fzf", QT_TR_NOOP("Interactive TUI menus"), false, {"fzf", nullptr, nullptr}},
        {"notify-send", "notify-send", QT_TR_NOOP("Desktop notifications"), false, {"notify-send", nullptr, nullptr}},
#endif
        {"js-runtime", "Node.js / Deno", QT_TR_NOOP("JavaScript runtime for yt-dlp"), false, {"node", "nodejs", "deno"}},
    };

    QVariantList nextList;
    int missingRequired = 0;
    int missingOptional = 0;
#ifdef Q_OS_WIN
    const QStringList localSearchDirs = {
        managedBinDir(),
        QCoreApplication::applicationDirPath(),
        QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("bin")),
    };
#endif

    for (const auto &spec : specs) {
        QString resolvedPath;
        QString resolvedCommand = QString::fromLatin1(spec.candidates[0]);
        for (const char *candidate : spec.candidates) {
            if (!candidate)
                break;
            QString found;
#ifdef Q_OS_WIN
            const QString exe = QString::fromLatin1(candidate) + QStringLiteral(".exe");
            found = QStandardPaths::findExecutable(exe, localSearchDirs);
            if (found.isEmpty())
                found = QStandardPaths::findExecutable(exe);
#endif
            if (found.isEmpty())
                found = QStandardPaths::findExecutable(QString::fromLatin1(candidate));
            if (!found.isEmpty()) {
                resolvedPath = found;
                resolvedCommand = QString::fromLatin1(candidate);
                break;
            }
        }
        const bool installed = !resolvedPath.isEmpty();
        if (!installed) {
            if (spec.required)
                ++missingRequired;
            else
                ++missingOptional;
        }

        QVariantMap entry;
        entry.insert("id", QString::fromLatin1(spec.id));
        entry.insert("name", QString::fromLatin1(spec.name));
        entry.insert("command", resolvedCommand);
        entry.insert("role", tr(spec.role));
        entry.insert("required", spec.required);
        entry.insert("installed", installed);
        entry.insert("path", resolvedPath);
        QString ver;
        QString latestVer;
        bool outdated = false;
        if (installed && QLatin1String(spec.id) == QLatin1String("yt-dlp")) {
            ver = m_installedYtDlpVersion;
            latestVer = m_latestYtDlpVersion;
            if (!ver.isEmpty()) {
                if (!latestVer.isEmpty())
                    outdated = (ver < latestVer);
                else if (ver.section('.', 0, 0).toInt() < 2026)
                    outdated = true;
            }
        }
        entry.insert("version", ver);
        entry.insert("latestVersion", latestVer);
        entry.insert("outdated", outdated);
        nextList.append(entry);
    }

    int outdatedCount = 0;
    for (const QVariant &item : nextList) {
        if (item.toMap().value("outdated").toBool())
            ++outdatedCount;
    }

    const bool changed = (nextList != m_dependencies) ||
                         (missingRequired != m_missingRequiredCount) ||
                         (missingOptional != m_missingOptionalCount) ||
                         (outdatedCount != m_outdatedCount);
    m_dependencies = nextList;
    m_missingRequiredCount = missingRequired;
    m_missingOptionalCount = missingOptional;
    m_outdatedCount = outdatedCount;
    if (changed)
        emit dependenciesChanged();
}

void Backend::updateYtDlpVersionInfo(const QString &installedVersion, const QString &latestVersion) {
    m_installedYtDlpVersion = installedVersion.trimmed();
    if (!latestVersion.trimmed().isEmpty())
        m_latestYtDlpVersion = latestVersion.trimmed();
    scanDependencies();
}

void Backend::checkDependencyVersions() {
    if (m_ytdlpVersionProcess)
        return;

    QString ytdlpPath;
    for (const QVariant &item : m_dependencies) {
        const QVariantMap map = item.toMap();
        if (map.value("id").toString() == QLatin1String("yt-dlp") && map.value("installed").toBool()) {
            ytdlpPath = map.value("path").toString();
            break;
        }
    }
    if (ytdlpPath.isEmpty()) {
        if (!m_installedYtDlpVersion.isEmpty())
            updateYtDlpVersionInfo({}, m_latestYtDlpVersion);
        return;
    }

    auto *process = new QProcess(this);
    m_ytdlpVersionProcess = process;
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process](int exitCode, QProcess::ExitStatus exitStatus) {
                if (m_ytdlpVersionProcess == process)
                    m_ytdlpVersionProcess = nullptr;
                const QString ver = (exitStatus == QProcess::NormalExit && exitCode == 0)
                                        ? QString::fromUtf8(process->readAllStandardOutput()).trimmed()
                                        : QString();
                process->deleteLater();
                updateYtDlpVersionInfo(ver, m_latestYtDlpVersion);

                if (ver.isEmpty() || !m_online)
                    return;

                if (!m_network) {
                    m_network = new QNetworkAccessManager(this);
                    applyNetworkProxy();
                }
                QNetworkRequest req(QUrl(QStringLiteral("https://github.com/yt-dlp/yt-dlp/releases/latest")));
                req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
                req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("simple-download-manager"));
                req.setTransferTimeout(5000);
                QNetworkReply *reply = m_network->head(req);
                connect(reply, &QNetworkReply::finished, this, [this, reply, ver]() {
                    const QUrl location = reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
                    reply->deleteLater();
                    const QString locStr = location.toString();
                    const int tagIdx = locStr.lastIndexOf(QStringLiteral("/tag/"));
                    if (tagIdx >= 0) {
                        QString latest = locStr.mid(tagIdx + 5).trimmed();
                        if (latest.startsWith('v'))
                            latest.remove(0, 1);
                        if (!latest.isEmpty())
                            updateYtDlpVersionInfo(ver, latest);
                    }
                });
            });
    process->start(ytdlpPath, QStringList{"--version"});
}

QString Backend::dependencyInstallCommand() const {
#ifdef Q_OS_WIN
    return QStringLiteral("simple-download-manager deps install");
#else
    const QString program = scriptPath();
    if (program.isEmpty())
        return QStringLiteral("simple-download-manager deps install");
    return QStringLiteral("bash \"%1\" --install-deps").arg(program);
#endif
}

QJsonObject Backend::dependencyReport() const {
    QJsonArray array;
    for (const QVariant &item : m_dependencies)
        array.append(QJsonObject::fromVariantMap(item.toMap()));
    QJsonObject dataObj;
    dataObj.insert("ready", m_missingRequiredCount == 0);
    dataObj.insert("missingRequired", m_missingRequiredCount);
    dataObj.insert("missingOptional", m_missingOptionalCount);
    dataObj.insert("outdatedCount", m_outdatedCount);
    dataObj.insert("installCommand", dependencyInstallCommand());
    dataObj.insert("dependencies", array);
    return QJsonObject{{"ok", true}, {"data", dataObj}};
}

void Backend::verifyDependencies() {
    scanDependencies();
    if (qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
        checkDependencyVersions();
    if (m_missingRequiredCount == 0 && m_missingOptionalCount == 0 && m_outdatedCount == 0) {
        setStatus(tr("All dependencies are installed"));
    } else if (m_missingRequiredCount == 0 && m_outdatedCount > 0) {
        setStatus(tr("%n dependency out of date", "", m_outdatedCount));
    } else if (m_missingRequiredCount == 0) {
        setStatus(tr("Required dependencies OK (%1 optional missing)").arg(m_missingOptionalCount));
    } else {
        setStatus(tr("%n required dependency missing", "", m_missingRequiredCount));
    }
}

void Backend::runPrivilegedScript(const QStringList &scriptArgs, const QString &runningMessage,
                                  const QString &successMessage, const QString &failureMessage) {
    if (m_depsInstallProcess)
        return;

    const QString program = scriptPath();
    if (program.isEmpty()) {
        setStatus(tr("The downloader script is not installed"));
        return;
    }

    const QString pkexec = QStandardPaths::findExecutable("pkexec");
    if (pkexec.isEmpty()) {
        setStatus(tr("Run in terminal: %1").arg(dependencyInstallCommand()));
        return;
    }

    auto *process = new QProcess(this);
    m_depsInstallProcess = process;
    setInstallingDependencies(true);
    setStatus(runningMessage);

    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, successMessage, failureMessage](int exitCode, QProcess::ExitStatus exitStatus) {
                if (m_depsInstallProcess == process)
                    m_depsInstallProcess = nullptr;
                const QString standardError = QString::fromUtf8(process->readAllStandardError()).trimmed();
                process->deleteLater();
                setInstallingDependencies(false);
                scanDependencies();

                if (exitStatus == QProcess::NormalExit && exitCode == 0) {
                    setStatus(successMessage.isEmpty()
                                  ? (m_missingRequiredCount == 0
                                         ? tr("All required dependencies installed")
                                         : tr("Dependencies updated"))
                                  : successMessage);
                    if (qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
                        checkDependencyVersions();
                    refresh();
                } else if (exitCode == 126 || exitCode == 127) {
                    setStatus(tr("Operation canceled"));
                } else {
                    const QString lastLine = standardError.section('\n', -1).trimmed();
                    setStatus(lastLine.isEmpty() ? failureMessage : lastLine);
                }
            });

    process->start(pkexec, QStringList{"bash", program} + scriptArgs);
    if (!process->waitForStarted(3000)) {
        m_depsInstallProcess = nullptr;
        process->deleteLater();
        setInstallingDependencies(false);
        setStatus(tr("Could not start privileged helper"));
    }
}

void Backend::runWindowsDepsInstaller(bool ytdlpOnly, const QString &runningMessage,
                                     const QString &successMessage, const QString &failureMessage) {
    if (m_depsInstallProcess)
        return;

    scanDependencies();
    bool needAria2 = false;
    bool needYtdlp = ytdlpOnly;
    bool needFfmpeg = false;
    if (!ytdlpOnly) {
        for (const QVariant &item : m_dependencies) {
            const QVariantMap m = item.toMap();
            const QString id = m.value(QStringLiteral("id")).toString();
            const bool installed = m.value(QStringLiteral("installed")).toBool();
            const bool outdated = m.value(QStringLiteral("outdated")).toBool();
            if (id == QLatin1String("aria2c") && !installed) needAria2 = true;
            if (id == QLatin1String("yt-dlp") && (!installed || outdated)) needYtdlp = true;
            if (id == QLatin1String("ffmpeg") && !installed) needFfmpeg = true;
        }
    }
    if (!needAria2 && !needYtdlp && !needFfmpeg) {
        setStatus(tr("All dependencies are installed"));
        return;
    }

    auto *process = new QProcess(this);
    m_depsInstallProcess = process;
    process->setProcessChannelMode(QProcess::MergedChannels);
    setInstallingDependencies(true);
    setStatus(runningMessage);

    connect(process, &QProcess::readyReadStandardOutput, this, [this, process]() {
        const QString chunk = QString::fromUtf8(process->peek(process->bytesAvailable()));
        for (const QString &line : chunk.split(QLatin1Char('\n'), Qt::SkipEmptyParts))
            logMessage(QStringLiteral("Deps: ") + line.trimmed());
    });
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, successMessage, failureMessage](int exitCode, QProcess::ExitStatus exitStatus) {
                if (m_depsInstallProcess == process)
                    m_depsInstallProcess = nullptr;
                const QString out = QString::fromUtf8(process->readAllStandardOutput()).trimmed();
                process->deleteLater();
                setInstallingDependencies(false);
                scanDependencies();

                if (exitStatus == QProcess::NormalExit && exitCode == 0) {
                    setStatus(successMessage.isEmpty()
                                  ? (m_missingRequiredCount == 0
                                         ? tr("All required dependencies installed")
                                         : tr("Dependencies updated"))
                                  : successMessage);
                    if (qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
                        checkDependencyVersions();
                    refresh();
                } else {
                    const QString lastLine = out.section(QLatin1Char('\n'), -1).trimmed();
                    setStatus(lastLine.isEmpty() ? failureMessage : lastLine);
                }
            });

    const QString psScript = windowsDepsInstallerScript(managedBinDir(), needAria2, needYtdlp, needFfmpeg);
    process->start(QStringLiteral("powershell.exe"),
                   {QStringLiteral("-NoProfile"), QStringLiteral("-NonInteractive"),
                    QStringLiteral("-ExecutionPolicy"), QStringLiteral("Bypass"),
                    QStringLiteral("-Command"), psScript});
    if (!process->waitForStarted(3000)) {
        m_depsInstallProcess = nullptr;
        process->deleteLater();
        setInstallingDependencies(false);
        setStatus(tr("Could not start PowerShell installer"));
    }
}

void Backend::installMissingDependencies() {
#ifdef Q_OS_WIN
    runWindowsDepsInstaller(false,
                              tr("Downloading dependencies to %1…").arg(managedBinDir()),
                              {},
                              tr("Dependency installation failed"));
#else
    runPrivilegedScript({"--install-deps", "--yes"},
                        tr("Installing missing dependencies…"),
                        {},
                        tr("Dependency installation failed"));
#endif
}

void Backend::updateYtDlp() {
#ifdef Q_OS_WIN
    runWindowsDepsInstaller(true,
                              tr("Updating yt-dlp from GitHub…"),
                              tr("yt-dlp updated to latest release"),
                              tr("yt-dlp update failed"));
#else
    runPrivilegedScript({"--update-ytdlp"},
                        tr("Updating yt-dlp from GitHub…"),
                        tr("yt-dlp updated to latest release"),
                        tr("yt-dlp update failed"));
#endif
}
