import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Download, engine, help, troubleshooting logs, and app update settings modal.
Rectangle {
    id: root
    objectName: "settingsDialog"
    property color panelColor: theme.panel
    property color foregroundColor: theme.foreground
    property color mutedColor: theme.muted
    property color accentColor: theme.accent
    property string backendScriptPath: ""
    readonly property bool typing: settingsDirField.activeFocus || settingsProxyField.activeFocus

    signal closeRequested()
    signal extensionHelpRequested()

    function fs(base) { return Math.max(9, Math.round(base * theme.textSize / 14)) }

    function loadFromBackend(tabIndex) {
        settingsDirField.text = backend.defaultDownloadDir
        var concurrentOpts = [1, 2, 3, 4, 5, 6, 8, 10]
        var cIdx = concurrentOpts.indexOf(backend.maxConcurrentDownloads)
        settingsConcurrentCombo.currentIndex = cIdx >= 0 ? cIdx : 2
        var browserOpts = ["none", "firefox", "chrome", "chromium", "brave", "edge"]
        var bIdx = browserOpts.indexOf(backend.cookiesBrowser)
        settingsCookiesCombo.currentIndex = bIdx >= 0 ? bIdx : 0
        settingsProxyField.text = backend.proxyUrl
        if (tabIndex !== undefined)
            settingsTabs.setCurrentIndex(tabIndex)
        else
            settingsTabs.setCurrentIndex(0)
    }

    function setFolderPath(path) {
        settingsDirField.text = path
    }

    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.55)

    MouseArea {
        anchors.fill: parent
        onClicked: root.closeRequested()
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(620, parent.width - 32)
        height: Math.min(540, parent.height - 32)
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
                    text: qsTr("Settings")
                    font.pixelSize: root.fs(20)
                    font.bold: true
                    color: root.accentColor
                }
                TabBar {
                    id: settingsTabs
                    objectName: "settingsTabs"
                    Layout.fillWidth: true
                    implicitHeight: 44
                    background: Rectangle { color: "transparent" }
                    QdlTabButton { text: qsTr("General") }
                    QdlTabButton { objectName: "settingsHelpTab"; text: qsTr("Help") }
                    QdlTabButton { objectName: "settingsLogsTab"; text: qsTr("Logs") }
                }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: settingsTabs.currentIndex

                // Tab 0: General & Engine Settings
                ColumnLayout {
                    spacing: 12

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        rowSpacing: 10
                        columnSpacing: 12

                        Label {
                            text: qsTr("Default download folder")
                            font.pixelSize: root.fs(14)
                            color: root.foregroundColor
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            QdlField {
                                id: settingsDirField
                                objectName: "settingsDirField"
                                Layout.fillWidth: true
                                placeholderText: "~/Downloads"
                                selectByMouse: true
                            }
                            QdlQuietButton {
                                objectName: "browseSettingsDirButton"
                                implicitHeight: 32
                                labelSize: 12
                                text: qsTr("Browse")
                                onClicked: backend.chooseFolder("settings", settingsDirField.text)
                            }
                        }

                        Label {
                            text: qsTr("Max concurrent downloads")
                            font.pixelSize: root.fs(14)
                            color: root.foregroundColor
                        }
                        QdlCombo {
                            id: settingsConcurrentCombo
                            objectName: "settingsConcurrentCombo"
                            Layout.fillWidth: true
                            model: ["1", "2", "3", "4", "5", "6", "8", "10"]
                        }

                        Label {
                            text: qsTr("yt-dlp browser cookies")
                            font.pixelSize: root.fs(14)
                            color: root.foregroundColor
                        }
                        QdlCombo {
                            id: settingsCookiesCombo
                            objectName: "settingsCookiesCombo"
                            Layout.fillWidth: true
                            textRole: "label"
                            model: [
                                { value: "none", label: qsTr("None") },
                                { value: "firefox", label: "Firefox" },
                                { value: "chrome", label: "Chrome" },
                                { value: "chromium", label: "Chromium" },
                                { value: "brave", label: "Brave" },
                                { value: "edge", label: "Edge" }
                            ]
                        }

                        Label {
                            text: qsTr("Proxy URL")
                            font.pixelSize: root.fs(14)
                            color: root.foregroundColor
                        }
                        QdlField {
                            id: settingsProxyField
                            objectName: "settingsProxyField"
                            Layout.fillWidth: true
                            placeholderText: qsTr("http://127.0.0.1:8080 or socks5://127.0.0.1:1080")
                            selectByMouse: true
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        visible: settingsProxyField.text.trim().length > 0 && !backend.isValidProxyUrl(settingsProxyField.text)
                        wrapMode: Text.WordWrap
                        font.pixelSize: root.fs(12)
                        color: "#ff5f6d"
                        text: qsTr("Enter a valid proxy URL with port, e.g. http://127.0.0.1:8080 or socks5://127.0.0.1:1080.")
                    }

                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: root.fs(12)
                        lineHeight: 1.3
                        color: root.mutedColor
                        text: qsTr("Concurrency, proxy, and download speed limit apply immediately to aria2c and new yt-dlp jobs.")
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                                       root.foregroundColor.b, 0.08)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Label {
                                text: qsTr("App version: v%1").arg(backend.appVersion)
                                font.pixelSize: root.fs(13)
                                font.bold: true
                                color: root.foregroundColor
                            }
                            Label {
                                Layout.fillWidth: true
                                visible: backend.updateStatus !== ""
                                text: backend.updateStatus
                                font.pixelSize: root.fs(12)
                                color: backend.updateAvailable || backend.updateInstalled ? "#5ad27a" : root.mutedColor
                                elide: Text.ElideRight
                            }
                        }
                        QdlQuietButton {
                            objectName: "checkUpdatesButton"
                            implicitHeight: 30
                            labelSize: 12
                            text: backend.checkingUpdate ? qsTr("Checking…") : qsTr("Check for updates")
                            enabled: !backend.checkingUpdate && !backend.updatingApp
                            onClicked: backend.checkForUpdates(false)
                        }
                        QdlPrimaryButton {
                            objectName: "applyUpdateButton"
                            visible: backend.updateAvailable && !backend.updateInstalled
                            implicitHeight: 30
                            labelSize: 12
                            text: backend.updatingApp ? qsTr("Updating…") : qsTr("Update")
                            enabled: !backend.updatingApp
                            onClicked: backend.applyAppUpdate()
                        }
                        QdlPrimaryButton {
                            objectName: "restartAppButton"
                            visible: backend.updateInstalled
                            implicitHeight: 30
                            labelSize: 12
                            text: qsTr("Restart")
                            onClicked: backend.restartApp()
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // Tab 1: Help & Shortcuts
                ColumnLayout {
                    spacing: 10

                    Label {
                        text: qsTr("Shortcuts")
                        font.pixelSize: root.fs(16)
                        font.bold: true
                        color: root.foregroundColor
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: root.fs(13)
                        lineHeight: 1.35
                        color: root.foregroundColor
                        text: qsTr("Space — add the URL above\n"
                                   + "Ctrl+L — focus the URL field\n"
                                   + "Ctrl+M — media options\n"
                                   + "Ctrl+, — settings\n"
                                   + "Ctrl+Plus / Ctrl+Minus / Ctrl+0 — text size\n"
                                   + "/ — filter the current list\n"
                                   + "Ctrl+1/2/3/4 — switch tabs\n"
                                   + "Q — quit\n"
                                   + "? — open help in settings\n"
                                   + "Tip: Drag & drop URLs, .torrent, or .txt files anywhere")
                    }

                    Item { Layout.fillHeight: true }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Backend: %1").arg(root.backendScriptPath)
                            font.pixelSize: root.fs(12)
                            color: root.mutedColor
                            elide: Text.ElideRight
                        }
                        QdlQuietButton {
                            objectName: "helpExtensionButton"
                            implicitHeight: 30
                            labelSize: 12
                            text: qsTr("Browser extension")
                            onClicked: root.extensionHelpRequested()
                        }
                    }
                }

                // Tab 2: Troubleshooting Logs
                ColumnLayout {
                    spacing: 8

                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Log file: %1").arg(backend.logFilePath)
                        font.pixelSize: root.fs(12)
                        color: root.mutedColor
                        elide: Text.ElideMiddle
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Math.min(6, theme.radius)
                        color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                                       root.foregroundColor.b, 0.04)
                        border.width: 1
                        border.color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                                              root.foregroundColor.b, 0.10)

                        ScrollView {
                            id: logScroll
                            anchors.fill: parent
                            anchors.margins: 8
                            clip: true

                            TextArea {
                                objectName: "troubleshootingLogArea"
                                width: logScroll.availableWidth
                                readOnly: true
                                selectByMouse: true
                                wrapMode: TextEdit.Wrap
                                background: null
                                color: root.foregroundColor
                                font.family: "monospace"
                                font.pixelSize: root.fs(12)
                                text: backend.troubleshootingLog || qsTr("No log entries yet.")
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        QdlQuietButton {
                            objectName: "copyLogsButton"
                            implicitHeight: 30
                            labelSize: 12
                            text: qsTr("Copy logs")
                            enabled: backend.troubleshootingLog !== ""
                            onClicked: backend.copyText(backend.troubleshootingLog)
                        }
                        QdlQuietButton {
                            objectName: "openLogFolderButton"
                            implicitHeight: 30
                            labelSize: 12
                            text: qsTr("Open folder")
                            onClicked: backend.openLogFolder()
                        }
                        Item { Layout.fillWidth: true }
                        QdlQuietButton {
                            objectName: "clearLogsButton"
                            danger: true
                            implicitHeight: 30
                            labelSize: 12
                            text: qsTr("Clear logs")
                            enabled: backend.troubleshootingLog !== ""
                            onClicked: backend.clearTroubleshootingLog()
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                QdlQuietButton {
                    objectName: "resetSettingsButton"
                    visible: settingsTabs.currentIndex === 0
                    text: qsTr("Reset defaults")
                    onClicked: {
                        backend.resetSettings()
                        root.loadFromBackend(0)
                    }
                }
                Item { Layout.fillWidth: true }
                QdlQuietButton {
                    objectName: "cancelSettingsButton"
                    text: settingsTabs.currentIndex === 0 ? qsTr("Cancel") : qsTr("Close")
                    onClicked: root.closeRequested()
                }
                QdlPrimaryButton {
                    objectName: "saveSettingsButton"
                    visible: settingsTabs.currentIndex === 0
                    enabled: settingsProxyField.text.trim().length === 0 || backend.isValidProxyUrl(settingsProxyField.text)
                    text: qsTr("Save")
                    onClicked: {
                        var concurrentOpts = [1, 2, 3, 4, 5, 6, 8, 10]
                        var cIdx = settingsConcurrentCombo.currentIndex
                        backend.defaultDownloadDir = settingsDirField.text
                        backend.maxConcurrentDownloads = (cIdx >= 0 && cIdx < concurrentOpts.length) ? concurrentOpts[cIdx] : 3
                        var browserItem = settingsCookiesCombo.model[settingsCookiesCombo.currentIndex]
                        backend.cookiesBrowser = browserItem ? browserItem.value : "none"
                        backend.proxyUrl = settingsProxyField.text
                        root.closeRequested()
                    }
                }
            }
        }
    }
}
