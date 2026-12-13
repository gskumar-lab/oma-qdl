#pragma once

#include <QJsonObject>
#include <QJsonValue>
#include <QObject>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>

class QProcess;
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
    Q_PROPERTY(QString scriptPath READ scriptPath CONSTANT)
    Q_PROPERTY(QVariantList dependencies READ dependencies NOTIFY dependenciesChanged)
    Q_PROPERTY(int missingRequiredCount READ missingRequiredCount NOTIFY dependenciesChanged)
    Q_PROPERTY(int missingOptionalCount READ missingOptionalCount NOTIFY dependenciesChanged)
    Q_PROPERTY(bool dependenciesReady READ dependenciesReady NOTIFY dependenciesChanged)
    Q_PROPERTY(bool installingDependencies READ installingDependencies NOTIFY installingDependenciesChanged)
    Q_PROPERTY(QString dependencyInstallCommand READ dependencyInstallCommand CONSTANT)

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
    QString scriptPath() const;
    QVariantList dependencies() const { return m_dependencies; }
    int missingRequiredCount() const { return m_missingRequiredCount; }
    int missingOptionalCount() const { return m_missingOptionalCount; }
    bool dependenciesReady() const { return m_missingRequiredCount == 0; }
    bool installingDependencies() const { return m_installingDependencies; }
    QString dependencyInstallCommand() const;
    QJsonObject dependencyReport() const;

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
    void formatsReady(const QVariantList &formats);
    void formatsFailed(const QString &error);
    void taskFinished(const QString &text);

private:
    QJsonValue data(const QStringList &args, QString *error, int timeoutMs = 15000);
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
    void scanDependencies();
    void launch(const QString &target);
    QString resolveCompletedPath(const QVariantMap &item) const;
    static QString logValue(const QString &text);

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
    bool m_installingDependencies = false;
    QProcess *m_depsInstallProcess = nullptr;
};
