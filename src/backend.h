#pragma once

#include <QJsonObject>
#include <QJsonValue>
#include <QObject>
#include <QProcessEnvironment>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>

class DownloaderEngine;
class PortalPicker;
class QNetworkAccessManager;
class QNetworkReply;
class QProcess;
class QTcpServer;
class QTimer;

// Owns all state and work. The shell script does the actual downloading;
// this class only drives its headless JSON API and exposes the results to QML.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList active READ active NOTIFY activeChanged)
    Q_PROPERTY(QVariantList queue READ queue NOTIFY queueChanged)
    Q_PROPERTY(QVariantList history READ history NOTIFY historyChanged)
    Q_PROPERTY(QVariantList completed READ completed NOTIFY completedChanged)
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    Q_PROPERTY(QString speedLimit READ speedLimit NOTIFY speedLimitChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool online READ online NOTIFY onlineChanged)
    Q_PROPERTY(QString scriptPath READ scriptPath CONSTANT)
    Q_PROPERTY(QVariantList dependencies READ dependencies NOTIFY dependenciesChanged)
    Q_PROPERTY(int missingRequiredCount READ missingRequiredCount NOTIFY dependenciesChanged)
    Q_PROPERTY(int missingOptionalCount READ missingOptionalCount NOTIFY dependenciesChanged)
    Q_PROPERTY(int outdatedCount READ outdatedCount NOTIFY dependenciesChanged)
    Q_PROPERTY(bool dependenciesReady READ dependenciesReady NOTIFY dependenciesChanged)
    Q_PROPERTY(bool installingDependencies READ installingDependencies NOTIFY installingDependenciesChanged)
    Q_PROPERTY(QString dependencyInstallCommand READ dependencyInstallCommand CONSTANT)
    Q_PROPERTY(QString defaultDownloadDir READ defaultDownloadDir WRITE setDefaultDownloadDir NOTIFY settingsChanged)
    Q_PROPERTY(int maxConcurrentDownloads READ maxConcurrentDownloads WRITE setMaxConcurrentDownloads NOTIFY settingsChanged)
    Q_PROPERTY(QString cookiesBrowser READ cookiesBrowser WRITE setCookiesBrowser NOTIFY settingsChanged)
    Q_PROPERTY(QString proxyUrl READ proxyUrl WRITE setProxyUrl NOTIFY settingsChanged)
    Q_PROPERTY(bool finishInBackground READ finishInBackground WRITE setFinishInBackground NOTIFY finishInBackgroundChanged)
    Q_PROPERTY(QString appVersion READ appVersion CONSTANT)
    Q_PROPERTY(QString latestVersion READ latestVersion NOTIFY updateStateChanged)
    Q_PROPERTY(bool updateAvailable READ updateAvailable NOTIFY updateStateChanged)
    Q_PROPERTY(bool checkingUpdate READ checkingUpdate NOTIFY updateStateChanged)
    Q_PROPERTY(bool updatingApp READ updatingApp NOTIFY updateStateChanged)
    Q_PROPERTY(bool updateInstalled READ updateInstalled NOTIFY updateStateChanged)
    Q_PROPERTY(QString updateStatus READ updateStatus NOTIFY updateStateChanged)
    Q_PROPERTY(QString extensionFolderPath READ extensionFolderPath CONSTANT)
    Q_PROPERTY(QString troubleshootingLog READ troubleshootingLog NOTIFY troubleshootingLogChanged)
    Q_PROPERTY(QString logFilePath READ logFilePath CONSTANT)

public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;

    QVariantList active() const { return m_active; }
    QVariantList queue() const { return m_queue; }
    QVariantList history() const { return m_history; }
    QVariantList completed() const { return m_completed; }
    QString status() const { return m_status; }
    QString speedLimit() const { return m_speedLimit; }
    bool busy() const { return m_busy; }
    bool online() const { return m_online; }
    Q_INVOKABLE static bool isValidProxyUrl(const QString &url);
    QString scriptPath() const;
    QVariantList dependencies() const { return m_dependencies; }
    int missingRequiredCount() const { return m_missingRequiredCount; }
    int missingOptionalCount() const { return m_missingOptionalCount; }
    int outdatedCount() const { return m_outdatedCount; }
    bool dependenciesReady() const { return m_missingRequiredCount == 0; }
    bool installingDependencies() const { return m_installingDependencies; }
    QString dependencyInstallCommand() const;
    QJsonObject dependencyReport() const;
    QString defaultDownloadDir() const { return m_defaultDownloadDir; }
    void setDefaultDownloadDir(const QString &dir);
    int maxConcurrentDownloads() const { return m_maxConcurrentDownloads; }
    void setMaxConcurrentDownloads(int count);
    QString cookiesBrowser() const { return m_cookiesBrowser; }
    void setCookiesBrowser(const QString &browser);
    QString proxyUrl() const { return m_proxyUrl; }
    void setProxyUrl(const QString &url);
    bool finishInBackground() const { return m_finishInBackground; }
    void setFinishInBackground(bool enabled);
    QString appVersion() const;
    QString latestVersion() const { return m_latestVersion; }
    bool updateAvailable() const { return m_updateAvailable; }
    bool checkingUpdate() const { return m_checkingUpdate; }
    bool updatingApp() const { return m_updatingApp; }
    bool updateInstalled() const { return m_updateInstalled; }
    QString updateStatus() const { return m_updateStatus; }

    static QString managedBinDir();
    static QString singleInstanceServerName();
    static void registerWindowsUriScheme(const QString &exePath);
    static QString windowsDepsInstallerScript(const QString &binDir, bool installAria2,
                                              bool installYtdlp, bool installFfmpeg);
    static QString windowsSelfUpdateScript(const QString &installDir, const QString &exePath);
    static QString logValue(const QString &text);

    // Full JSON envelope, used by the command-line interface.
    QJsonObject command(const QStringList &args, QString *error = nullptr, int timeoutMs = 15000);

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void refreshQuietly();
    Q_INVOKABLE void add(const QString &url);
    Q_INVOKABLE void addMedia(const QString &url);
    Q_INVOKABLE QVariantList formats(const QString &url, bool playlist);
    Q_INVOKABLE void fetchFormats(const QString &url, bool playlist);
    Q_INVOKABLE void addMediaOptions(const QString &url, bool playlist, const QString &video,
                                     const QString &audio, bool subtitles, bool chapters,
                                     bool description, const QString &directory);
    Q_INVOKABLE void pause(const QString &id);
    Q_INVOKABLE void resume(const QString &id);
    Q_INVOKABLE void cancel(const QString &id);
    Q_INVOKABLE void pauseMany(const QStringList &ids);
    Q_INVOKABLE void resumeMany(const QStringList &ids);
    Q_INVOKABLE void cancelMany(const QStringList &ids);
    Q_INVOKABLE void retry(const QString &kind, const QString &value);
    Q_INVOKABLE void clearItem(const QString &kind, const QString &value);
    Q_INVOKABLE void retryItems(const QStringList &kinds, const QStringList &values);
    Q_INVOKABLE void clearItems(const QStringList &kinds, const QStringList &values);
    Q_INVOKABLE void clearHistory(const QStringList &texts);
    Q_INVOKABLE void clearCompleted(const QStringList &texts);
    Q_INVOKABLE void setSpeedLimit(const QString &value);
    Q_INVOKABLE void openCompleted(const QVariantMap &item);
    Q_INVOKABLE void revealCompleted(const QVariantMap &item);
    Q_INVOKABLE void copyCompleted(const QVariantMap &item);
    Q_INVOKABLE void openHistory(const QVariantMap &item);
    Q_INVOKABLE void copyHistory(const QVariantMap &item);
    Q_INVOKABLE void copyText(const QString &text);
    Q_INVOKABLE QString localFilePath(const QUrl &url) const;
    Q_INVOKABLE void verifyDependencies();
    Q_INVOKABLE void installMissingDependencies();
    Q_INVOKABLE void updateYtDlp();
    Q_INVOKABLE void resetSettings();
    Q_INVOKABLE bool chooseFolder(const QString &target, const QString &currentPath);
    Q_INVOKABLE bool chooseTorrentFile(const QString &currentPath);
    Q_INVOKABLE void pauseAllAndQuit();
    Q_INVOKABLE void checkForUpdates(bool automatic = false);
    Q_INVOKABLE void applyAppUpdate();
    Q_INVOKABLE void restartApp();
    Q_INVOKABLE void handleUri(const QString &uri);
    Q_INVOKABLE QString extensionFolderPath() const;
    Q_INVOKABLE void openExtensionFolder();
    QString troubleshootingLog() const;
    QString logFilePath() const;
    Q_INVOKABLE void clearTroubleshootingLog();
    Q_INVOKABLE void openLogFolder();

signals:
    void activeChanged();
    void queueChanged();
    void historyChanged();
    void completedChanged();
    void statusChanged();
    void speedLimitChanged();
    void busyChanged();
    void dependenciesChanged();
    void installingDependenciesChanged();
    void settingsChanged();
    void finishInBackgroundChanged();
    void backgroundWorkFinished();
    void folderPicked(const QString &target, const QString &path);
    void torrentPicked(const QString &path);
    void updateStateChanged();
    void troubleshootingLogChanged();
    void onlineChanged();
    void mediaOptionsRequested(const QString &url);
    void formatsReady(const QVariantList &formats);
    void formatsFailed(const QString &error);
    void taskFinished(const QString &text);

private:
    QJsonValue data(const QStringList &args, QString *error, int timeoutMs = 15000);
    bool useNativeEngine() const;
    void requestRefresh(bool quiet, bool afterAction);
    void refreshAfterAction();
    void startRefresh();
    void applySnapshot(const QJsonObject &data);
    void refreshLegacy();
    void runAction(const QStringList &args, const QString &message);
    void runActions(const QList<QStringList> &commands, const QString &message);
    void setStatus(const QString &message);
    void setBusy(bool busy);
    void setInstallingDependencies(bool installing);
    void loadSettings();
    void saveSettings() const;
    QProcessEnvironment scriptEnvironment() const;
    void runPrivilegedScript(const QStringList &scriptArgs, const QString &runningMessage,
                             const QString &successMessage, const QString &failureMessage);
    void runWindowsDepsInstaller(bool ytdlpOnly, const QString &runningMessage,
                                 const QString &successMessage, const QString &failureMessage);
    void scanDependencies();
    void logMessage(const QString &message);
    void startBridgeServer();
    void initNetworkMonitor();
    void applyNetworkProxy();
    void syncEngineOptions();
    static QString friendlyNetworkError(const QNetworkReply *reply);
    void checkDependencyVersions();
    void launch(const QString &target);
    QString resolveCompletedPath(const QVariantMap &item) const;

private slots:
    void updateYtDlpVersionInfo(const QString &installedVersion, const QString &latestVersion);

private:

    void applyWindowsUpdate();
    QVariantList m_active;
    QVariantList m_queue;
    QVariantList m_history;
    QVariantList m_completed;
    bool m_haveCompletedSnapshot = false;
    QString m_status;
    QString m_speedLimit = "0";
    bool m_busy = false;
    QProcess *m_refreshProcess = nullptr;
    bool m_refreshPending = false;
    bool m_refreshQuiet = false;
    bool m_pendingQuiet = true;
    bool m_discardCurrentRefresh = false;
    QProcess *m_formatsProcess = nullptr;
    QTimer *m_formatsTimeout = nullptr;
    QVariantList m_dependencies;
    int m_missingRequiredCount = 0;
    int m_missingOptionalCount = 0;
    int m_outdatedCount = 0;
    bool m_installingDependencies = false;
    QProcess *m_depsInstallProcess = nullptr;
    QProcess *m_ytdlpVersionProcess = nullptr;
    QNetworkAccessManager *m_network = nullptr;
    QString m_installedYtDlpVersion;
    QString m_latestYtDlpVersion;
    QString m_defaultDownloadDir = QStringLiteral("~/Downloads");
    int m_maxConcurrentDownloads = 3;
    QString m_cookiesBrowser = QStringLiteral("none");
    QString m_proxyUrl;
    qint64 m_lastUpdateCheck = 0;
    bool m_finishInBackground = false;
    bool m_online = true;
    DownloaderEngine *m_engine = nullptr;
    PortalPicker *m_portalPicker = nullptr;
    QString m_latestVersion;
    bool m_updateAvailable = false;
    bool m_checkingUpdate = false;
    bool m_updatingApp = false;
    bool m_updateInstalled = false;
    QString m_updateStatus;
    QProcess *m_updateProcess = nullptr;
    QTcpServer *m_bridgeServer = nullptr;
    QStringList m_logs;
};
