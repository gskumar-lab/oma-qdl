import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Close confirmation sheet when downloads are still active.
Rectangle {
    id: root
    objectName: "closeConfirmDialog"
    property color panelColor: theme.panel
    property color foregroundColor: theme.foreground
    property color mutedColor: theme.muted
    property color accentColor: theme.accent
    property color dangerColor: theme.red
    property int activeCount: 0

    signal finishInBackgroundRequested()
    signal pauseAndQuitRequested()
    signal cancelRequested()

    function fs(base) { return Math.max(9, Math.round(base * theme.textSize / 14)) }

    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.55)

    MouseArea {
        anchors.fill: parent
        onClicked: root.cancelRequested()
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(460, parent.width - 32)
        height: closeConfirmCol.implicitHeight + 40
        color: root.panelColor
        radius: Math.min(8, theme.radius)
        border.width: 1
        border.color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                              root.foregroundColor.b, 0.12)
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: closeConfirmCol
            anchors.fill: parent
            anchors.margins: 20
            spacing: 10

            Label {
                text: qsTr("Active downloads running")
                font.pixelSize: root.fs(18)
                font.bold: true
                color: root.accentColor
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pixelSize: root.fs(13)
                color: root.mutedColor
                text: qsTr("%n download still active. Choose how you want to close.", "", root.activeCount)
            }

            Rectangle {
                objectName: "finishInBackgroundChoice"
                Layout.fillWidth: true
                implicitHeight: bgChoiceRow.implicitHeight + 18
                radius: Math.min(6, theme.radius)
                color: bgChoiceMouse.containsMouse
                       ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
                       : Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.04)
                border.width: 1
                border.color: bgChoiceMouse.containsMouse
                              ? root.accentColor
                              : Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.14)

                RowLayout {
                    id: bgChoiceRow
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            text: qsTr("Finish in background")
                            font.bold: true
                            font.pixelSize: root.fs(14)
                            color: root.foregroundColor
                        }
                        Label {
                            text: qsTr("Hide the window and quit automatically when done")
                            font.pixelSize: root.fs(12)
                            color: root.mutedColor
                        }
                    }
                    Label { text: "→"; font.bold: true; font.pixelSize: root.fs(15); color: root.accentColor }
                }
                MouseArea {
                    id: bgChoiceMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.finishInBackgroundRequested()
                }
            }

            Rectangle {
                objectName: "pauseAndQuitChoice"
                Layout.fillWidth: true
                implicitHeight: pauseChoiceRow.implicitHeight + 18
                radius: Math.min(6, theme.radius)
                color: pauseChoiceMouse.containsMouse
                       ? Qt.rgba(1.0, 0.37, 0.43, 0.14)
                       : Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.04)
                border.width: 1
                border.color: pauseChoiceMouse.containsMouse
                              ? root.dangerColor
                              : Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.14)

                RowLayout {
                    id: pauseChoiceRow
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            text: qsTr("Pause & quit")
                            font.bold: true
                            font.pixelSize: root.fs(14)
                            color: root.foregroundColor
                        }
                        Label {
                            text: qsTr("Pause active downloads and exit now")
                            font.pixelSize: root.fs(12)
                            color: root.mutedColor
                        }
                    }
                    Label { text: "→"; font.bold: true; font.pixelSize: root.fs(15); color: root.dangerColor }
                }
                MouseArea {
                    id: pauseChoiceMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.pauseAndQuitRequested()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                QdlQuietButton {
                    objectName: "cancelCloseConfirmButton"
                    text: qsTr("Cancel")
                    onClicked: root.cancelRequested()
                }
            }
        }
    }
}
