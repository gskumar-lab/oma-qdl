import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// App header bar: wordmark, live active/waiting pills, dependency & settings buttons,
// hairline divider, and actionable dependency/update banner.
ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 8

    signal openDepsRequested()
    signal openSettingsRequested()

    function fs(base) { return Math.max(9, Math.round(base * theme.textSize / 14)) }

    RowLayout {
        Layout.fillWidth: true
        implicitHeight: 36
        spacing: 10

        Rectangle {
            width: 12
            height: 12
            radius: Math.min(3, theme.radius)
            color: theme.accent
        }
        Label {
            text: "Simple Download Manager"
            color: theme.foreground
            font.pixelSize: root.fs(17)
            font.bold: true
            font.letterSpacing: 0.8
        }
        Rectangle {
            implicitHeight: 22
            implicitWidth: activePillLabel.implicitWidth + 14
            radius: Math.min(11, theme.radius + 5)
            color: backend.active.length > 0
                   ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14)
                   : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)
            border.width: 1
            border.color: backend.active.length > 0
                          ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.35)
                          : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.10)

            Label {
                id: activePillLabel
                anchors.centerIn: parent
                text: qsTr("%n active", "", backend.active.length)
                color: backend.active.length > 0 ? theme.accent : theme.muted
                font.pixelSize: root.fs(11)
                font.bold: backend.active.length > 0
            }
        }
        Rectangle {
            implicitHeight: 22
            implicitWidth: waitingPillLabel.implicitWidth + 14
            radius: Math.min(11, theme.radius + 5)
            color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)
            border.width: 1
            border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.10)

            Label {
                id: waitingPillLabel
                anchors.centerIn: parent
                text: qsTr("%n waiting", "", backend.queue.length)
                color: theme.muted
                font.pixelSize: root.fs(11)
            }
        }
        Rectangle {
            objectName: "offlinePill"
            visible: !backend.online
            implicitHeight: 22
            implicitWidth: offlinePillLabel.implicitWidth + 14
            radius: Math.min(11, theme.radius + 5)
            color: Qt.rgba(0.96, 0.65, 0.14, 0.15)
            border.width: 1
            border.color: Qt.rgba(0.96, 0.65, 0.14, 0.45)

            Label {
                id: offlinePillLabel
                anchors.centerIn: parent
                text: qsTr("Offline")
                color: "#f5a623"
                font.pixelSize: root.fs(11)
                font.bold: true
            }
            ToolTip.visible: offlineHover.hovered
            ToolTip.text: qsTr("No network connection detected — downloads will resume when back online")
            HoverHandler { id: offlineHover }
        }
        Label {
            text: backend.status
            color: theme.muted
            font.pixelSize: root.fs(11)
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
            Layout.minimumWidth: 0
        }
        QdlQuietButton {
            id: depsButton
            objectName: "depsButton"
            implicitHeight: 26
            labelSize: 11
            leftPadding: 10
            rightPadding: 12
            text: backend.installingDependencies
                  ? qsTr("Installing deps…")
                  : (backend.missingRequiredCount > 0
                     ? qsTr("Deps: %1 missing").arg(backend.missingRequiredCount)
                     : (backend.outdatedCount > 0
                        ? qsTr("Deps: %1 outdated").arg(backend.outdatedCount)
                        : (backend.missingOptionalCount > 0
                           ? qsTr("Deps: OK (%1 opt)").arg(backend.missingOptionalCount)
                           : qsTr("Deps: OK"))))
            onClicked: root.openDepsRequested()
            ToolTip.visible: hovered
            ToolTip.text: backend.missingRequiredCount > 0
                          ? qsTr("Required runtime dependencies are missing. Click to verify and install.")
                          : (backend.outdatedCount > 0
                             ? qsTr("One or more dependencies are out of date. Click to update.")
                             : qsTr("Verify or install runtime dependencies"))
            Rectangle {
                objectName: "depsButtonDot"
                visible: backend.missingRequiredCount > 0 || backend.outdatedCount > 0 || backend.missingOptionalCount > 0
                width: 7
                height: 7
                radius: 3.5
                color: backend.missingRequiredCount > 0 ? "#ff5f6d" : "#f5a623"
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 3
                anchors.rightMargin: 3
            }
        }
        QdlQuietButton {
            id: settingsButton
            objectName: "settingsButton"
            implicitHeight: 26
            labelSize: 11
            leftPadding: 10
            rightPadding: 12
            text: qsTr("Settings")
            onClicked: root.openSettingsRequested()
            ToolTip.visible: hovered
            ToolTip.text: backend.updateAvailable
                          ? qsTr("Update available (v%1). Click to open Settings.").arg(backend.latestVersion)
                          : qsTr("Download and engine settings (Ctrl+,)")
            Rectangle {
                objectName: "settingsUpdateDot"
                visible: backend.updateAvailable || backend.updateInstalled
                width: 7
                height: 7
                radius: 3.5
                color: "#5ad27a"
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 3
                anchors.rightMargin: 3
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
    }

    Rectangle {
        id: dependencyBanner
        objectName: "dependencyBanner"
        visible: backend.missingRequiredCount > 0 || backend.outdatedCount > 0
        Layout.fillWidth: true
        implicitHeight: depBannerRow.implicitHeight + 16
        radius: Math.min(6, theme.radius)
        color: backend.missingRequiredCount > 0
               ? Qt.rgba(1.0, 0.37, 0.43, 0.12)
               : Qt.rgba(0.96, 0.65, 0.14, 0.12)
        border.width: 1
        border.color: backend.missingRequiredCount > 0
                      ? Qt.rgba(1.0, 0.37, 0.43, 0.35)
                      : Qt.rgba(0.96, 0.65, 0.14, 0.35)

        RowLayout {
            id: depBannerRow
            anchors.fill: parent
            anchors.margins: 8
            spacing: 8

            Label {
                Layout.fillWidth: true
                text: backend.missingRequiredCount > 0
                      ? qsTr("%n required runtime dependency missing — downloads or media tools may fail until installed.",
                             "", backend.missingRequiredCount)
                      : qsTr("yt-dlp is out of date — update to the latest GitHub release for reliable media downloads.")
                color: theme.foreground
                font.pixelSize: root.fs(12)
                elide: Text.ElideRight
            }
            QdlQuietButton {
                objectName: "bannerVerifyDepsButton"
                implicitHeight: 26
                labelSize: 11
                text: qsTr("Verify")
                enabled: !backend.installingDependencies
                onClicked: root.openDepsRequested()
            }
            QdlPrimaryButton {
                objectName: "bannerInstallDepsButton"
                implicitHeight: 26
                labelSize: 11
                text: backend.installingDependencies
                      ? qsTr("Installing…")
                      : (backend.missingRequiredCount > 0 ? qsTr("Install missing") : qsTr("Update yt-dlp"))
                enabled: !backend.installingDependencies
                onClicked: backend.missingRequiredCount > 0
                           ? backend.installMissingDependencies()
                           : backend.updateYtDlp()
            }
        }
    }
}
