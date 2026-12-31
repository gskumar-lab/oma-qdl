// Theme watching follows Omacut (MIT, David Heinemeier Hansson).
#include "theme.h"

#include <QColor>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QtGlobal>
#include <cmath>

Theme::Theme(const QString &directory, QObject *parent, const QString &hyprctl,
             const QString &configFile)
    : QObject(parent),
      m_directory(directory.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current" : directory),
      m_configFile(configFile) {
    // Tests pass their own theme directory, so only use the real settings file
    // for the production constructor. An explicit configFile always wins.
    if (m_configFile.isEmpty() && directory.isEmpty())
        m_configFile = QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation)
                     + "/theme.json";
    loadSetting();

    m_debounce.setSingleShot(true);
    m_debounce.setInterval(80);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, &Theme::reload);

    // Corners follow Hyprland's effective rounding, which themes and personal
    // overrides can both set, so ask hyprctl rather than reading its config.
#ifndef Q_OS_WIN
    m_hyprctl = !hyprctl.isEmpty() ? hyprctl
              : directory.isEmpty() && !qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE")
                  ? QStandardPaths::findExecutable("hyprctl") : QString();
#else
    Q_UNUSED(hyprctl)
#endif
    m_roundingTimeout.setSingleShot(true);
    m_roundingTimeout.setInterval(500);
    connect(&m_roundingTimeout, &QTimer::timeout, &m_roundingProcess, &QProcess::kill);
    connect(&m_roundingProcess, &QProcess::errorOccurred, this, [this] { m_roundingTimeout.stop(); });
    connect(&m_roundingProcess, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_roundingTimeout.stop();
        if (!m_followOmarchy)
            return;
        const auto value = QJsonDocument::fromJson(m_roundingProcess.readAllStandardOutput()).object().value("int");
        if (code != 0 || status != QProcess::NormalExit || !value.isDouble() || value.toInt(-1) < 0)
            return;
        if (value.toInt() != m_radius) {
            m_radius = value.toInt();
            emit changed();
        }
    });
    m_roundingPoll.setInterval(1000);
    connect(&m_roundingPoll, &QTimer::timeout, this, &Theme::refreshRounding);
    if (!m_hyprctl.isEmpty())
        m_roundingPoll.start();
    reload();
}

Theme::~Theme() {
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingProcess.kill();
        m_roundingProcess.waitForFinished(1000);
    }
}

void Theme::refreshRounding() {
    if (!m_followOmarchy || m_hyprctl.isEmpty() || m_roundingProcess.state() != QProcess::NotRunning)
        return;
    m_roundingProcess.start(m_hyprctl, {"-j", "getoption", "decoration:rounding"});
    m_roundingTimeout.start();
}

void Theme::loadSetting() {
    if (m_configFile.isEmpty())
        return;
    QFile file(m_configFile);
    if (!file.open(QIODevice::ReadOnly))
        return;
    const auto settings = QJsonDocument::fromJson(file.readAll()).object();
    const auto follow = settings.value("followOmarchy");
    if (follow.isBool())
        m_followOmarchy = follow.toBool();
    const auto size = settings.value("textSize");
    if (size.isDouble())
        m_textSize = qBound(12, size.toInt(), 18);
}

void Theme::saveSetting() {
    if (m_configFile.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_configFile).absolutePath());
    QFile file(m_configFile);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    const QJsonObject object{{"followOmarchy", m_followOmarchy},
                             {"textSize", m_textSize}};
    file.write(QJsonDocument(object).toJson(QJsonDocument::Compact));
}

void Theme::setTextSize(int size) {
    size = qBound(12, size, 18);
    if (m_textSize == size)
        return;
    m_textSize = size;
    saveSetting();
    emit changed();
}

void Theme::setFollowOmarchy(bool follow) {
    if (m_followOmarchy == follow)
        return;
    m_followOmarchy = follow;
    saveSetting();
    if (!follow && m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingProcess.kill();
        m_roundingTimeout.stop();
    }
    reload();
    // reload() only reports visual changes, so always report the setting itself.
    emit changed();
}

QString Theme::readColor(const QString &path, const QString &key, const QString &fallback) {
    QFile file(path);
    if (file.open(QIODevice::ReadOnly)) {
        const QString pattern = QStringLiteral("^\\s*%1\\s*=\\s*[\"'](#[0-9a-fA-F]{6})[\"']")
                                    .arg(QRegularExpression::escape(key));
        const QRegularExpression expression(pattern, QRegularExpression::MultilineOption);
        const auto match = expression.match(QString::fromUtf8(file.readAll()));
        if (match.hasMatch())
            return match.captured(1);
    }
    return fallback;
}

QString Theme::readAccent(const QString &path) {
    return readColor(path, QStringLiteral("accent"), QStringLiteral("#FFD60A"));
}

void Theme::setPalette(const QString &accent, const QString &background,
                       const QString &darkerBackground, const QString &panel,
                       const QString &foreground, const QString &muted,
                       const QString &red, const QString &green,
                       const QString &yellow, const QString &blue) {
    const bool paletteChanged = m_accent != accent || m_background != background
            || m_darkerBackground != darkerBackground || m_panel != panel
            || m_foreground != foreground || m_muted != muted || m_red != red
            || m_green != green || m_yellow != yellow || m_blue != blue;
    if (!paletteChanged)
        return;
    m_accent = accent;
    m_background = background;
    m_darkerBackground = darkerBackground;
    m_panel = panel;
    m_foreground = foreground;
    m_muted = muted;
    m_red = red;
    m_green = green;
    m_yellow = yellow;
    m_blue = blue;
    emit changed();
}

QString Theme::accentForeground() const {
    const QColor c(m_accent);
    auto linear = [](double v) { return v <= .04045 ? v / 12.92 : std::pow((v + .055) / 1.055, 2.4); };
    const double luminance = .2126 * linear(c.redF()) + .7152 * linear(c.greenF()) + .0722 * linear(c.blueF());
    return luminance > .179 ? "black" : "white";
}

void Theme::reload() {
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);

    if (!m_followOmarchy) {
        setPalette("#FFD60A", "#0e0e10", "#08080a", "#1a1a1f",
                   "#e8e8ea", "#8a8a90", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa");
        if (m_radius != 0) {
            m_radius = 0;
            emit changed();
        }
        return;
    }

    refreshRounding();

    QString ancestor = m_directory;
    while (!QFileInfo::exists(ancestor) && ancestor != "/")
        ancestor = QFileInfo(ancestor).absolutePath();
    QStringList candidates{ancestor, QFileInfo(ancestor).absolutePath(), m_directory,
                           m_directory + "/theme", m_directory + "/theme/colors.toml"};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    const QString colors = m_directory + "/theme/colors.toml";
    setPalette(readColor(colors, "accent", "#FFD60A"),
               readColor(colors, "background", "#0e0e10"),
               readColor(colors, "darker_background", "#08080a"),
               readColor(colors, "lighter_background", "#1a1a1f"),
               readColor(colors, "foreground", "#e8e8ea"),
               readColor(colors, "muted", "#8a8a90"),
               readColor(colors, "red", "#f38ba8"),
               readColor(colors, "green", "#a6e3a1"),
               readColor(colors, "yellow", "#f9e2af"),
               readColor(colors, "blue", "#89b4fa"));
}
