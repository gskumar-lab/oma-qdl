import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Dependencies status, verification, and installer modal overlay.
Rectangle {
    id: root
    objectName: "depsDialog"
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
        width: Math.min(660, parent.width - 32)
        height: Math.min(560, parent.height - 32)
        color: root.panelColor
        radius: Math.min(8, theme.radius)
        border.width: 1
        border.color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                              root.foregroundColor.b, 0.12)
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: qsTr("Dependencies")
                    font.pixelSize: root.fs(20)
                    font.bold: true
                    color: root.accentColor
                }
                Item { Layout.fillWidth: true }
                Label {
                    objectName: "depsSummaryLabel"
                    font.pixelSize: root.fs(12)
                    font.bold: true
                    color: backend.missingRequiredCount > 0
                           ? "#ff5f6d"
                           : ((backend.outdatedCount > 0 || backend.missingOptionalCount > 0) ? "#f5a623" : "#5ad27a")
                    text: backend.missingRequiredCount > 0
                          ? qsTr("%n required missing", "", backend.missingRequiredCount)
                          : (backend.outdatedCount > 0
                             ? qsTr("%n dependency out of date", "", backend.outdatedCount)
                             : (backend.missingOptionalCount > 0
                                ? qsTr("Required OK (%1 optional missing)").arg(backend.missingOptionalCount)
                                : qsTr("All dependencies ready")))
                }
            }

            ListView {
                objectName: "depsListView"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                model: backend.dependencies
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: depRow.implicitHeight + 14
                    radius: Math.min(6, theme.radius)
                    color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                                   root.foregroundColor.b, 0.04)
                    border.width: 1
                    border.color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                                          root.foregroundColor.b, 0.08)

                    RowLayout {
                        id: depRow
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 10

                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: modelData.installed
                                   ? (modelData.outdated ? "#f5a623" : "#5ad27a")
                                   : (modelData.required ? "#ff5f6d" : "#f5a623")
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                spacing: 8
                                Label {
                                    text: modelData.name
                                    font.pixelSize: root.fs(14)
                                    font.bold: true
                                    color: root.foregroundColor
                                }
                                Label {
                                    text: modelData.required ? qsTr("Required") : qsTr("Optional")
                                    font.pixelSize: root.fs(11)
                                    font.bold: modelData.required
                                    color: modelData.required ? root.accentColor : root.mutedColor
                                }
                                Label {
                                    visible: !!modelData.version
                                    text: modelData.version || ""
                                    font.pixelSize: root.fs(11)
                                    color: modelData.outdated ? "#f5a623" : root.mutedColor
                                }
                            }
                            Label {
                                Layout.fillWidth: true
                                text: modelData.installed && modelData.path
                                      ? "%1 — %2".arg(modelData.role).arg(modelData.path)
                                      : modelData.role
                                font.pixelSize: root.fs(12)
                                color: root.mutedColor
                                elide: Text.ElideMiddle
                            }
                        }
                        Label {
                            text: modelData.installed
                                  ? (modelData.outdated
                                     ? (modelData.latestVersion
                                        ? qsTr("Outdated (→ %1)").arg(modelData.latestVersion)
                                        : qsTr("Outdated"))
                                     : qsTr("Installed"))
                                  : qsTr("Missing")
                            font.pixelSize: root.fs(12)
                            font.bold: true
                            color: modelData.installed
                                   ? (modelData.outdated ? "#f5a623" : "#5ad27a")
                                   : (modelData.required ? "#ff5f6d" : "#f5a623")
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    QdlQuietButton {
                        objectName: "copyDepsCmdButton"
                        implicitHeight: 30
                        labelSize: 12
                        leftPadding: 10
                        rightPadding: 10
                        text: qsTr("Copy command")
                        onClicked: backend.copyText(backend.dependencyInstallCommand)
                        ToolTip.visible: hovered
                        ToolTip.text: backend.dependencyInstallCommand
                    }
                    QdlQuietButton {
                        objectName: "updateYtDlpButton"
                        implicitHeight: 30
                        labelSize: 12
                        leftPadding: 10
                        rightPadding: 10
                        activeChoice: backend.outdatedCount > 0
                        text: qsTr("Update yt-dlp")
                        enabled: !backend.installingDependencies
                        onClicked: backend.updateYtDlp()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Install or update the latest yt-dlp release from GitHub")
                    }
                    Item { Layout.fillWidth: true }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Item { Layout.fillWidth: true }
                    QdlQuietButton {
                        objectName: "verifyDepsButton"
                        text: qsTr("Verify")
                        enabled: !backend.installingDependencies
                        onClicked: backend.verifyDependencies()
                    }
                    QdlPrimaryButton {
                        objectName: "installDepsButton"
                        text: backend.installingDependencies ? qsTr("Installing…") : qsTr("Install Missing")
                        enabled: !backend.installingDependencies &&
                                 (backend.missingRequiredCount > 0 || backend.missingOptionalCount > 0)
                        onClicked: backend.installMissingDependencies()
                    }
                    QdlQuietButton {
                        objectName: "closeDepsButton"
                        text: qsTr("Close")
                        onClicked: root.closeRequested()
                    }
                }
            }
        }
    }
}
