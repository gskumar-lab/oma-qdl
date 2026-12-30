import QtQuick
import QtQuick.Controls

// Compact pill badge showing a download's transport/source type.
Rectangle {
    id: badgeRoot
    property string typeLabel: "HTTP"
    property color mutedColor: theme.muted

    readonly property color badgeColor: {
        if (typeLabel === "yt-dlp") return theme.accent
        if (typeLabel === "Magnet") return "#f5a623"
        if (typeLabel === "Torrent") return "#5ad27a"
        return mutedColor
    }

    implicitWidth: badgeText.implicitWidth + 12
    implicitHeight: badgeText.implicitHeight + 6
    radius: Math.min(3, theme.radius)
    color: Qt.rgba(badgeColor.r, badgeColor.g, badgeColor.b, 0.14)
    border.width: 1
    border.color: Qt.rgba(badgeColor.r, badgeColor.g, badgeColor.b, 0.38)

    Label {
        id: badgeText
        anchors.centerIn: parent
        text: badgeRoot.typeLabel
        color: badgeRoot.badgeColor
        font.pixelSize: Math.max(9, Math.round(10 * theme.textSize / 14))
        font.bold: true
    }
}
