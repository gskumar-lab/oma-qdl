import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Bottom status bar split into status/text-size (row 1) and speed limit controls (row 2).
Rectangle {
    id: bottomBar
    objectName: "bottomBar"
    property string completionMessage: ""
    property color deepColor: theme.deep
    property color successColor: "#78e08f"

    readonly property int controlHeight: Math.max(32, fs(26))
    readonly property real textScale: theme.textSize / 14
    readonly property bool typing: limitField.activeFocus

    Layout.fillWidth: true
    implicitHeight: bottomBarLayout.implicitHeight + 20
    radius: Math.min(6, theme.radius)
    color: deepColor
    border.width: 1
    border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)

    function fs(base) { return Math.max(9, Math.round(base * theme.textSize / 14)) }

    function logName(text) {
        var idx = String(text || "").indexOf("\t")
        return idx >= 0 ? String(text).slice(0, idx) : String(text || "")
    }

    function limitText(val) {
        var bytes = Number(val || 0)
        if (!(bytes > 0)) return "0"
        if (bytes % 1048576 === 0) return (bytes / 1048576) + "M"
        if (bytes % 1024 === 0) return (bytes / 1024) + "K"
        return String(bytes)
    }

    function syncSpeedLimit(val) {
        if (!limitField.activeFocus)
            limitField.text = limitText(val)
    }

    ColumnLayout {
        id: bottomBarLayout
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                objectName: "statusDot"
                Layout.alignment: Qt.AlignVCenter
                width: 7
                height: 7
                radius: 3
                color: statusLabel.color
            }
            Label {
                id: statusLabel
                objectName: "statusLabel"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 0
                Layout.alignment: Qt.AlignVCenter
                text: bottomBar.completionMessage
                      ? qsTr("Completed: %1").arg(bottomBar.logName(bottomBar.completionMessage))
                      : backend.status
                elide: Text.ElideRight
                color: bottomBar.completionMessage ? bottomBar.successColor
                       : backend.busy ? theme.accent : theme.muted
                font.pixelSize: bottomBar.fs(12)
                ToolTip.visible: statusHover.hovered && statusLabel.truncated
                ToolTip.text: text
                HoverHandler {
                    id: statusHover
                }
            }
            BusyIndicator {
                Layout.alignment: Qt.AlignVCenter
                running: backend.busy
                visible: backend.busy
                implicitWidth: 22
                implicitHeight: 22
            }
            Label {
                objectName: "textSizeLabel"
                Layout.alignment: Qt.AlignVCenter
                text: qsTr("Text size")
                color: theme.muted
                font.pixelSize: bottomBar.fs(12)
            }
            QdlCombo {
                id: textSizeCombo
                objectName: "textSizeCombo"
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: Math.max(150, Math.round(162 * bottomBar.textScale))
                implicitHeight: bottomBar.controlHeight
                model: [
                    { label: qsTr("Small (12)"), value: 12 },
                    { label: qsTr("Default (14)"), value: 14 },
                    { label: qsTr("Large (16)"), value: 16 },
                    { label: qsTr("Extra large (18)"), value: 18 }
                ]
                textRole: "label"
                currentIndex: (theme.textSize - 12) / 2
                onCurrentIndexChanged: {
                    if (currentIndex < 0 || currentIndex >= model.length)
                        return
                    var value = model[currentIndex].value
                    if (theme.textSize !== value)
                        theme.textSize = value
                }
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Text size (Ctrl+Plus / Ctrl+Minus)")

                Connections {
                    target: theme
                    function onChanged() {
                        textSizeCombo.currentIndex = (theme.textSize - 12) / 2
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Label {
                objectName: "limitLabel"
                Layout.alignment: Qt.AlignVCenter
                text: qsTr("Speed limit")
                color: theme.muted
                font.pixelSize: bottomBar.fs(12)
            }
            QdlField {
                id: limitField
                objectName: "limitField"
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 84
                implicitHeight: bottomBar.controlHeight
                font.pixelSize: bottomBar.fs(13)
                // Assign once instead of binding so live refreshes
                // cannot replace the value while it is being edited.
                Component.onCompleted: text = bottomBar.limitText(backend.speedLimit)
                placeholderText: "2M"
                selectByMouse: true
                onAccepted: {
                    if (text.trim().length > 0)
                        backend.setSpeedLimit(text)
                }
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Speed limit for new downloads (e.g. 2M; 0 is unlimited)")
            }
            QdlQuietButton {
                objectName: "applyLimitButton"
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: bottomBar.controlHeight
                labelSize: 12
                text: qsTr("Apply")
                enabled: limitField.text.trim().length > 0
                onClicked: backend.setSpeedLimit(limitField.text)
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Apply speed limit (Enter)")
            }
            Item {
                objectName: "presetLimitBox"
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 4
                Layout.preferredWidth: presetRow.implicitWidth + 4
                Layout.preferredHeight: bottomBar.controlHeight

                Rectangle {
                    anchors.fill: parent
                    radius: Math.min(4, theme.radius)
                    color: "transparent"
                    border.width: 1
                    border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.18)
                }
                RowLayout {
                    id: presetRow
                    anchors.centerIn: parent
                    spacing: 2

                    Repeater {
                        model: [
                            { objName: "presetLimitUnlimited", label: qsTr("Unlimited"), val: "0", tip: qsTr("Remove speed limit") },
                            { objName: "presetLimit1M", label: "1M", val: "1M", tip: qsTr("Limit new downloads to 1 MB/s") },
                            { objName: "presetLimit2M", label: "2M", val: "2M", tip: qsTr("Limit new downloads to 2 MB/s") },
                            { objName: "presetLimit5M", label: "5M", val: "5M", tip: qsTr("Limit new downloads to 5 MB/s") }
                        ]

                        QdlQuietButton {
                            required property var modelData
                            objectName: modelData.objName
                            Layout.alignment: Qt.AlignVCenter
                            implicitHeight: bottomBar.controlHeight - 4
                            labelSize: 11
                            leftPadding: 8
                            rightPadding: 8
                            activeChoice: bottomBar.limitText(backend.speedLimit).toUpperCase() === modelData.val.toUpperCase()
                            text: modelData.label
                            onClicked: {
                                limitField.text = modelData.val
                                backend.setSpeedLimit(modelData.val)
                            }
                            ToolTip.visible: hovered
                            ToolTip.text: modelData.tip
                        }
                    }
                }
            }
            Item { Layout.fillWidth: true }
        }
    }
}
