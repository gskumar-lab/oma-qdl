import QtQuick
import QtQuick.Controls.Basic

// Basic TextField avoids a floating Material label and keeps dense forms
// readable. Visual language adapted from ledger-app (MIT, G S Kumar).
TextField {
    id: control
    property color fieldForeground: theme.foreground
    property color fieldAccent: theme.accent

    implicitHeight: 38
    leftPadding: 10
    rightPadding: 10
    topPadding: 0
    bottomPadding: 0
    verticalAlignment: TextInput.AlignVCenter
    color: control.fieldForeground
    placeholderTextColor: theme.muted
    selectionColor: control.fieldAccent
    selectedTextColor: theme.accentForeground
    font.pixelSize: Math.max(9, Math.round(15 * theme.textSize / 14))
    selectByMouse: true

    background: Rectangle {
        radius: Math.min(4, theme.radius)
        color: Qt.rgba(1, 1, 1, 0.04)
        border.width: 1
        border.color: control.activeFocus ? control.fieldAccent
                                         : Qt.rgba(control.fieldForeground.r,
                                                   control.fieldForeground.g,
                                                   control.fieldForeground.b, 0.18)
    }
}
