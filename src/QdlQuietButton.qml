import QtQuick
import QtQuick.Controls

// Secondary action button: transparent until hovered, with optional accent
// selection and red destructive state. Adapted from ledger-app (MIT).
Button {
    id: control
    property bool activeChoice: false
    property bool danger: false
    property bool bordered: true
    property int labelSize: 14
    property color buttonAccent: theme.accent
    property color buttonForeground: theme.foreground

    implicitHeight: 34
    leftPadding: 14
    rightPadding: 14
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
        color: {
            if (!control.enabled)
                return "transparent"
            if (control.activeChoice) {
                var tint = Qt.rgba(control.buttonAccent.r, control.buttonAccent.g, control.buttonAccent.b, 0.20)
                return control.hovered ? Qt.rgba(control.buttonAccent.r, control.buttonAccent.g, control.buttonAccent.b, 0.32) : tint
            }
            if (control.down)
                return Qt.rgba(control.buttonForeground.r, control.buttonForeground.g, control.buttonForeground.b, 0.14)
            if (control.hovered)
                return Qt.rgba(control.buttonForeground.r, control.buttonForeground.g, control.buttonForeground.b, 0.08)
            return Qt.rgba(control.buttonForeground.r, control.buttonForeground.g, control.buttonForeground.b, 0.04)
        }
        border.width: control.activeChoice ? 2 : (control.bordered ? 1 : 0)
        border.color: {
            if (!control.enabled)
                return Qt.rgba(control.buttonForeground.r, control.buttonForeground.g, control.buttonForeground.b, 0.10)
            if (control.danger)
                return control.hovered ? theme.red : Qt.rgba(theme.red.r, theme.red.g, theme.red.b, 0.35)
            if (control.activeChoice || control.hovered)
                return control.buttonAccent
            return Qt.rgba(control.buttonForeground.r, control.buttonForeground.g, control.buttonForeground.b, 0.18)
        }
        Behavior on color { ColorAnimation { duration: 100 } }
        Behavior on border.color { ColorAnimation { duration: 100 } }
    }

    contentItem: Label {
        text: control.text
        color: !control.enabled ? theme.muted
               : control.danger ? theme.red
               : (control.activeChoice || control.hovered) ? control.buttonAccent
               : control.buttonForeground
        opacity: control.enabled ? 1.0 : 0.5
        font.pixelSize: Math.max(9, Math.round(control.labelSize * theme.textSize / 14))
        font.bold: control.activeChoice
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
