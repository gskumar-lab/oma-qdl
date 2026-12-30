import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Incomplete queue tab: resume, retry, or clear queued/failed items.
Item {
    id: root
    required property var win

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            QdlQuietButton {
                objectName: "queueResumeSelected"
                text: qsTr("Resume selected")
                enabled: root.win.selectedQueueResumeCount > 0
                onClicked: backend.resumeMany(root.win.selectedQueueResumeIds())
            }
            QdlQuietButton {
                objectName: "queueRetrySelected"
                text: qsTr("Retry selected")
                enabled: root.win.selectedQueueParts().kinds.length > 0
                onClicked: {
                    var parts = root.win.selectedQueueParts()
                    backend.retryItems(parts.kinds, parts.values)
                }
            }
            QdlQuietButton {
                objectName: "queueClearSelected"
                danger: true
                text: qsTr("Clear selected")
                enabled: root.win.selectedQueueParts().kinds.length > 0
                onClicked: {
                    var parts = root.win.selectedQueueParts()
                    backend.clearItems(parts.kinds, parts.values)
                }
            }
            Item { Layout.fillWidth: true }
            Label {
                text: qsTr("%1 selected").arg(root.win.selectedQueueParts().kinds.length)
                color: theme.muted
            }
        }

        ListView {
            id: queueList
            objectName: "queueList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: root.win.shownQueue
            spacing: 4
            ScrollBar.vertical: ScrollBar { }

            delegate: Item {
                width: ListView.view.width
                height: 62
                property bool selected: root.win.isSelected("selectedQueue", root.win.keyQueue(modelData))

                Rectangle {
                    anchors.fill: parent
                    color: parent.selected ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.13)
                    : queueRowMouse.containsMouse ? Qt.rgba(theme.foreground.r,
                                                            theme.foreground.g,
                                                            theme.foreground.b, 0.04)
                    : Qt.rgba(1, 1, 1, 0.02)
                    radius: Math.min(4, theme.radius)
                    border.width: parent.selected ? 1 : 0
                    border.color: theme.accent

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
                    id: queueRowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.win.toggle("selectedQueue", root.win.keyQueue(modelData))
                }

                RowLayout {
                    z: 1
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 8
                    spacing: 6
                    CheckBox {
                        objectName: "queueRowCheck"
                        checked: root.win.isSelected("selectedQueue", root.win.keyQueue(modelData))
                        onClicked: root.win.toggle("selectedQueue", root.win.keyQueue(modelData))
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            objectName: "queueTitleLabel"
                            text: root.win.queueTitle(modelData)
                            color: root.win.isSelected("selectedQueue", root.win.keyQueue(modelData))
                                   ? theme.foreground : theme.muted
                            font.bold: true
                        }
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: root.win.queueDetail(modelData)
                            color: modelData.kind === "failed" ? "#ff9e7d" : theme.muted
                            font.family: "monospace"
                            font.pixelSize: root.win.fs(11)
                        }
                    }
                    QdlTypeBadge {
                        objectName: "queueTypeBadge"
                        typeLabel: root.win.queueTypeLabel(modelData)
                    }
                    QdlQuietButton {
                        objectName: "queueResumeDirect"
                        text: qsTr("Resume")
                        flat: true
                        padding: 6
                        font.pixelSize: root.win.fs(11)
                        visible: modelData.kind === "aria2"
                        onClicked: backend.resume(root.win.queueValue(modelData))
                    }
                    QdlQuietButton {
                        objectName: "queueRetryDirect"
                        text: qsTr("Retry")
                        flat: true
                        padding: 6
                        font.pixelSize: root.win.fs(11)
                        onClicked: backend.retry(modelData.kind, root.win.queueValue(modelData))
                    }
                    QdlQuietButton {
                        objectName: "queueClearDirect"
                        danger: true
                        text: qsTr("Clear")
                        onClicked: backend.clearItem(modelData.kind, root.win.queueValue(modelData))
                    }
                }
            }

            Label {
                anchors.centerIn: parent
                visible: queueList.count === 0
                text: qsTr("No incomplete items")
                color: theme.muted
            }
        }
    }
}
