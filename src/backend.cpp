#include "backend.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QTimer>

Backend::Backend(QObject *parent) : QObject(parent) {
    scanDependencies();
    // Headless CLI commands construct a QCoreApplication and never run an
    // event loop, so there is no point starting a background snapshot there.
    if (qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
        refresh();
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

QJsonObject Backend::command(const QStringList &args, QString *error, int timeoutMs) {
    const QString program = scriptPath();
    if (program.isEmpty()) {
        if (error)
            *error = tr("The downloader script is not installed");
        return {};
    }

    QProcess process;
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
        if (error)
            *error = standardError.isEmpty() ? tr("The downloader script failed") : standardError;
        return {};
    }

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
    const QString program = override.isEmpty() ? QStringLiteral("xdg-open") : override;
    if (!QProcess::startDetached(program, {target}))
        setStatus(tr("Could not open %1").arg(target));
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
        {"jq", "jq", QT_TR_NOOP("JSON processor for downloader script"), true, {"jq", nullptr, nullptr}},
        {"curl", "curl", QT_TR_NOOP("HTTP client for aria2 RPC"), true, {"curl", nullptr, nullptr}},
        {"fzf", "fzf", QT_TR_NOOP("Interactive TUI menus"), false, {"fzf", nullptr, nullptr}},
        {"notify-send", "notify-send", QT_TR_NOOP("Desktop notifications"), false, {"notify-send", nullptr, nullptr}},
        {"js-runtime", "Node.js / Deno", QT_TR_NOOP("JavaScript runtime for yt-dlp"), false, {"node", "nodejs", "deno"}},
    };

    QVariantList nextList;
    int missingRequired = 0;
    int missingOptional = 0;

    for (const auto &spec : specs) {
        QString resolvedPath;
        QString resolvedCommand = QString::fromLatin1(spec.candidates[0]);
        for (const char *candidate : spec.candidates) {
            if (!candidate)
                break;
            const QString found = QStandardPaths::findExecutable(QString::fromLatin1(candidate));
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
        nextList.append(entry);
    }

    const bool changed = (nextList != m_dependencies) ||
                         (missingRequired != m_missingRequiredCount) ||
                         (missingOptional != m_missingOptionalCount);
    m_dependencies = nextList;
    m_missingRequiredCount = missingRequired;
    m_missingOptionalCount = missingOptional;
    if (changed)
        emit dependenciesChanged();
}

QString Backend::dependencyInstallCommand() const {
    const QString program = scriptPath();
    if (program.isEmpty())
        return QStringLiteral("simple-download-manager deps install");
    return QStringLiteral("bash \"%1\" --install-deps").arg(program);
}

QJsonObject Backend::dependencyReport() const {
    QJsonArray array;
    for (const QVariant &item : m_dependencies)
        array.append(QJsonObject::fromVariantMap(item.toMap()));
    QJsonObject dataObj;
    dataObj.insert("ready", m_missingRequiredCount == 0);
    dataObj.insert("missingRequired", m_missingRequiredCount);
    dataObj.insert("missingOptional", m_missingOptionalCount);
    dataObj.insert("installCommand", dependencyInstallCommand());
    dataObj.insert("dependencies", array);
    return QJsonObject{{"ok", true}, {"data", dataObj}};
}

void Backend::verifyDependencies() {
    scanDependencies();
    if (m_missingRequiredCount == 0 && m_missingOptionalCount == 0) {
        setStatus(tr("All dependencies are installed"));
    } else if (m_missingRequiredCount == 0) {
        setStatus(tr("Required dependencies OK (%1 optional missing)").arg(m_missingOptionalCount));
    } else {
        setStatus(tr("%n required dependency missing", "", m_missingRequiredCount));
    }
}

void Backend::installMissingDependencies() {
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
    setStatus(tr("Installing missing dependencies…"));

    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process](int exitCode, QProcess::ExitStatus exitStatus) {
                if (m_depsInstallProcess == process)
                    m_depsInstallProcess = nullptr;
                const QString standardError = QString::fromUtf8(process->readAllStandardError()).trimmed();
                process->deleteLater();
                setInstallingDependencies(false);
                scanDependencies();

                if (exitStatus == QProcess::NormalExit && exitCode == 0) {
                    setStatus(m_missingRequiredCount == 0
                                  ? tr("All required dependencies installed")
                                  : tr("Dependencies updated"));
                    refresh();
                } else if (exitCode == 126 || exitCode == 127) {
                    setStatus(tr("Dependency installation canceled"));
                } else {
                    const QString lastLine = standardError.section('\n', -1).trimmed();
                    setStatus(lastLine.isEmpty() ? tr("Dependency installation failed") : lastLine);
                }
            });

    process->start(pkexec, QStringList{"bash", program, "--install-deps", "--yes"});
    if (!process->waitForStarted(3000)) {
        m_depsInstallProcess = nullptr;
        process->deleteLater();
        setInstallingDependencies(false);
        setStatus(tr("Could not start dependency installer"));
    }
}
