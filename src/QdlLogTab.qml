import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Shared log tab component used by both History and Completed tabs.
Item {
    id: root
    required property var win
    required property string prefix
    required property string mapName
    required property var allItems
    required property var shownItems
    required property var selectedMap
    required property string emptyText
    property bool showReveal: false

    signal clearItems(var texts)
    signal openItem(var item)
    signal revealItem(var item)
    signal copyItem(var item)

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            QdlQuietButton {
                objectName: root.prefix + "ClearSelected"
                danger: true
                text: qsTr("Clear selected")
                enabled: root.win.selectedTexts(root.allItems, root.selectedMap).length > 0
                onClicked: root.clearItems(root.win.selectedTexts(root.allItems, root.selectedMap))
            }
            QdlQuietButton {
                objectName: root.prefix + "ClearAll"
                danger: true
                text: qsTr("Clear all")
                enabled: root.allItems.length > 0
                onClicked: root.clearItems(root.win.allTexts(root.allItems))
            }
            Item { Layout.fillWidth: true }
            Label {
                text: qsTr("%1 selected").arg(root.win.selectedTexts(root.allItems, root.selectedMap).length)
                color: theme.muted
            }
        }

        ListView {
            id: logList
            objectName: root.prefix + "List"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: root.shownItems
            spacing: 4
            ScrollBar.vertical: ScrollBar { }

            delegate: Item {
                width: ListView.view.width
                height: 56
                property bool selected: root.win.isSelected(root.mapName, root.win.keyText(modelData))

                Rectangle {
                    anchors.fill: parent
                    color: parent.selected ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.13)
                    : rowMouse.containsMouse ? Qt.rgba(theme.foreground.r,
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
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.win.toggle(root.mapName, root.win.keyText(modelData))
                }

                RowLayout {
                    z: 1
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 8
                    spacing: 6
                    CheckBox {
                        objectName: root.prefix + "RowCheck"
                        checked: root.win.isSelected(root.mapName, root.win.keyText(modelData))
                        onClicked: root.win.toggle(root.mapName, root.win.keyText(modelData))
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            objectName: root.prefix + "TextLabel"
                            text: root.win.logName(modelData.text)
                            color: root.win.isSelected(root.mapName, root.win.keyText(modelData)) ? "#fff" : "#bbb"
                            font.family: "monospace"
                            font.pixelSize: root.win.fs(12)
                            font.bold: true
                        }
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            objectName: root.prefix + "TimeLabel"
                            text: root.win.logTime(modelData.text)
                            visible: text !== ""
                            color: theme.muted
                            font.family: "monospace"
                            font.pixelSize: root.win.fs(10)
                        }
                    }
                    QdlTypeBadge {
                        objectName: root.prefix + "TypeBadge"
                        typeLabel: root.win.textTypeLabel((modelData.path ? modelData.path + " " : "") + (modelData.text || ""))
                    }
                    QdlQuietButton {
                        objectName: root.prefix + "OpenDirect"
                        text: qsTr("Open")
                        flat: true
                        padding: 6
                        font.pixelSize: root.win.fs(11)
                        onClicked: root.openItem(modelData)
                    }
                    QdlQuietButton {
                        objectName: root.prefix + "RevealDirect"
                        visible: root.showReveal
                        text: qsTr("Show")
                        flat: true
                        padding: 6
                        font.pixelSize: root.win.fs(11)
                        onClicked: root.revealItem(modelData)
                    }
                    QdlQuietButton {
                        objectName: root.prefix + "CopyDirect"
                        text: qsTr("Copy")
                        flat: true
                        padding: 6
                        font.pixelSize: root.win.fs(11)
                        onClicked: root.copyItem(modelData)
                    }
                    QdlQuietButton {
                        objectName: root.prefix + "ClearDirect"
                        danger: true
                        text: qsTr("Clear")
                        onClicked: root.clearItems([root.win.keyText(modelData)])
                    }
                }
            }

            Label {
                anchors.centerIn: parent
                visible: logList.count === 0
                text: root.emptyText
                color: theme.muted
            }
        }
    }
}
