import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Active downloads tab: batch actions toolbar and live progress card list.
Item {
    id: root
    required property var win

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            QdlQuietButton {
                objectName: "activePauseSelected"
                text: qsTr("Pause selected")
                enabled: root.win.selectedActiveCount > 0 && root.win.selectedActiveIds("pause").length > 0
                onClicked: backend.pauseMany(root.win.selectedActiveIds("pause"))
            }
            QdlQuietButton {
                objectName: "activeResumeSelected"
                text: qsTr("Resume selected")
                enabled: root.win.selectedActiveCount > 0 && root.win.selectedActiveIds("resume").length > 0
                onClicked: backend.resumeMany(root.win.selectedActiveIds("resume"))
            }
            QdlQuietButton {
                objectName: "activeCancelSelected"
                danger: true
                text: qsTr("Cancel selected")
                enabled: root.win.selectedActiveCount > 0 && root.win.selectedActiveIds("cancel").length > 0
                onClicked: backend.cancelMany(root.win.selectedActiveIds("cancel"))
            }
            Item { Layout.fillWidth: true }
            Label {
                text: qsTr("%1 selected").arg(root.win.selectedActiveCount)
                color: theme.muted
            }
        }

        ListView {
            id: activeList
            objectName: "activeList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: root.win.shownActive
            spacing: 8
            ScrollBar.vertical: ScrollBar { }

            delegate: Item {
                width: ListView.view.width
                height: 126
                property bool selected: root.win.isSelected("selectedActive", root.win.keyActive(modelData))

                Rectangle {
                    anchors.fill: parent
                    color: parent.selected
                           ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.13)
                           : activeRowMouse.containsMouse
                             ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)
                             : Qt.rgba(1, 1, 1, 0.02)
                    radius: Math.min(6, theme.radius)
                    border.width: 1
                    border.color: parent.selected
                                  ? theme.accent
                                  : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.06)

                    Rectangle {
                        x: 8
                        y: 8
                        width: 3
                        height: parent.height - 16
                        radius: Math.min(2, theme.radius)
                        color: theme.accent
                        visible: parent.parent.selected
                    }
                }

                MouseArea {
                    id: activeRowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.win.toggle("selectedActive", root.win.keyActive(modelData))
                }

                CheckBox {
                    objectName: "activeRowCheck"
                    z: 1
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    checked: parent.selected
                    onClicked: root.win.toggle("selectedActive", root.win.keyActive(modelData))
                }

                ColumnLayout {
                    z: 1
                    anchors.fill: parent
                    anchors.leftMargin: 48
                    anchors.rightMargin: 12
                    anchors.topMargin: 10
                    anchors.bottomMargin: 10
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            objectName: "activeNameLabel"
                            text: modelData.name || qsTr("Waiting for metadata…")
                            elide: Text.ElideRight
                            font.bold: true
                        }
                        Rectangle {
                            id: statusChip
                            implicitWidth: Math.min(150, statusText.implicitWidth + 16)
                            implicitHeight: root.win.fs(20)
                            color: Qt.rgba(statusText.color.r, statusText.color.g, statusText.color.b, 0.12)
                            border.width: 1
                            border.color: Qt.rgba(statusText.color.r, statusText.color.g, statusText.color.b, 0.45)
                            radius: Math.min(3, theme.radius)
                            Label {
                                id: statusText
                                objectName: "activeStatusLabel"
                                anchors.centerIn: parent
                                width: Math.min(134, implicitWidth)
                                text: root.win.taskStatus(modelData)
                                color: root.win.taskStatusColor(modelData)
                                elide: Text.ElideRight
                                font.pixelSize: root.win.fs(10)
                                font.bold: true
                            }
                        }
                        QdlTypeBadge {
                            objectName: "activeTypeBadge"
                            typeLabel: root.win.activeTypeLabel(modelData)
                        }
                        Label {
                            objectName: "activeProgressLabel"
                            text: Math.round(Number(modelData.progress || 0)) + "%"
                            font.pixelSize: root.win.fs(11)
                            color: theme.muted
                        }
                    }

                    ProgressBar {
                        Layout.fillWidth: true
                        from: 0
                        to: 100
                        value: Math.min(100, Math.max(0, Number(modelData.progress || 0)))
                        indeterminate: Number(modelData.total || 0) <= 0 && Number(modelData.progress || 0) <= 0
                        Material.accent: theme.accent
                        Behavior on value { NumberAnimation { duration: 200 } }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            objectName: "activeDetailLabel"
                            Layout.fillWidth: true
                            text: modelData.error ? root.win.taskState(modelData) : root.win.taskDetail(modelData)
                            elide: Text.ElideRight
                            color: modelData.error ? "#ff8888" : "#aaa"
                            font.pixelSize: root.win.fs(11)
                        }
                        QdlQuietButton {
                            objectName: "activePauseDirect"
                            visible: !root.win.taskIsPaused(modelData) && !root.win.taskIsDone(modelData)
                            text: qsTr("Pause")
                            onClicked: backend.pause(root.win.keyActive(modelData))
                        }
                        QdlQuietButton {
                            objectName: "activeResumeDirect"
                            visible: root.win.taskIsPaused(modelData) && !root.win.taskIsDone(modelData)
                            text: qsTr("Resume")
                            onClicked: backend.resume(root.win.keyActive(modelData))
                        }
                        QdlQuietButton {
                            objectName: "activeCancelDirect"
                            danger: true
                            visible: !root.win.taskIsDone(modelData)
                            text: qsTr("Cancel")
                            onClicked: backend.cancel(root.win.keyActive(modelData))
                        }
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: 4
                visible: activeList.count === 0

                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr("No active downloads")
                    color: theme.muted
                    font.bold: true
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr("Paste a URL above or drop a .torrent file to start")
                    color: theme.muted
                    opacity: 0.7
                    font.pixelSize: root.win.fs(11)
                }
            }
        }
    }
}
