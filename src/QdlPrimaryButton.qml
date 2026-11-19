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

    background: Rectangle {
        radius: Math.min(4, theme.radius)
        color: control.buttonAccent
        opacity: !control.enabled ? 0.4 : control.down ? 0.78 : control.hovered ? 0.9 : 1
    }

    contentItem: Label {
        text: control.text
        color: control.buttonForeground
        font.pixelSize: Math.max(9, Math.round(control.labelSize * theme.textSize / 14))
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
