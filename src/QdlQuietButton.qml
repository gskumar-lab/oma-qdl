import QtQuick
import QtQuick.Controls

// Secondary action button: transparent until hovered, with optional accent
// selection and red destructive state. Adapted from ledger-app (MIT).
Button {
    id: control
    property bool activeChoice: false
    property bool danger: false
    property int labelSize: 14
    property color buttonAccent: theme.accent
    property color buttonForeground: theme.foreground

    implicitHeight: 34
    leftPadding: 14
    rightPadding: 14
    topPadding: 0
    bottomPadding: 0
    flat: true

    background: Rectangle {
        radius: Math.min(4, theme.radius)
        color: !control.enabled ? "transparent"
               : control.down ? Qt.rgba(control.buttonForeground.r, control.buttonForeground.g,
                                        control.buttonForeground.b, 0.10)
               : control.hovered ? Qt.rgba(control.buttonForeground.r, control.buttonForeground.g,
                                           control.buttonForeground.b, 0.06)
               : "transparent"
        border.width: control.activeChoice ? 1 : 0
        border.color: control.buttonAccent
    }

    contentItem: Label {
        text: control.text
        color: control.danger ? theme.red
               : control.activeChoice ? control.buttonAccent
               : control.enabled ? control.buttonForeground : theme.muted
        font.pixelSize: Math.max(9, Math.round(control.labelSize * theme.textSize / 14))
        font.bold: control.activeChoice
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
