import QtQuick
import QtQuick.Controls

// ComboBox with the same hairline frame and focus treatment as QdlField.
ComboBox {
    id: control
    property color comboForeground: theme.foreground
    property color comboAccent: theme.accent

    implicitHeight: 38
    leftPadding: 10
    rightPadding: 32
    topPadding: 0
    bottomPadding: 0

    background: Rectangle {
        radius: Math.min(4, theme.radius)
        color: Qt.rgba(1, 1, 1, 0.04)
        border.width: 1
        border.color: control.activeFocus ? control.comboAccent
                                         : Qt.rgba(control.comboForeground.r,
                                                   control.comboForeground.g,
                                                   control.comboForeground.b, 0.18)
    }

    contentItem: Label {
        text: control.displayText
        color: control.comboForeground
        font.pixelSize: theme.textSize
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
