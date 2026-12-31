#include "portalpicker.h"

#ifdef QT_DBUS_LIB
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#endif
#include <QDir>
#include <QFileInfo>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QUrl>

#ifdef QT_DBUS_LIB
namespace {

QString portalToken() {
    return QStringLiteral("sdm_%1").arg(QRandomGenerator::global()->generate());
}

QByteArray portalPathBytes(const QString &path) {
    QString expanded = path.trimmed();
    if (expanded.startsWith(QLatin1Char('~')))
        expanded.replace(0, 1, QDir::homePath());
    if (expanded.isEmpty() || !QFileInfo::exists(expanded))
        expanded = QDir::homePath();
    QByteArray bytes = QDir(expanded).absolutePath().toUtf8();
    bytes.append('\0');
    return bytes;
}

} // namespace
#endif

PortalPicker::PortalPicker(QObject *parent) : QObject(parent) {}

PortalPicker::~PortalPicker() {
    closePendingRequest();
}

void PortalPicker::closePendingRequest() {
#ifdef QT_DBUS_LIB
    if (m_pendingPath.isEmpty())
        return;
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.portal.Desktop"),
        m_pendingPath,
        QStringLiteral("org.freedesktop.portal.Request"),
        QStringLiteral("Close"));
    QDBusConnection::sessionBus().asyncCall(msg);
    QDBusConnection::sessionBus().disconnect(
        QStringLiteral("org.freedesktop.portal.Desktop"),
        m_pendingPath,
        QStringLiteral("org.freedesktop.portal.Request"),
        QStringLiteral("Response"),
        this,
        SLOT(handleResponse(uint,QVariantMap)));
    m_pendingPath.clear();
#endif
}

bool PortalPicker::chooseFolder(const QString &title, const QString &currentPath, const QString &target) {
    return openPortal(title, currentPath, true, target, true);
}

bool PortalPicker::chooseTorrentFile(const QString &title, const QString &currentPath) {
    return openPortal(title, currentPath, false, QString(), false);
}

bool PortalPicker::openPortal(const QString &title, const QString &currentPath, bool directory,
                              const QString &target, bool isFolderMode) {
#ifdef QT_DBUS_LIB
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return false;

    QDBusInterface iface(
        QStringLiteral("org.freedesktop.portal.Desktop"),
        QStringLiteral("/org/freedesktop/portal/desktop"),
        QStringLiteral("org.freedesktop.portal.FileChooser"),
        bus);
    if (!iface.isValid())
        return false;

    closePendingRequest();
    m_pendingTarget = target;
    m_pendingIsFolder = isFolderMode;

    const QString token = portalToken();
    QString sender = bus.baseService();
    sender.remove(0, 1);
    sender.replace(QLatin1Char('.'), QLatin1Char('_'));
    const QString expectedPath = QStringLiteral("/org/freedesktop/portal/desktop/request/%1/%2").arg(sender, token);

    m_pendingPath = expectedPath;
    bus.connect(
        QStringLiteral("org.freedesktop.portal.Desktop"),
        m_pendingPath,
        QStringLiteral("org.freedesktop.portal.Request"),
        QStringLiteral("Response"),
        this,
        SLOT(handleResponse(uint,QVariantMap)));

    QVariantMap options;
    options.insert(QStringLiteral("handle_token"), token);
    options.insert(QStringLiteral("directory"), directory);
    options.insert(QStringLiteral("modal"), true);
    options.insert(QStringLiteral("current_folder"), portalPathBytes(currentPath));

    QDBusMessage call = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.portal.Desktop"),
        QStringLiteral("/org/freedesktop/portal/desktop"),
        QStringLiteral("org.freedesktop.portal.FileChooser"),
        QStringLiteral("OpenFile"));
    call << QString() << title << options;

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher](QDBusPendingCallWatcher *w) {
        QDBusPendingReply<QDBusObjectPath> reply = *w;
        w->deleteLater();
        if (reply.isError()) {
            closePendingRequest();
            return;
        }
        const QString actualPath = reply.value().path();
        if (!actualPath.isEmpty() && actualPath != m_pendingPath) {
            QDBusConnection bus = QDBusConnection::sessionBus();
            bus.disconnect(
                QStringLiteral("org.freedesktop.portal.Desktop"),
                m_pendingPath,
                QStringLiteral("org.freedesktop.portal.Request"),
                QStringLiteral("Response"),
                this,
                SLOT(handleResponse(uint,QVariantMap)));
            m_pendingPath = actualPath;
            bus.connect(
                QStringLiteral("org.freedesktop.portal.Desktop"),
                m_pendingPath,
                QStringLiteral("org.freedesktop.portal.Request"),
                QStringLiteral("Response"),
                this,
                SLOT(handleResponse(uint,QVariantMap)));
        }
    });

    return true;
#else
    Q_UNUSED(title)
    Q_UNUSED(currentPath)
    Q_UNUSED(directory)
    Q_UNUSED(target)
    Q_UNUSED(isFolderMode)
    return false;
#endif
}

void PortalPicker::handleResponse(uint response, const QVariantMap &results) {
    closePendingRequest();
    if (response != 0)
        return;

    const QStringList uris = results.value(QStringLiteral("uris")).toStringList();
    if (uris.isEmpty())
        return;
    const QUrl url(uris.first());
    const QString localPath = url.isLocalFile() ? url.toLocalFile() : url.toString();
    if (localPath.isEmpty())
        return;

    if (m_pendingIsFolder)
        emit folderPicked(m_pendingTarget, localPath);
    else
        emit filePicked(localPath);
}
