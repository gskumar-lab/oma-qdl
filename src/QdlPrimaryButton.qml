import QtQuick
import QtQuick.Controls

// Flat accent action button. Visual language adapted from ledger-app
// (MIT, G S Kumar); stock Button behavior is preserved.
Button {
    id: control
    property int labelSize: 14
    property color buttonAccent: theme.accent
    property color buttonForeground: theme.accentForeground

    implicitHeight: 36
    leftPadding: 18
    rightPadding: 18
    topPadding: 0
    bottomPadding: 0
    flat: true
    hoverEnabled: true

    HoverHandler {
        enabled: control.enabled
        cursorShape: Qt.PointingHandCursor
    }

    background: Rectangle {
        radius: Math.min(4, theme.radius)
        color: !control.enabled ? control.buttonAccent
               : control.down ? Qt.darker(control.buttonAccent, 1.18)
               : control.hovered ? Qt.lighter(control.buttonAccent, 1.18)
               : control.buttonAccent
        border.color: (control.enabled && control.hovered) ? Qt.lighter(control.buttonAccent, 1.35) : "transparent"
        border.width: (control.enabled && control.hovered) ? 1 : 0
        opacity: control.enabled ? 1.0 : 0.45
        Behavior on opacity { NumberAnimation { duration: 100 } }
        Behavior on color { ColorAnimation { duration: 100 } }
    }

    contentItem: Label {
        text: control.text
        color: control.buttonForeground
        opacity: control.enabled ? 1.0 : 0.45
        font.pixelSize: Math.max(9, Math.round(control.labelSize * theme.textSize / 14))
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
