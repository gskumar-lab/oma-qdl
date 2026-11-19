#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QTimer>

class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString accent READ accent NOTIFY changed)
    Q_PROPERTY(QString accentForeground READ accentForeground NOTIFY changed)
    Q_PROPERTY(QString background READ background NOTIFY changed)
    Q_PROPERTY(QString darkerBackground READ darkerBackground NOTIFY changed)
    Q_PROPERTY(QString panel READ panel NOTIFY changed)
    Q_PROPERTY(QString foreground READ foreground NOTIFY changed)
    Q_PROPERTY(QString muted READ muted NOTIFY changed)
    Q_PROPERTY(QString red READ red NOTIFY changed)
    Q_PROPERTY(QString green READ green NOTIFY changed)
    Q_PROPERTY(QString yellow READ yellow NOTIFY changed)
    Q_PROPERTY(QString blue READ blue NOTIFY changed)
    Q_PROPERTY(int radius READ radius NOTIFY changed)
    Q_PROPERTY(int textSize READ textSize WRITE setTextSize NOTIFY changed)
    Q_PROPERTY(bool followOmarchy READ followOmarchy WRITE setFollowOmarchy NOTIFY changed)

public:
    explicit Theme(const QString &currentDirectory = {}, QObject *parent = nullptr,
                   const QString &hyprctl = {}, const QString &configFile = {});
    ~Theme() override;

    QString accent() const { return m_accent; }
    QString accentForeground() const;
    QString background() const { return m_background; }
    QString darkerBackground() const { return m_darkerBackground; }
    QString panel() const { return m_panel; }
    QString foreground() const { return m_foreground; }
    QString muted() const { return m_muted; }
    QString red() const { return m_red; }
    QString green() const { return m_green; }
    QString yellow() const { return m_yellow; }
    QString blue() const { return m_blue; }
    int radius() const { return m_radius; }
    int textSize() const { return m_textSize; }
    void setTextSize(int size);
    bool followOmarchy() const { return m_followOmarchy; }
    void setFollowOmarchy(bool follow);

    static QString readAccent(const QString &path);

signals:
    void changed();

private:
    static QString readColor(const QString &path, const QString &key, const QString &fallback);
    void setPalette(const QString &accent, const QString &background,
                    const QString &darkerBackground, const QString &panel,
                    const QString &foreground, const QString &muted,
                    const QString &red, const QString &green,
                    const QString &yellow, const QString &blue);
    void reload();
    void refreshRounding();
    void loadSetting();
    void saveSetting();

    QString m_directory;
    QString m_accent = "#FFD60A";
    QString m_background = "#0e0e10";
    QString m_darkerBackground = "#08080a";
    QString m_panel = "#1a1a1f";
    QString m_foreground = "#e8e8ea";
    QString m_muted = "#8a8a90";
    QString m_red = "#f38ba8";
    QString m_green = "#a6e3a1";
    QString m_yellow = "#f9e2af";
    QString m_blue = "#89b4fa";
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QString m_hyprctl;
    QString m_configFile;
    bool m_followOmarchy = true;
    int m_radius = 0;
    int m_textSize = 14;
    QProcess m_roundingProcess;
    QTimer m_roundingPoll, m_roundingTimeout;
};
