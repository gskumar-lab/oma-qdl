import QtQuick
import QtQuick.Controls

// ComboBox with the same hairline frame, focus treatment, and readable themed
// dropdown submenu as QdlField.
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

    delegate: ItemDelegate {
        width: ListView.view ? ListView.view.width : control.width
        implicitHeight: Math.max(36, Math.round(36 * theme.textSize / 14))
        highlighted: control.highlightedIndex === index

        contentItem: Label {
            text: control.textRole ? (typeof modelData === "object" ? modelData[control.textRole] : modelData)
                                   : modelData
            color: highlighted || (control.currentIndex === index)
                   ? control.comboAccent : control.comboForeground
            font.pixelSize: theme.textSize
            font.bold: control.currentIndex === index
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
        }

        background: Rectangle {
            color: highlighted
                   ? Qt.rgba(control.comboAccent.r, control.comboAccent.g, control.comboAccent.b, 0.16)
                   : (control.currentIndex === index
                      ? Qt.rgba(control.comboForeground.r, control.comboForeground.g, control.comboForeground.b, 0.06)
                      : "transparent")
        }
    }

    popup: Popup {
        y: control.height + 2
        width: control.width
        implicitHeight: Math.min(340, contentItem.implicitHeight + 8)
        padding: 4

        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: control.popup.visible ? control.delegateModel : null
            currentIndex: control.highlightedIndex
            ScrollIndicator.vertical: ScrollIndicator { }
        }

        background: Rectangle {
            color: theme.panel
            radius: Math.min(6, theme.radius)
            border.width: 1
            border.color: Qt.rgba(control.comboForeground.r, control.comboForeground.g,
                                  control.comboForeground.b, 0.22)
        }
    }
}
