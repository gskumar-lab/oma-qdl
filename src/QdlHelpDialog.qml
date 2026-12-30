import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Keyboard shortcuts modal overlay.
Rectangle {
    id: root
    property color panelColor: theme.panel
    property color foregroundColor: theme.foreground
    property color mutedColor: theme.muted
    property color accentColor: theme.accent
    property string backendScriptPath: ""

    signal closeRequested()
    signal extensionHelpRequested()

    function fs(base) { return Math.max(9, Math.round(base * theme.textSize / 14)) }

    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.55)

    MouseArea {
        anchors.fill: parent
        onClicked: root.closeRequested()
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(520, parent.width - 48)
        height: 390
        color: root.panelColor
        radius: Math.min(8, theme.radius)
        border.width: 1
        border.color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                              root.foregroundColor.b, 0.12)
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 8

            Label {
                text: qsTr("Shortcuts")
                font.pixelSize: root.fs(20)
                font.bold: true
                color: root.accentColor
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Space — add the URL above\n"
                           + "Ctrl+L — focus the URL field\n"
                           + "Ctrl+M — media options\n"
                           + "Ctrl+, — settings\n"
                           + "Ctrl+Plus / Ctrl+Minus / Ctrl+0 — text size\n"
                           + "/ — filter the current list\n"
                           + "Ctrl+1/2/3/4 — switch tabs\n"
                           + "Q — quit\n"
                           + "? — toggle this help\n"
                           + "Tip: Drag & drop URLs, .torrent, or .txt files anywhere")
            }
            Item { Layout.fillHeight: true }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Label {
                    Layout.fillWidth: true
                    text: qsTr("Backend: %1").arg(root.backendScriptPath)
                    font.pixelSize: root.fs(11)
                    color: root.mutedColor
                    elide: Text.ElideRight
                }
                QdlQuietButton {
                    objectName: "helpExtensionButton"
                    implicitHeight: 28
                    labelSize: 11
                    text: qsTr("Browser extension")
                    onClicked: root.extensionHelpRequested()
                }
            }
        }
    }
}
