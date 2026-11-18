#include "backend.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QProcess>
#include <QStandardPaths>

Backend::Backend(QObject *parent) : QObject(parent) {
    refresh();
}

QString Backend::scriptPath() const {
    const QString fromEnvironment = qEnvironmentVariable("OMA_QDL_SCRIPT");
    if (!fromEnvironment.isEmpty() && QFile::exists(fromEnvironment))
        return fromEnvironment;

    // Installed location first, then the source tree next to a dev build.
    const QString candidates[] = {
        "/usr/share/oma-qdl/integrated-downloader.sh",
        QCoreApplication::applicationDirPath() + "/../data/integrated-downloader.sh",
        QCoreApplication::applicationDirPath() + "/../../data/integrated-downloader.sh"
    };
    for (const auto &path : candidates)
        if (QFile::exists(path))
            return QFileInfo(path).absoluteFilePath();
    return {};
}

QJsonObject Backend::command(const QStringList &args, QString *error) {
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
    if (!process.waitForFinished(15000)) {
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

QJsonValue Backend::data(const QStringList &args, QString *error) {
    return command(args, error).value("data");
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
    setBusy(true);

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
        m_speedLimit = limitValue.toObject().value("limit").toString("0");
        emit speedLimitChanged();
    }

    // History changes rarely, so it is loaded once with the first refresh.
    if (m_history.isEmpty()) {
        error.clear();
        const QJsonValue historyValue = data({"--json", "history"}, &error);
        if (error.isEmpty()) {
            m_history = historyValue.toArray().toVariantList();
            emit historyChanged();
        }
    }

    setBusy(false);
}

void Backend::runAction(const QStringList &args, const QString &message) {
    QString error;
    command(args, &error);
    refresh();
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

void Backend::setSpeedLimit(const QString &value) {
    const QString speed = value.trimmed();
    if (speed.isEmpty()) {
        setStatus(tr("Enter a speed such as 2M or 500K"));
        return;
    }
    runAction({"--json", "setlimit", speed}, tr("Speed limit set to %1").arg(speed));
}
