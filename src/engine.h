#pragma once

#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QJsonValue>
#include <QObject>
#include <QProcessEnvironment>
#include <QVariantList>
#include <functional>

class QNetworkAccessManager;
class QProcess;

// Native C++/Qt downloader engine replacing integrated-downloader.sh for
// Windows and native-engine builds: drives aria2c via JSON-RPC and yt-dlp via
// QProcess without bash, jq, or curl.
class DownloaderEngine : public QObject {
    Q_OBJECT
public:
    explicit DownloaderEngine(QObject *parent = nullptr);
    ~DownloaderEngine() override;

    void setEnvironment(const QProcessEnvironment &env);
    void syncRuntimeOptions();

    // Executes a `--json <subcommand> ...` command natively and returns the
    // JSON payload (matching integrated-downloader.sh's schema).
    QJsonValue execute(const QStringList &args, QString *errorOut = nullptr);

    // Asynchronous yt-dlp format discovery for the Media dialog.
    void fetchFormats(const QString &url, bool playlist,
                      const std::function<void(const QVariantList &)> &onReady,
                      const std::function<void(const QString &)> &onFailed);

    // Exposed for unit testing.
    static QVariantList parseFormatsJson(const QByteArray &rawJson);
    static bool parseYtDlpProgressLine(const QString &line, double *progressOut,
                                       qint64 *speedKbOut, qint64 *etaSecOut,
                                       qint64 *totalBytesOut, QString *destOut);
    static QString uniqueDestinationPath(const QString &dirPath, const QString &fileName);

signals:
    void jobFinished();

private:
    struct YtJob {
        QString id;        // e.g. "ytdlp-job_abc123"
        QString jobDir;    // <yt-dlp>/job_abc123
        QString url;
        QString name;
        QString destPath;
        QString state = QStringLiteral("active"); // "active" or "paused"
        QString info = QStringLiteral("Starting…");
        QByteArray stdoutBuf;
        double progress = 0.0;
        qint64 speedKb = 0;
        qint64 etaSec = 0;
        qint64 totalBytes = 0;
        QProcess *process = nullptr;
    };

    QString dataDir() const;
    QString tempDir() const;
    QString ytTmpBase() const;
    QString downloadDir() const;
    QString sessionFile() const;
    QString historyFile() const;
    QString canceledFile() const;
    QString completedFile() const;
    QString completedPathsFile() const;
    QString speedLimitFile() const;
    QString rpcSecret() const;
    int rpcPort() const;
    int maxConcurrent() const;
    QString cookiesBrowser() const;
    QString proxyUrl() const;
    QString ytDlpProgram() const;
    QString aria2Program() const;

    void ensureDirectories() const;
    QString readSpeedLimit() const;
    bool writeSpeedLimit(const QString &limit, QString *errorOut);

    // aria2c JSON-RPC helpers
    bool isAria2Running();
    bool ensureAria2Running(QString *errorOut);
    QJsonValue aria2Rpc(const QString &method, const QJsonArray &params = {},
                        QString *errorOut = nullptr, int timeoutMs = 2000);

    // Snapshot builders & completion harvesting
    void harvestCompletedAria2(bool aria2Up);
    QJsonObject buildSnapshot();
    QJsonArray buildActive(bool aria2Up);
    QJsonArray buildQueue(bool aria2Up);
    QJsonArray buildLines(const QString &filePath) const;
    QJsonArray buildCompleted() const;

    // Actions
    bool addDownload(const QString &rawInput, QString *errorOut);
    bool addMedia(const QString &url, QString *errorOut);
    bool addMediaOptions(const QString &url, bool playlist, const QString &video,
                         const QString &audio, bool subtitles, bool chapters,
                         bool description, const QString &directory, QString *errorOut);
    bool launchYtJob(const QString &jobDir, const QString &url, const QStringList &extraArgs,
                     QString *errorOut);
    bool controlTask(const QString &action, const QString &id, QString *errorOut);
    bool retryItem(const QString &kind, const QString &value, QString *errorOut);
    bool clearItem(const QString &kind, const QString &value, QString *errorOut);

    // File log helpers
    static void appendLine(const QString &filePath, const QString &line);
    static void removeExactLine(const QString &filePath, const QString &line);
    static void removeCompletedPath(const QString &filePath, const QString &key);
    static QString timestamp();
    static QString shortLabel(const QString &urlOrPath);

    QProcessEnvironment m_env;
    QNetworkAccessManager *m_nam = nullptr;
    QProcess *m_formatsProcess = nullptr;
    QHash<QString, YtJob> m_ytJobs;
};
