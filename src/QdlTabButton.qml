import QtQuick
import QtQuick.Controls

// Text-only tab with an accent underline, adapted from ledger-app (MIT).
TabButton {
    id: tab
    implicitWidth: Math.max(72, label.implicitWidth + 26)
    implicitHeight: 44
    hoverEnabled: true

    HoverHandler {
        enabled: tab.enabled
        cursorShape: Qt.PointingHandCursor
    }

    background: Rectangle {
        color: "transparent"
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 2
            radius: Math.min(1, theme.radius)
            color: theme.accent
            visible: tab.checked
        }
    }

    contentItem: Label {
        id: label
        text: tab.text
        color: tab.checked ? theme.foreground : theme.muted
        font.pixelSize: theme.textSize
        font.bold: tab.checked
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
