import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Browser extension setup & usage guide modal overlay.
Rectangle {
    id: root
    objectName: "extensionDialog"
    property color panelColor: theme.panel
    property color foregroundColor: theme.foreground
    property color mutedColor: theme.muted
    property color accentColor: theme.accent

    signal closeRequested()

    function fs(base) { return Math.max(9, Math.round(base * theme.textSize / 14)) }

    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.55)

    MouseArea {
        anchors.fill: parent
        onClicked: root.closeRequested()
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(580, parent.width - 32)
        height: extCol.implicitHeight + 40
        color: root.panelColor
        radius: Math.min(8, theme.radius)
        border.width: 1
        border.color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                              root.foregroundColor.b, 0.12)
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: extCol
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            Label {
                text: qsTr("Browser extension")
                font.pixelSize: root.fs(20)
                font.bold: true
                color: root.accentColor
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pixelSize: root.fs(13)
                lineHeight: 1.3
                color: root.foregroundColor
                text: qsTr("Send the active browser tab directly to Simple Download Manager as a standard file (aria2) or media (yt-dlp) download.")
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: stepsCol.implicitHeight + 20
                radius: Math.min(6, theme.radius)
                color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                               root.foregroundColor.b, 0.04)
                border.width: 1
                border.color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                                      root.foregroundColor.b, 0.10)

                ColumnLayout {
                    id: stepsCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: root.fs(13)
                        font.bold: true
                        color: root.foregroundColor
                        text: qsTr("Chrome / Chromium / Brave / Edge:")
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: root.fs(12)
                        lineHeight: 1.35
                        color: root.foregroundColor
                        opacity: 0.85
                        text: qsTr("1. Open chrome://extensions and enable Developer mode.\n"
                                   + "2. Click Load unpacked and select the extension folder.\n"
                                   + "3. Keep Simple Download Manager open and click the toolbar icon on any page.")
                    }

                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: root.fs(13)
                        font.bold: true
                        color: root.foregroundColor
                        text: qsTr("Firefox:")
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: root.fs(12)
                        lineHeight: 1.35
                        color: root.foregroundColor
                        opacity: 0.85
                        text: qsTr("1. Open about:debugging#/runtime/this-firefox.\n"
                                   + "2. Click Load Temporary Add-on… and select manifest.json inside the extension folder.")
                    }
                }
            }

            Label {
                Layout.fillWidth: true
                visible: backend.extensionFolderPath !== ""
                text: qsTr("Extension folder: %1").arg(backend.extensionFolderPath)
                font.pixelSize: root.fs(12)
                color: root.mutedColor
                elide: Text.ElideMiddle
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                QdlQuietButton {
                    objectName: "copyExtensionPathButton"
                    text: qsTr("Copy path")
                    enabled: backend.extensionFolderPath !== ""
                    onClicked: backend.copyText(backend.extensionFolderPath)
                }
                QdlPrimaryButton {
                    objectName: "openExtensionFolderButton"
                    text: qsTr("Open folder")
                    enabled: backend.extensionFolderPath !== ""
                    onClicked: backend.openExtensionFolder()
                }
                Item { Layout.fillWidth: true }
                QdlQuietButton {
                    objectName: "closeExtensionDialogButton"
                    text: qsTr("Close")
                    onClicked: root.closeRequested()
                }
            }
        }
    }
}
