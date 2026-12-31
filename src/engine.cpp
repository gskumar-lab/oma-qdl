#include "engine.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>
#include <QUrl>
#include <QUuid>
#include <QtMath>

#ifdef Q_OS_WIN
#include <QLibrary>
#include <windows.h>
#else
#include <signal.h>
#endif

namespace {

QString envOrDefault(const QProcessEnvironment &env, const QString &key, const QString &fallback) {
    const QString v = env.value(key).trimmed();
    return v.isEmpty() ? fallback : v;
}

double unitMultiplier(const QString &unit) {
    const QString u = unit.trimmed().toLower();
    if (u == "k" || u == "kb" || u == "kib") return 1024.0;
    if (u == "m" || u == "mb" || u == "mib") return 1024.0 * 1024.0;
    if (u == "g" || u == "gb" || u == "gib") return 1024.0 * 1024.0 * 1024.0;
    return 1.0;
}

bool suspendOrResumeProcess(qint64 pid, bool suspend) {
    if (pid <= 0)
        return false;
#ifdef Q_OS_WIN
    using NtProcFn = LONG(NTAPI *)(HANDLE);
    static auto suspendFn = reinterpret_cast<NtProcFn>(
        QLibrary::resolve(QStringLiteral("ntdll"), "NtSuspendProcess"));
    static auto resumeFn = reinterpret_cast<NtProcFn>(
        QLibrary::resolve(QStringLiteral("ntdll"), "NtResumeProcess"));
    NtProcFn fn = suspend ? suspendFn : resumeFn;
    if (!fn)
        return false;
    HANDLE handle = OpenProcess(PROCESS_SUSPEND_RESUME, FALSE, static_cast<DWORD>(pid));
    if (!handle)
        return false;
    const LONG status = fn(handle);
    CloseHandle(handle);
    return status == 0;
#else
    return ::kill(static_cast<pid_t>(pid), suspend ? SIGSTOP : SIGCONT) == 0;
#endif
}

QString formatBytesLabel(double bytes) {
    if (bytes <= 0)
        return {};
    const double mib = bytes / (1024.0 * 1024.0);
    if (mib >= 1024.0)
        return QString::number(mib / 1024.0, 'f', 2) + QStringLiteral(" GiB");
    if (mib >= 1.0)
        return QString::number(mib, 'f', 1) + QStringLiteral(" MiB");
    return QString::number(qRound(bytes / 1024.0)) + QStringLiteral(" KiB");
}

bool moveFileOrDir(const QString &src, const QString &dst) {
    if (QFileInfo(src).isFile()) {
        if (QFile::rename(src, dst))
            return true;
        if (QFile::copy(src, dst)) {
            QFile::remove(src);
            return true;
        }
        return false;
    }
    if (QFileInfo(src).isDir())
        return QDir().rename(src, dst);
    return false;
}

} // namespace

DownloaderEngine::DownloaderEngine(QObject *parent)
    : QObject(parent),
      m_env(QProcessEnvironment::systemEnvironment()),
      m_nam(new QNetworkAccessManager(this)) {
}

DownloaderEngine::~DownloaderEngine() {
    for (auto &job : m_ytJobs) {
        if (job.process && job.process->state() != QProcess::NotRunning) {
            job.process->kill();
            job.process->waitForFinished(1000);
        }
    }
    if (m_formatsProcess && m_formatsProcess->state() != QProcess::NotRunning) {
        m_formatsProcess->kill();
        m_formatsProcess->waitForFinished(1000);
    }
}

void DownloaderEngine::setEnvironment(const QProcessEnvironment &env) {
    m_env = env;
}

void DownloaderEngine::syncRuntimeOptions() {
    if (!isAria2Running())
        return;
    QJsonObject opts;
    opts.insert(QStringLiteral("max-concurrent-downloads"), QString::number(maxConcurrent()));
    opts.insert(QStringLiteral("max-overall-download-limit"), readSpeedLimit());
    opts.insert(QStringLiteral("all-proxy"), proxyUrl());
    aria2Rpc(QStringLiteral("aria2.changeGlobalOption"), {opts});
}

QString DownloaderEngine::dataDir() const {
    const QString overrideDir = m_env.value(QStringLiteral("QDL_DIR")).trimmed();
    if (!overrideDir.isEmpty())
        return overrideDir;
#ifdef Q_OS_WIN
    const QString base = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    return QDir(base).filePath(QStringLiteral("qdl"));
#else
    const QString xdg = m_env.value(QStringLiteral("XDG_DATA_HOME")).trimmed();
    const QString base = xdg.isEmpty() ? QDir::homePath() + QStringLiteral("/.local/share") : xdg;
    return QDir(base).filePath(QStringLiteral("qdl"));
#endif
}

QString DownloaderEngine::tempDir() const { return QDir(dataDir()).filePath(QStringLiteral("temp")); }
QString DownloaderEngine::ytTmpBase() const { return QDir(dataDir()).filePath(QStringLiteral("yt-dlp")); }

QString DownloaderEngine::downloadDir() const {
    QString dl = m_env.value(QStringLiteral("QDL_DOWNLOAD_DIR")).trimmed();
    if (dl.isEmpty())
        dl = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    if (dl.isEmpty())
        dl = QDir::homePath() + QStringLiteral("/Downloads");
    if (dl.startsWith(QStringLiteral("~/")))
        dl = QDir::homePath() + dl.mid(1);
    return dl;
}

QString DownloaderEngine::sessionFile() const { return QDir(dataDir()).filePath(QStringLiteral("session.txt")); }
QString DownloaderEngine::historyFile() const { return QDir(dataDir()).filePath(QStringLiteral("history.log")); }
QString DownloaderEngine::canceledFile() const { return QDir(dataDir()).filePath(QStringLiteral("canceled.txt")); }
QString DownloaderEngine::completedFile() const { return QDir(dataDir()).filePath(QStringLiteral("completed.log")); }
QString DownloaderEngine::completedPathsFile() const { return QDir(dataDir()).filePath(QStringLiteral("completed_paths.log")); }
QString DownloaderEngine::speedLimitFile() const { return QDir(dataDir()).filePath(QStringLiteral("speed_limit")); }
QString DownloaderEngine::rpcSecret() const { return envOrDefault(m_env, QStringLiteral("QDL_RPC_SECRET"), QStringLiteral("qdl-secret-123")); }

int DownloaderEngine::rpcPort() const {
    bool ok = false;
    const int port = m_env.value(QStringLiteral("QDL_RPC_PORT")).toInt(&ok);
    return (ok && port > 0 && port <= 65535) ? port : 6800;
}

int DownloaderEngine::maxConcurrent() const {
    bool ok = false;
    const int val = m_env.value(QStringLiteral("QDL_MAX_CONCURRENT")).toInt(&ok);
    return ok ? qBound(1, val, 10) : 3;
}

QString DownloaderEngine::cookiesBrowser() const {
    const QString b = m_env.value(QStringLiteral("QDL_COOKIES_BROWSER")).trimmed();
    return b == QStringLiteral("none") ? QString() : b;
}

QString DownloaderEngine::proxyUrl() const { return m_env.value(QStringLiteral("QDL_PROXY_URL")).trimmed(); }

static QString resolveExecutable(const QString &baseName) {
#ifdef Q_OS_WIN
    const QString exeName = baseName + QStringLiteral(".exe");
    const QStringList searchDirs = {
        QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/bin"),
        QCoreApplication::applicationDirPath(),
        QCoreApplication::applicationDirPath() + QStringLiteral("/bin"),
    };
    const QString local = QStandardPaths::findExecutable(exeName, searchDirs);
    if (!local.isEmpty())
        return local;
#endif
    const QString found = QStandardPaths::findExecutable(baseName);
    return found.isEmpty() ? baseName : found;
}

QString DownloaderEngine::ytDlpProgram() const {
    return resolveExecutable(QStringLiteral("yt-dlp"));
}

QString DownloaderEngine::aria2Program() const {
    return resolveExecutable(QStringLiteral("aria2c"));
}

void DownloaderEngine::ensureDirectories() const {
    QDir().mkpath(dataDir());
    QDir().mkpath(tempDir());
    QDir().mkpath(ytTmpBase());
    QDir().mkpath(downloadDir());
    const QStringList files = {sessionFile(), historyFile(), canceledFile(), completedFile(), completedPathsFile()};
    for (const QString &path : files) {
        if (!QFileInfo::exists(path)) {
            QFile f(path);
            if (f.open(QIODevice::WriteOnly | QIODevice::Append))
                f.close();
        }
    }
}

QString DownloaderEngine::readSpeedLimit() const {
    QFile f(speedLimitFile());
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return QStringLiteral("0");
    const QString val = QString::fromUtf8(f.readAll()).trimmed();
    return val.isEmpty() ? QStringLiteral("0") : val;
}

bool DownloaderEngine::writeSpeedLimit(const QString &limit, QString *errorOut) {
    const QString trimmed = limit.trimmed();
    static const QRegularExpression re(QStringLiteral("^(0|[1-9][0-9]*[KkMmGg]?)$"));
    if (!re.match(trimmed).hasMatch()) {
        if (errorOut) *errorOut = tr("Invalid speed limit");
        return false;
    }
    ensureDirectories();
    QFile f(speedLimitFile());
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        if (errorOut) *errorOut = tr("Cannot write speed limit");
        return false;
    }
    f.write(trimmed.toUtf8());
    f.close();

    if (isAria2Running()) {
        QJsonObject opts;
        opts.insert(QStringLiteral("max-overall-download-limit"), trimmed);
        aria2Rpc(QStringLiteral("aria2.changeGlobalOption"), {opts});
    }
    return true;
}

QJsonValue DownloaderEngine::aria2Rpc(const QString &method, const QJsonArray &params,
                                      QString *errorOut, int timeoutMs) {
    QJsonArray fullParams;
    fullParams.append(QStringLiteral("token:") + rpcSecret());
    for (const QJsonValue &p : params)
        fullParams.append(p);

    QJsonObject body;
    body.insert(QStringLiteral("jsonrpc"), QStringLiteral("2.0"));
    body.insert(QStringLiteral("id"), QStringLiteral("qdl"));
    body.insert(QStringLiteral("method"), method);
    body.insert(QStringLiteral("params"), fullParams);

    QNetworkRequest req(QUrl(QStringLiteral("http://127.0.0.1:%1/jsonrpc").arg(rpcPort())));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));

    QNetworkReply *reply = m_nam->post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    QEventLoop loop;
    QTimer timer;
    timer.setSingleShot(true);
    connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    connect(&timer, &QTimer::timeout, &loop, &QEventLoop::quit);
    timer.start(timeoutMs);
    loop.exec();

    if (!reply->isFinished()) {
        reply->abort();
        reply->deleteLater();
        if (errorOut) *errorOut = tr("aria2 RPC timed out");
        return QJsonValue();
    }

    const QByteArray payload = reply->readAll();
    const QNetworkReply::NetworkError netErr = reply->error();
    const QString netErrStr = reply->errorString();
    reply->deleteLater();

    if (netErr != QNetworkReply::NoError && payload.isEmpty()) {
        if (errorOut) *errorOut = netErrStr;
        return QJsonValue();
    }

    const QJsonDocument doc = QJsonDocument::fromJson(payload);
    if (!doc.isObject()) {
        if (errorOut) *errorOut = tr("Invalid aria2 RPC response");
        return QJsonValue();
    }
    const QJsonObject obj = doc.object();
    if (obj.contains(QStringLiteral("error"))) {
        if (errorOut) *errorOut = obj.value(QStringLiteral("error")).toObject().value(QStringLiteral("message")).toString();
        return QJsonValue();
    }
    return obj.value(QStringLiteral("result"));
}

bool DownloaderEngine::isAria2Running() {
    QString err;
    const QJsonValue res = aria2Rpc(QStringLiteral("aria2.getVersion"), {}, &err, 500);
    return res.isObject();
}

bool DownloaderEngine::ensureAria2Running(QString *errorOut) {
    ensureDirectories();
    if (isAria2Running())
        return true;

    QStringList args = {
        QStringLiteral("--enable-rpc=true"),
        QStringLiteral("--rpc-listen-port=%1").arg(rpcPort()),
        QStringLiteral("--rpc-secret=%1").arg(rpcSecret()),
        QStringLiteral("--dir=%1").arg(downloadDir()),
        QStringLiteral("--max-concurrent-downloads=%1").arg(maxConcurrent()),
        QStringLiteral("--max-overall-download-limit=%1").arg(readSpeedLimit()),
        QStringLiteral("--split=8"),
        QStringLiteral("--max-connection-per-server=8"),
        QStringLiteral("--min-split-size=1M"),
        QStringLiteral("--connect-timeout=15"),
        QStringLiteral("--timeout=30"),
        QStringLiteral("--max-tries=5"),
        QStringLiteral("--retry-wait=3"),
        QStringLiteral("--save-session=%1").arg(sessionFile()),
        QStringLiteral("--save-session-interval=10"),
        QStringLiteral("--continue=true"),
        QStringLiteral("--allow-overwrite=false"),
        QStringLiteral("--auto-file-renaming=true"),
        QStringLiteral("--bt-save-metadata=true"),
        QStringLiteral("--follow-torrent=true"),
        QStringLiteral("--enable-dht=true"),
        QStringLiteral("--bt-enable-lpd=true"),
        QStringLiteral("--seed-time=0"),
        QStringLiteral("--quiet=true"),
    };
    if (QFileInfo::exists(sessionFile()) && QFileInfo(sessionFile()).size() > 0)
        args.append(QStringLiteral("--input-file=%1").arg(sessionFile()));
    if (!proxyUrl().isEmpty())
        args.append(QStringLiteral("--all-proxy=%1").arg(proxyUrl()));

    if (!QProcess::startDetached(aria2Program(), args)) {
        if (errorOut) *errorOut = tr("Failed to start aria2c");
        return false;
    }

    for (int i = 0; i < 15; ++i) {
        QEventLoop waitLoop;
        QTimer::singleShot(100, &waitLoop, &QEventLoop::quit);
        waitLoop.exec();
        if (isAria2Running())
            return true;
    }
    if (errorOut) *errorOut = tr("aria2c RPC did not respond in time");
    return false;
}

QJsonValue DownloaderEngine::execute(const QStringList &args, QString *errorOut) {
    ensureDirectories();
    int idx = 0;
    if (idx < args.size() && args.at(idx) == QStringLiteral("--json"))
        ++idx;
    if (idx >= args.size()) {
        if (errorOut) *errorOut = tr("Missing command");
        return QJsonValue();
    }

    const QString sub = args.at(idx);
    const QString arg1 = (idx + 1 < args.size()) ? args.at(idx + 1) : QString();
    const QString arg2 = (idx + 2 < args.size()) ? args.at(idx + 2) : QString();

    if (sub == QStringLiteral("snapshot"))
        return buildSnapshot();
    if (sub == QStringLiteral("active"))
        return buildActive(isAria2Running());
    if (sub == QStringLiteral("queue") || sub == QStringLiteral("incomplete"))
        return buildQueue(isAria2Running());
    if (sub == QStringLiteral("limit"))
        return QJsonObject{{QStringLiteral("limit"), readSpeedLimit()}};
    if (sub == QStringLiteral("history"))
        return buildLines(historyFile());
    if (sub == QStringLiteral("completed"))
        return buildCompleted();

    if (sub == QStringLiteral("history_clear")) {
        removeExactLine(historyFile(), arg1);
        return QJsonObject{{QStringLiteral("ok"), true}};
    }
    if (sub == QStringLiteral("completed_clear")) {
        removeExactLine(completedFile(), arg1);
        removeCompletedPath(completedPathsFile(), arg1);
        return QJsonObject{{QStringLiteral("ok"), true}};
    }
    if (sub == QStringLiteral("add")) {
        if (!addDownload(arg1, errorOut)) return QJsonValue();
        return QJsonObject{{QStringLiteral("ok"), true}};
    }
    if (sub == QStringLiteral("media")) {
        if (!addMedia(arg1, errorOut)) return QJsonValue();
        return QJsonObject{{QStringLiteral("ok"), true}};
    }
    if (sub == QStringLiteral("media_options")) {
        const bool playlist = (arg2 == QStringLiteral("true") || arg2 == QStringLiteral("1"));
        const QString video = (idx + 3 < args.size()) ? args.at(idx + 3) : QString();
        const QString audio = (idx + 4 < args.size()) ? args.at(idx + 4) : QString();
        const bool subs = (idx + 5 < args.size()) && (args.at(idx + 5) == QStringLiteral("true"));
        const bool chaps = (idx + 6 < args.size()) && (args.at(idx + 6) == QStringLiteral("true"));
        const bool desc = (idx + 7 < args.size()) && (args.at(idx + 7) == QStringLiteral("true"));
        const QString dir = (idx + 8 < args.size()) ? args.at(idx + 8) : QString();
        if (!addMediaOptions(arg1, playlist, video, audio, subs, chaps, desc, dir, errorOut))
            return QJsonValue();
        return QJsonObject{{QStringLiteral("ok"), true}};
    }
    if (sub == QStringLiteral("pause") || sub == QStringLiteral("resume") || sub == QStringLiteral("cancel")) {
        if (!controlTask(sub, arg1, errorOut)) return QJsonValue();
        return QJsonObject{{QStringLiteral("ok"), true}};
    }
    if (sub == QStringLiteral("retry")) {
        if (!retryItem(arg1, arg2, errorOut)) return QJsonValue();
        return QJsonObject{{QStringLiteral("ok"), true}};
    }
    if (sub == QStringLiteral("clear")) {
        if (!clearItem(arg1, arg2, errorOut)) return QJsonValue();
        return QJsonObject{{QStringLiteral("ok"), true}};
    }
    if (sub == QStringLiteral("setlimit")) {
        if (!writeSpeedLimit(arg1, errorOut)) return QJsonValue();
        return QJsonObject{{QStringLiteral("ok"), true}};
    }

    if (errorOut) *errorOut = tr("Unknown command: %1").arg(sub);
    return QJsonValue();
}

void DownloaderEngine::harvestCompletedAria2(bool aria2Up) {
    if (!aria2Up)
        return;
    const QJsonArray stopped = aria2Rpc(QStringLiteral("aria2.tellStopped"), {0, 1000}).toArray();
    for (const QJsonValue &v : stopped) {
        const QJsonObject item = v.toObject();
        if (item.value(QStringLiteral("status")).toString() != QStringLiteral("complete"))
            continue;
        if (item.value(QStringLiteral("errorCode")).toString().toInt() != 0)
            continue;

        const QString gid = item.value(QStringLiteral("gid")).toString();
        const QString dir = item.value(QStringLiteral("dir")).toString();
        const QJsonArray files = item.value(QStringLiteral("files")).toArray();
        QString destPath;
        QString displayName;

        const QString tempRoot = QDir::cleanPath(tempDir());
        const QString cleanDir = QDir::cleanPath(dir);
        if (!dir.isEmpty() && cleanDir.startsWith(tempRoot + QLatin1Char('/'))) {
            if (files.size() == 1) {
                const QString srcFile = files.first().toObject().value(QStringLiteral("path")).toString();
                if (!srcFile.isEmpty() && QFileInfo::exists(srcFile)) {
                    const QString target = uniqueDestinationPath(downloadDir(), QFileInfo(srcFile).fileName());
                    if (moveFileOrDir(srcFile, target)) {
                        destPath = target;
                        displayName = QFileInfo(target).fileName();
                    }
                }
            } else if (files.size() > 1) {
                QString btName = item.value(QStringLiteral("bittorrent")).toObject()
                                     .value(QStringLiteral("info")).toObject()
                                     .value(QStringLiteral("name")).toString();
                if (btName.isEmpty())
                    btName = QFileInfo(files.first().toObject().value(QStringLiteral("path")).toString()).fileName();
                if (!btName.isEmpty()) {
                    const QString targetFolder = uniqueDestinationPath(downloadDir(), btName);
                    if (moveFileOrDir(cleanDir, targetFolder)) {
                        destPath = targetFolder;
                        displayName = QFileInfo(targetFolder).fileName()
                                      + QStringLiteral(" (+ %1 more)").arg(files.size() - 1);
                    }
                }
            }
            if (QFileInfo::exists(cleanDir))
                QDir(cleanDir).removeRecursively();
        } else if (!files.isEmpty()) {
            destPath = files.first().toObject().value(QStringLiteral("path")).toString();
            displayName = QFileInfo(destPath).fileName();
        }

        if (displayName.isEmpty())
            displayName = gid;
        const QString entry = timestamp() + QStringLiteral(" | ") + displayName;
        appendLine(completedFile(), entry);
        if (!destPath.isEmpty())
            appendLine(completedPathsFile(), entry + QLatin1Char('\t') + destPath);
        if (!gid.isEmpty())
            aria2Rpc(QStringLiteral("aria2.removeDownloadResult"), {gid});
    }
}

QJsonObject DownloaderEngine::buildSnapshot() {
    const bool aria2Up = isAria2Running();
    harvestCompletedAria2(aria2Up);
    QJsonObject obj;
    obj.insert(QStringLiteral("active"), buildActive(aria2Up));
    obj.insert(QStringLiteral("queue"), buildQueue(aria2Up));
    obj.insert(QStringLiteral("limit"), readSpeedLimit());
    obj.insert(QStringLiteral("history"), buildLines(historyFile()));
    obj.insert(QStringLiteral("completed"), buildCompleted());
    return obj;
}

QJsonArray DownloaderEngine::buildActive(bool aria2Up) {
    QJsonArray out;
    if (aria2Up) {
        const QJsonArray items = aria2Rpc(QStringLiteral("aria2.tellActive")).toArray();
        for (const QJsonValue &v : items) {
            const QJsonObject item = v.toObject();
            const QString state = item.value(QStringLiteral("status")).toString(QStringLiteral("active"));
            if (state == QStringLiteral("complete") || state == QStringLiteral("error")
                || state == QStringLiteral("removed"))
                continue;
            const qint64 total = item.value(QStringLiteral("totalLength")).toString().toLongLong();
            const qint64 completed = item.value(QStringLiteral("completedLength")).toString().toLongLong();
            const qint64 speedBytes = item.value(QStringLiteral("downloadSpeed")).toString().toLongLong();
            const double progress = total > 0 ? (double(completed) / double(total) * 100.0) : 0.0;
            const qint64 eta = speedBytes > 0 ? ((total - completed) / speedBytes) : 0;

            const QJsonArray files = item.value(QStringLiteral("files")).toArray();
            const QJsonObject firstFile = files.isEmpty() ? QJsonObject() : files.first().toObject();
            const QString filePath = firstFile.value(QStringLiteral("path")).toString();
            const QString btName = item.value(QStringLiteral("bittorrent")).toObject()
                                       .value(QStringLiteral("info")).toObject()
                                       .value(QStringLiteral("name")).toString();
            const QJsonArray uris = firstFile.value(QStringLiteral("uris")).toArray();
            const QString firstUri = uris.isEmpty() ? QString() : uris.first().toObject().value(QStringLiteral("uri")).toString();

            QString name = QStringLiteral("Waiting for metadata…");
            if (!filePath.isEmpty())
                name = QFileInfo(filePath).fileName();
            else if (!btName.isEmpty())
                name = btName;
            else if (!firstUri.isEmpty())
                name = shortLabel(firstUri);

            const bool hasMeta = !filePath.isEmpty() || !btName.isEmpty() || !firstUri.isEmpty();
            QJsonObject row;
            row.insert(QStringLiteral("id"), item.value(QStringLiteral("gid")).toString());
            row.insert(QStringLiteral("kind"), QStringLiteral("aria2"));
            row.insert(QStringLiteral("name"), name);
            row.insert(QStringLiteral("progress"), progress);
            row.insert(QStringLiteral("speed"), speedBytes / 1024);
            row.insert(QStringLiteral("eta"), eta);
            row.insert(QStringLiteral("state"), state);
            row.insert(QStringLiteral("info"), hasMeta ? QStringLiteral("Downloading") : QStringLiteral("Waiting for metadata…"));
            row.insert(QStringLiteral("error"), item.value(QStringLiteral("errorMessage")).toString());
            row.insert(QStringLiteral("total"), total);
            row.insert(QStringLiteral("completed"), completed);
            out.append(row);
        }
    }

    for (const YtJob &job : m_ytJobs) {
        QJsonObject row;
        row.insert(QStringLiteral("id"), job.id);
        row.insert(QStringLiteral("kind"), QStringLiteral("ytdlp"));
        row.insert(QStringLiteral("name"), job.name.isEmpty() ? shortLabel(job.url) : job.name);
        row.insert(QStringLiteral("progress"), job.progress);
        row.insert(QStringLiteral("speed"), job.speedKb);
        row.insert(QStringLiteral("eta"), job.etaSec);
        row.insert(QStringLiteral("state"), job.state);
        row.insert(QStringLiteral("info"), job.info);
        row.insert(QStringLiteral("error"), QString());
        row.insert(QStringLiteral("total"), job.totalBytes);
        row.insert(QStringLiteral("completed"), qint64(job.totalBytes * job.progress / 100.0));
        out.append(row);
    }
    return out;
}

QJsonArray DownloaderEngine::buildQueue(bool aria2Up) {
    QJsonArray out;
    // Failed yt-dlp job dirs left on disk
    QDir ytDir(ytTmpBase());
    const QFileInfoList jobDirs = ytDir.entryInfoList(QStringList{QStringLiteral("job_*")}, QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QFileInfo &fi : jobDirs) {
        const QString jobId = QStringLiteral("ytdlp-") + fi.fileName();
        if (m_ytJobs.contains(jobId))
            continue;
        QFile urlFile(QDir(fi.absoluteFilePath()).filePath(QStringLiteral("url.txt")));
        QString url;
        if (urlFile.open(QIODevice::ReadOnly | QIODevice::Text))
            url = QString::fromUtf8(urlFile.readAll()).trimmed();
        QJsonObject row;
        row.insert(QStringLiteral("id"), QStringLiteral("ytjob"));
        row.insert(QStringLiteral("kind"), QStringLiteral("ytjob"));
        row.insert(QStringLiteral("label"), url.isEmpty() ? fi.fileName() : shortLabel(url));
        row.insert(QStringLiteral("detail"), url);
        row.insert(QStringLiteral("job"), fi.absoluteFilePath());
        out.append(row);
    }

    if (aria2Up) {
        const QJsonArray waiting = aria2Rpc(QStringLiteral("aria2.tellWaiting"), {0, 1000}).toArray();
        for (const QJsonValue &v : waiting) {
            const QJsonObject item = v.toObject();
            if (item.value(QStringLiteral("status")).toString() != QStringLiteral("paused"))
                continue;
            const QJsonArray files = item.value(QStringLiteral("files")).toArray();
            const QJsonObject firstFile = files.isEmpty() ? QJsonObject() : files.first().toObject();
            const QString path = firstFile.value(QStringLiteral("path")).toString();
            const QJsonArray uris = firstFile.value(QStringLiteral("uris")).toArray();
            const QString uri = uris.isEmpty() ? QString() : uris.first().toObject().value(QStringLiteral("uri")).toString();
            const QString label = !path.isEmpty() ? QFileInfo(path).fileName() : (!uri.isEmpty() ? shortLabel(uri) : QStringLiteral("Unknown"));
            const QString gid = item.value(QStringLiteral("gid")).toString();
            out.append(QJsonObject{
                {QStringLiteral("id"), gid},
                {QStringLiteral("kind"), QStringLiteral("aria2")},
                {QStringLiteral("label"), label},
                {QStringLiteral("detail"), gid},
            });
        }

        const QJsonArray stopped = aria2Rpc(QStringLiteral("aria2.tellStopped"), {0, 1000}).toArray();
        for (const QJsonValue &v : stopped) {
            const QJsonObject item = v.toObject();
            if (item.value(QStringLiteral("errorCode")).toString().toInt() == 0)
                continue;
            const QJsonArray files = item.value(QStringLiteral("files")).toArray();
            const QJsonObject firstFile = files.isEmpty() ? QJsonObject() : files.first().toObject();
            const QString path = firstFile.value(QStringLiteral("path")).toString();
            const QJsonArray uris = firstFile.value(QStringLiteral("uris")).toArray();
            const QString uri = uris.isEmpty() ? QString() : uris.first().toObject().value(QStringLiteral("uri")).toString();
            const QString label = !path.isEmpty() ? QFileInfo(path).fileName() : (!uri.isEmpty() ? shortLabel(uri) : QStringLiteral("Unknown"));
            const QString gid = item.value(QStringLiteral("gid")).toString();
            out.append(QJsonObject{
                {QStringLiteral("id"), gid},
                {QStringLiteral("kind"), QStringLiteral("error")},
                {QStringLiteral("label"), label},
                {QStringLiteral("detail"), gid},
            });
        }
    }

    QFile canceled(canceledFile());
    if (canceled.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!canceled.atEnd()) {
            const QString line = QString::fromUtf8(canceled.readLine()).trimmed();
            if (line.isEmpty())
                continue;
            out.append(QJsonObject{
                {QStringLiteral("id"), QStringLiteral("canceled")},
                {QStringLiteral("kind"), QStringLiteral("canceled")},
                {QStringLiteral("label"), shortLabel(line)},
                {QStringLiteral("detail"), line},
            });
        }
    }
    return out;
}

QJsonArray DownloaderEngine::buildLines(const QString &filePath) const {
    QJsonArray out;
    QFile f(filePath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return out;
    while (!f.atEnd()) {
        const QString line = QString::fromUtf8(f.readLine()).trimmed();
        if (!line.isEmpty())
            out.append(QJsonObject{{QStringLiteral("text"), line}});
    }
    return out;
}

QJsonArray DownloaderEngine::buildCompleted() const {
    QHash<QString, QString> pathMap;
    QFile pf(completedPathsFile());
    if (pf.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!pf.atEnd()) {
            const QString line = QString::fromUtf8(pf.readLine()).trimmed();
            const int tab = line.indexOf(QLatin1Char('\t'));
            if (tab > 0)
                pathMap.insert(line.left(tab), line.mid(tab + 1));
        }
    }
    QJsonArray out;
    QFile cf(completedFile());
    if (!cf.open(QIODevice::ReadOnly | QIODevice::Text))
        return out;
    while (!cf.atEnd()) {
        const QString line = QString::fromUtf8(cf.readLine()).trimmed();
        if (line.isEmpty())
            continue;
        out.append(QJsonObject{
            {QStringLiteral("text"), line},
            {QStringLiteral("path"), pathMap.value(line)},
        });
    }
    return out;
}

bool DownloaderEngine::addDownload(const QString &rawInput, QString *errorOut) {
    static const QRegularExpression urlRe(QStringLiteral("^(https?|ftp|magnet):"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression lineSplitRe(QStringLiteral("[\r\n]+"));

    QStringList validInputs;
    QStringList isTorrentFlags;
    const QStringList lines = rawInput.split(lineSplitRe, Qt::SkipEmptyParts);
    for (QString input : lines) {
        input = input.trimmed();
        if ((input.startsWith(QLatin1Char('\'')) && input.endsWith(QLatin1Char('\'')))
            || (input.startsWith(QLatin1Char('"')) && input.endsWith(QLatin1Char('"')))) {
            input = input.mid(1, input.size() - 2).trimmed();
        }
        if (input.startsWith(QStringLiteral("file://"), Qt::CaseInsensitive))
            input = QUrl(input).toLocalFile();
        const bool isLocalTorrent = QFileInfo::exists(input) && input.endsWith(QStringLiteral(".torrent"), Qt::CaseInsensitive);
        if (urlRe.match(input).hasMatch() || isLocalTorrent) {
            validInputs.append(input);
            isTorrentFlags.append(isLocalTorrent ? QStringLiteral("1") : QStringLiteral("0"));
        }
    }

    if (validInputs.isEmpty()) {
        if (errorOut) *errorOut = tr("No valid URLs or .torrent files found");
        return false;
    }
    if (!ensureAria2Running(errorOut))
        return false;

    for (int i = 0; i < validInputs.size(); ++i) {
        const QString &input = validInputs.at(i);
        const bool isLocalTorrent = (isTorrentFlags.at(i) == QLatin1String("1"));
        const QString targetDir = QDir(tempDir()).filePath(QUuid::createUuid().toString(QUuid::WithoutBraces).left(8));
        QDir().mkpath(targetDir);
        QJsonObject opts;
        opts.insert(QStringLiteral("dir"), targetDir);

        QString rpcErr;
        if (isLocalTorrent) {
            QFile tf(input);
            if (!tf.open(QIODevice::ReadOnly)) {
                if (errorOut) *errorOut = tr("Cannot read torrent file");
                return false;
            }
            const QString b64 = QString::fromLatin1(tf.readAll().toBase64());
            aria2Rpc(QStringLiteral("aria2.addTorrent"), {b64, QJsonArray{}, opts}, &rpcErr);
        } else {
            aria2Rpc(QStringLiteral("aria2.addUri"), {QJsonArray{input}, opts}, &rpcErr);
        }
        if (!rpcErr.isEmpty()) {
            if (errorOut) *errorOut = rpcErr;
            return false;
        }
        removeExactLine(canceledFile(), input);
        appendLine(historyFile(), timestamp() + QStringLiteral(" | ") + input);
    }
    return true;
}

bool DownloaderEngine::addMedia(const QString &url, QString *errorOut) {
    return addMediaOptions(url, false, {}, {}, false, false, false, {}, errorOut);
}

bool DownloaderEngine::addMediaOptions(const QString &url, bool playlist, const QString &video,
                                       const QString &audio, bool subtitles, bool chapters,
                                       bool description, const QString &directory, QString *errorOut) {
    const QString trimmed = url.trimmed();
    if (trimmed.isEmpty()) {
        if (errorOut) *errorOut = tr("Enter a URL first");
        return false;
    }
    ensureDirectories();

    const QString jobName = QStringLiteral("job_") + QUuid::createUuid().toString(QUuid::WithoutBraces).left(8);
    const QString jobDir = QDir(ytTmpBase()).filePath(jobName);
    QDir().mkpath(jobDir);

    QStringList args = {QStringLiteral("--newline"), QStringLiteral("--progress"),
                        QStringLiteral("--socket-timeout"), QStringLiteral("20"),
                        QStringLiteral("--retries"), QStringLiteral("5"),
                        QStringLiteral("--fragment-retries"), QStringLiteral("5")};
    args.append(playlist ? QStringLiteral("--yes-playlist") : QStringLiteral("--no-playlist"));
    if (!cookiesBrowser().isEmpty())
        args << QStringLiteral("--cookies-from-browser") << cookiesBrowser();
    if (!proxyUrl().isEmpty())
        args << QStringLiteral("--proxy") << proxyUrl();

    if (!video.isEmpty() && !audio.isEmpty())
        args << QStringLiteral("-f") << (video + QStringLiteral("+") + audio);
    else if (!video.isEmpty())
        args << QStringLiteral("-f") << video;
    else if (!audio.isEmpty())
        args << QStringLiteral("-f") << audio;

    if (subtitles)
        args << QStringLiteral("--write-subs") << QStringLiteral("--embed-subs");
    if (chapters)
        args << QStringLiteral("--embed-chapters");
    if (description)
        args << QStringLiteral("--write-description");

    const QString outDir = directory.isEmpty() ? downloadDir() : directory;
    QDir().mkpath(outDir);
    args << QStringLiteral("-P") << outDir
         << QStringLiteral("-o") << QStringLiteral("%(title)s.%(ext)s")
         << trimmed;

    return launchYtJob(jobDir, trimmed, args, errorOut);
}

bool DownloaderEngine::launchYtJob(const QString &jobDir, const QString &url,
                                   const QStringList &extraArgs, QString *errorOut) {
    QFile urlFile(QDir(jobDir).filePath(QStringLiteral("url.txt")));
    if (urlFile.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text))
        urlFile.write(url.toUtf8());

    QFile argsFile(QDir(jobDir).filePath(QStringLiteral("args.json")));
    if (argsFile.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text))
        argsFile.write(QJsonDocument(QJsonArray::fromStringList(extraArgs)).toJson(QJsonDocument::Compact));

    const QString jobId = QStringLiteral("ytdlp-") + QFileInfo(jobDir).fileName();
    YtJob job;
    job.id = jobId;
    job.jobDir = jobDir;
    job.url = url;
    job.name = shortLabel(url);
    job.process = new QProcess(this);
    job.process->setProcessEnvironment(m_env);
    job.process->setProcessChannelMode(QProcess::MergedChannels);

    connect(job.process, &QProcess::readyReadStandardOutput, this, [this, jobId]() {
        auto it = m_ytJobs.find(jobId);
        if (it == m_ytJobs.end() || !it->process)
            return;
        it->stdoutBuf.append(it->process->readAllStandardOutput());
        int pos = 0;
        for (int i = 0; i < it->stdoutBuf.size(); ++i) {
            const char ch = it->stdoutBuf.at(i);
            if (ch != '\n' && ch != '\r')
                continue;
            const QString line = QString::fromUtf8(it->stdoutBuf.mid(pos, i - pos)).trimmed();
            pos = i + 1;
            if (line.isEmpty())
                continue;
            if (line.startsWith(QStringLiteral("ERROR:"))) {
                QFile ef(QDir(it->jobDir).filePath(QStringLiteral("error.txt")));
                if (ef.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text))
                    ef.write(line.toUtf8());
                continue;
            }
            double prog = it->progress;
            qint64 spd = it->speedKb;
            qint64 eta = it->etaSec;
            qint64 tot = it->totalBytes;
            QString dest;
            if (parseYtDlpProgressLine(line, &prog, &spd, &eta, &tot, &dest)) {
                it->progress = prog;
                it->speedKb = spd;
                it->etaSec = eta;
                it->totalBytes = tot;
                it->info = QStringLiteral("Downloading");
                if (!dest.isEmpty()) {
                    it->destPath = dest;
                    it->name = QFileInfo(dest).fileName();
                }
            }
        }
        if (pos > 0)
            it->stdoutBuf.remove(0, pos);
    });

    connect(job.process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this, jobId](int exitCode, QProcess::ExitStatus status) {
                const auto it = m_ytJobs.find(jobId);
                if (it == m_ytJobs.end())
                    return;
                const YtJob finished = it.value();
                if (finished.process)
                    finished.process->deleteLater();
                m_ytJobs.erase(it);

                if (status == QProcess::NormalExit && exitCode == 0) {
                    const QString entry = timestamp() + QStringLiteral(" | ") + finished.name;
                    appendLine(completedFile(), entry);
                    if (!finished.destPath.isEmpty())
                        appendLine(completedPathsFile(), entry + QLatin1Char('\t') + finished.destPath);
                    QDir(finished.jobDir).removeRecursively();
                }
                emit jobFinished();
            });

    m_ytJobs.insert(jobId, job);
    appendLine(historyFile(), timestamp() + QStringLiteral(" | ") + url);
    job.process->start(ytDlpProgram(), extraArgs);
    if (!job.process->waitForStarted(2000)) {
        m_ytJobs.remove(jobId);
        job.process->deleteLater();
        if (errorOut) *errorOut = tr("Failed to start yt-dlp");
        return false;
    }
    return true;
}

bool DownloaderEngine::controlTask(const QString &action, const QString &id, QString *errorOut) {
    if (id.startsWith(QStringLiteral("ytdlp-"))) {
        auto it = m_ytJobs.find(id);
        if (it == m_ytJobs.end() || !it->process) {
            if (errorOut) *errorOut = tr("Media task not running");
            return false;
        }
        const qint64 pid = it->process->processId();
        if (action == QStringLiteral("pause")) {
            if (!suspendOrResumeProcess(pid, true)) {
                if (errorOut) *errorOut = tr("Cannot pause process");
                return false;
            }
            it->state = QStringLiteral("paused");
            it->info = QStringLiteral("Paused");
            return true;
        }
        if (action == QStringLiteral("resume")) {
            if (!suspendOrResumeProcess(pid, false)) {
                if (errorOut) *errorOut = tr("Cannot resume process");
                return false;
            }
            it->state = QStringLiteral("active");
            it->info = QStringLiteral("Downloading");
            return true;
        }
        if (action == QStringLiteral("cancel")) {
            suspendOrResumeProcess(pid, false);
            const QString url = it->url;
            const QString jobDir = it->jobDir;
            it->process->kill();
            it->process->waitForFinished(1000);
            it->process->deleteLater();
            m_ytJobs.erase(it);
            QDir(jobDir).removeRecursively();
            if (!url.isEmpty()) {
                removeExactLine(canceledFile(), url);
                appendLine(canceledFile(), url);
            }
            return true;
        }
    }

    if (!ensureAria2Running(errorOut))
        return false;

    if (action == QStringLiteral("cancel")) {
        const QJsonObject st = aria2Rpc(QStringLiteral("aria2.tellStatus"), {id}).toObject();
        const QJsonArray files = st.value(QStringLiteral("files")).toArray();
        if (!files.isEmpty()) {
            const QJsonArray uris = files.first().toObject().value(QStringLiteral("uris")).toArray();
            if (!uris.isEmpty()) {
                const QString uri = uris.first().toObject().value(QStringLiteral("uri")).toString();
                if (!uri.isEmpty()) {
                    removeExactLine(canceledFile(), uri);
                    appendLine(canceledFile(), uri);
                }
            }
        }
        aria2Rpc(QStringLiteral("aria2.forceRemove"), {id}, errorOut);
        return !errorOut || errorOut->isEmpty();
    }

    const QString method = (action == QStringLiteral("pause"))
                               ? QStringLiteral("aria2.forcePause")
                               : QStringLiteral("aria2.unpause");
    aria2Rpc(method, {id}, errorOut);
    return !errorOut || errorOut->isEmpty();
}

bool DownloaderEngine::retryItem(const QString &kind, const QString &value, QString *errorOut) {
    if (kind == QStringLiteral("aria2") || kind == QStringLiteral("error")) {
        if (!ensureAria2Running(errorOut))
            return false;
        aria2Rpc(QStringLiteral("aria2.unpause"), {value}, errorOut);
        return !errorOut || errorOut->isEmpty();
    }
    if (kind == QStringLiteral("canceled"))
        return addDownload(value, errorOut);
    if (kind == QStringLiteral("ytjob")) {
        QFile uf(QDir(value).filePath(QStringLiteral("url.txt")));
        QString url;
        if (uf.open(QIODevice::ReadOnly | QIODevice::Text))
            url = QString::fromUtf8(uf.readAll()).trimmed();

        QStringList savedArgs;
        QFile af(QDir(value).filePath(QStringLiteral("args.json")));
        if (af.open(QIODevice::ReadOnly | QIODevice::Text)) {
            const QJsonDocument doc = QJsonDocument::fromJson(af.readAll());
            if (doc.isArray()) {
                for (const QJsonValue &av : doc.array())
                    savedArgs.append(av.toString());
            }
        }
        if (!savedArgs.isEmpty() && !url.isEmpty())
            return launchYtJob(value, url, savedArgs, errorOut);

        QDir(value).removeRecursively();
        return url.isEmpty() ? false : addMedia(url, errorOut);
    }
    if (errorOut) *errorOut = tr("Unknown queue item kind");
    return false;
}

bool DownloaderEngine::clearItem(const QString &kind, const QString &value, QString *errorOut) {
    if (kind == QStringLiteral("aria2") || kind == QStringLiteral("error")) {
        if (!ensureAria2Running(errorOut))
            return false;
        aria2Rpc(QStringLiteral("aria2.removeDownloadResult"), {value}, errorOut);
        return !errorOut || errorOut->isEmpty();
    }
    if (kind == QStringLiteral("canceled")) {
        removeExactLine(canceledFile(), value);
        return true;
    }
    if (kind == QStringLiteral("ytjob")) {
        return QDir(value).removeRecursively();
    }
    if (errorOut) *errorOut = tr("Unknown queue item kind");
    return false;
}

void DownloaderEngine::fetchFormats(const QString &url, bool playlist,
                                    const std::function<void(const QVariantList &)> &onReady,
                                    const std::function<void(const QString &)> &onFailed) {
    if (m_formatsProcess) {
        m_formatsProcess->kill();
        m_formatsProcess->deleteLater();
        m_formatsProcess = nullptr;
    }

    auto *process = new QProcess(this);
    m_formatsProcess = process;
    process->setProcessEnvironment(m_env);

    auto *timeout = new QTimer(process);
    timeout->setSingleShot(true);
    timeout->setInterval(30000);
    connect(timeout, &QTimer::timeout, process, [this, process, onFailed]() {
        if (m_formatsProcess == process)
            m_formatsProcess = nullptr;
        process->kill();
        process->deleteLater();
        onFailed(tr("Timed out waiting for media info — check your connection or proxy"));
    });

    QStringList args = {QStringLiteral("-4"), QStringLiteral("-J"),
                        QStringLiteral("--socket-timeout"), QStringLiteral("20"),
                        QStringLiteral("--retries"), QStringLiteral("3")};
    if (!cookiesBrowser().isEmpty())
        args << QStringLiteral("--cookies-from-browser") << cookiesBrowser();
    if (!proxyUrl().isEmpty())
        args << QStringLiteral("--proxy") << proxyUrl();
    if (playlist)
        args << QStringLiteral("--yes-playlist") << QStringLiteral("--playlist-items") << QStringLiteral("1");
    else
        args << QStringLiteral("--no-playlist");
    args << url.trimmed();

    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this, process, timeout, onReady, onFailed](int code, QProcess::ExitStatus status) {
                timeout->stop();
                if (m_formatsProcess != process) {
                    process->deleteLater();
                    return;
                }
                m_formatsProcess = nullptr;
                const QByteArray stdoutData = process->readAllStandardOutput();
                process->deleteLater();
                if (status != QProcess::NormalExit || code != 0 || stdoutData.trimmed().isEmpty()) {
                    onFailed(tr("Could not fetch formats for this URL"));
                    return;
                }
                const QVariantList formats = parseFormatsJson(stdoutData);
                if (formats.isEmpty()) {
                    onFailed(tr("No formats found for this URL"));
                    return;
                }
                onReady(formats);
            });

    process->start(ytDlpProgram(), args);
    timeout->start();
}

QVariantList DownloaderEngine::parseFormatsJson(const QByteArray &rawJson) {
    const QJsonDocument doc = QJsonDocument::fromJson(rawJson);
    if (!doc.isObject())
        return {};
    QJsonObject root = doc.object();
    if (root.value(QStringLiteral("_type")).toString() == QStringLiteral("playlist")) {
        const QJsonArray entries = root.value(QStringLiteral("entries")).toArray();
        root = entries.isEmpty() ? QJsonObject() : entries.first().toObject();
    }

    const QString selected = root.value(QStringLiteral("format_id")).toVariant().toString();
    QSet<QString> requestedIds;
    for (const QJsonValue &rv : root.value(QStringLiteral("requested_formats")).toArray())
        requestedIds.insert(rv.toObject().value(QStringLiteral("format_id")).toVariant().toString());

    QVariantList out;
    for (const QJsonValue &fv : root.value(QStringLiteral("formats")).toArray()) {
        const QJsonObject f = fv.toObject();
        const QString id = f.value(QStringLiteral("format_id")).toVariant().toString();
        if (id.isEmpty())
            continue;
        const QString note = f.value(QStringLiteral("format_note")).toString();
        if (note.contains(QStringLiteral("storyboard"), Qt::CaseInsensitive))
            continue;

        const QString vcodec = f.value(QStringLiteral("vcodec")).toString(QStringLiteral("none"));
        const QString acodec = f.value(QStringLiteral("acodec")).toString(QStringLiteral("none"));
        const QString kind = (vcodec == QStringLiteral("none") && acodec != QStringLiteral("none"))
                                 ? QStringLiteral("audio")
                                 : QStringLiteral("video");

        const double fps = f.value(QStringLiteral("fps")).toDouble();
        const double size = f.value(QStringLiteral("filesize")).toDouble(
            f.value(QStringLiteral("filesize_approx")).toDouble());
        const double abr = f.value(QStringLiteral("abr")).toDouble();
        const double tbr = f.value(QStringLiteral("tbr")).toDouble();
        const double asr = f.value(QStringLiteral("asr")).toDouble();
        const int width = f.value(QStringLiteral("width")).toInt();
        const int height = f.value(QStringLiteral("height")).toInt();
        const QString ext = f.value(QStringLiteral("ext")).toString();
        const QString lang = f.value(QStringLiteral("language")).toString();

        QStringList labelParts;
        if (!note.isEmpty()) labelParts << note;
        if (width > 0 && height > 0) labelParts << QStringLiteral("%1x%2").arg(width).arg(height);
        if (fps > 0) labelParts << QStringLiteral("%1 fps").arg(qFloor(fps));
        if (!ext.isEmpty()) labelParts << ext;
        if (size > 0) labelParts << formatBytesLabel(size);

        QVariantMap row;
        row.insert(QStringLiteral("id"), id);
        row.insert(QStringLiteral("ext"), ext);
        row.insert(QStringLiteral("kind"), kind);
        row.insert(QStringLiteral("fps"), fps);
        row.insert(QStringLiteral("size"), size);
        row.insert(QStringLiteral("channels"), f.value(QStringLiteral("audio_channels")).toInt());
        row.insert(QStringLiteral("language"), lang);
        row.insert(QStringLiteral("abr"), abr);
        row.insert(QStringLiteral("tbr"), tbr);
        row.insert(QStringLiteral("asr"), asr);
        row.insert(QStringLiteral("is_default"), id == selected || requestedIds.contains(id));
        row.insert(QStringLiteral("label"), labelParts.join(QStringLiteral(" · ")));
        out.append(row);
    }
    return out;
}

QString DownloaderEngine::uniqueDestinationPath(const QString &dirPath, const QString &fileName) {
    QDir dir(dirPath);
    QString cleanName = QFileInfo(fileName).fileName();
    if (cleanName.isEmpty())
        cleanName = QStringLiteral("download");
#ifdef Q_OS_WIN
    static const QRegularExpression winInvalid(QStringLiteral("[<>:\"/\\\\|?*]"));
    cleanName.replace(winInvalid, QStringLiteral("_"));
#endif
    const QString candidate = dir.filePath(cleanName);
    if (!QFileInfo::exists(candidate))
        return candidate;

    QString base = cleanName;
    QString ext;
    const QString lower = cleanName.toLower();
    if (lower.endsWith(QStringLiteral(".tar.gz")) || lower.endsWith(QStringLiteral(".tar.xz"))
        || lower.endsWith(QStringLiteral(".tar.bz2")) || lower.endsWith(QStringLiteral(".tar.zst"))) {
        const int tarIdx = cleanName.lastIndexOf(QStringLiteral(".tar."), Qt::CaseInsensitive);
        base = cleanName.left(tarIdx);
        ext = cleanName.mid(tarIdx);
    } else {
        const int dot = cleanName.lastIndexOf(QLatin1Char('.'));
        if (dot > 0) {
            base = cleanName.left(dot);
            ext = cleanName.mid(dot);
        }
    }

    for (int n = 1; n < 10000; ++n) {
        const QString next = dir.filePath(QStringLiteral("%1 (%2)%3").arg(base).arg(n).arg(ext));
        if (!QFileInfo::exists(next))
            return next;
    }
    return dir.filePath(base + QStringLiteral("_") + QUuid::createUuid().toString(QUuid::WithoutBraces).left(6) + ext);
}

bool DownloaderEngine::parseYtDlpProgressLine(const QString &line, double *progressOut,
                                              qint64 *speedKbOut, qint64 *etaSecOut,
                                              qint64 *totalBytesOut, QString *destOut) {
    static const QRegularExpression alreadyRe(QStringLiteral("^\\[download\\]\\s+(.+)\\s+has already been downloaded$"));
    const QRegularExpressionMatch am = alreadyRe.match(line);
    if (am.hasMatch()) {
        if (destOut) *destOut = am.captured(1).trimmed();
        if (progressOut) *progressOut = 100.0;
        return true;
    }

    static const QRegularExpression destRe(QStringLiteral("(?:Destination:|Merging formats into)\\s+\"?([^\"]+)\"?$"));
    const QRegularExpressionMatch dm = destRe.match(line);
    if (dm.hasMatch()) {
        if (destOut) *destOut = dm.captured(1).trimmed();
        return true;
    }

    static const QRegularExpression progRe(
        QStringLiteral("\\[download\\]\\s+([0-9]+(?:\\.[0-9]+)?)%\\s+of\\s+~?\\s*([0-9]+(?:\\.[0-9]+)?)([KMG]?i?B)(?:\\s+in\\s+\\S+)?(?:\\s+at\\s+([0-9]+(?:\\.[0-9]+)?)([KMG]?i?B)/s)?(?:\\s+ETA\\s+(?:(\\d+):)?(\\d+):(\\d+))?"));
    const QRegularExpressionMatch pm = progRe.match(line);
    if (!pm.hasMatch())
        return false;

    if (progressOut) *progressOut = pm.captured(1).toDouble();
    if (totalBytesOut) *totalBytesOut = qRound64(pm.captured(2).toDouble() * unitMultiplier(pm.captured(3)));
    if (speedKbOut && !pm.captured(4).isEmpty())
        *speedKbOut = qRound64(pm.captured(4).toDouble() * unitMultiplier(pm.captured(5)) / 1024.0);
    if (etaSecOut && !pm.captured(7).isEmpty()) {
        const qint64 h = pm.captured(6).isEmpty() ? 0 : pm.captured(6).toLongLong();
        const qint64 m = pm.captured(7).toLongLong();
        const qint64 s = pm.captured(8).toLongLong();
        *etaSecOut = h * 3600 + m * 60 + s;
    }
    return true;
}

void DownloaderEngine::appendLine(const QString &filePath, const QString &line) {
    QFile f(filePath);
    if (f.open(QIODevice::WriteOnly | QIODevice::Append | QIODevice::Text)) {
        QTextStream ts(&f);
        ts << line << '\n';
    }
}

void DownloaderEngine::removeExactLine(const QString &filePath, const QString &line) {
    QFile f(filePath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return;
    QStringList kept;
    while (!f.atEnd()) {
        const QString cur = QString::fromUtf8(f.readLine()).trimmed();
        if (!cur.isEmpty() && cur != line)
            kept.append(cur);
    }
    f.close();
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        QTextStream ts(&f);
        for (const QString &k : kept)
            ts << k << '\n';
    }
}

void DownloaderEngine::removeCompletedPath(const QString &filePath, const QString &key) {
    QFile f(filePath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return;
    QStringList kept;
    while (!f.atEnd()) {
        const QString cur = QString::fromUtf8(f.readLine()).trimmed();
        if (!cur.isEmpty() && !cur.startsWith(key + QLatin1Char('\t')))
            kept.append(cur);
    }
    f.close();
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        QTextStream ts(&f);
        for (const QString &k : kept)
            ts << k << '\n';
    }
}

QString DownloaderEngine::timestamp() {
    return QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm"));
}

QString DownloaderEngine::shortLabel(const QString &urlOrPath) {
    const int q = urlOrPath.indexOf(QLatin1Char('?'));
    const QString base = (q >= 0 ? urlOrPath.left(q) : urlOrPath);
    QString name = QFileInfo(base).fileName();
    if (name.isEmpty())
        name = urlOrPath;
    if (name.size() > 60)
        name = name.left(57) + QStringLiteral("…");
    return name;
}
