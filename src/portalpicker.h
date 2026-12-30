#pragma once

#include <QObject>
#include <QString>

// Native XDG Desktop Portal file/folder picker over D-Bus.
// Falls back cleanly (returns false) when no portal service is available.
class PortalPicker : public QObject {
    Q_OBJECT
public:
    explicit PortalPicker(QObject *parent = nullptr);
    ~PortalPicker() override;

    bool chooseFolder(const QString &title, const QString &currentPath, const QString &target);
    bool chooseTorrentFile(const QString &title, const QString &currentPath);

signals:
    void folderPicked(const QString &target, const QString &path);
    void filePicked(const QString &path);

private slots:
    void handleResponse(uint response, const QVariantMap &results);

private:
    bool openPortal(const QString &title, const QString &currentPath, bool directory,
                    const QString &target, bool isFolderMode);
    void closePendingRequest();

    QString m_pendingPath;
    QString m_pendingTarget;
    bool m_pendingIsFolder = true;
};
