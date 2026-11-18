import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 900
    height: 640
    minimumWidth: 660
    minimumHeight: 480
    visible: true
    title: qsTr("oma-qdl — Downloads")
    color: "#0e0e10"

    Material.theme: Material.Dark
    Material.accent: theme.accent
    Material.roundedScale: theme.radius

    property bool helpVisible: false
    property bool mediaDialogVisible: false
    property bool formatsBusy: false
    property var videoFormats: []
    property var audioFormats: []
    property string mediaError: ""

    function openMediaDialog() {
        mediaUrlField.text = urlField.text
        videoFormats = []
        audioFormats = []
        mediaError = ""
        formatsBusy = false
        playlistBox.checked = false
        subsBox.checked = false
        chaptersBox.checked = false
        descriptionBox.checked = false
        dirField.text = "~/Downloads"
        videoCombo.currentIndex = -1
        audioCombo.currentIndex = -1
        win.helpVisible = false
        mediaDialogVisible = true
    }

    function applyFormats(all) {
        var videos = [], audios = []
        for (var i = 0; i < all.length; ++i) {
            if (all[i].kind === "video") videos.push(all[i])
            else if (all[i].kind === "audio") audios.push(all[i])
        }
        videoFormats = videos
        audioFormats = audios
    }

    function fetchMediaFormats() {
        if (mediaUrlField.text.trim() === "") {
            mediaError = qsTr("Enter a URL first")
            return
        }
        mediaError = ""
        formatsBusy = true
        backend.fetchFormats(mediaUrlField.text.trim(), playlistBox.checked)
    }

    Connections {
        target: backend
        function onFormatsReady(formats) {
            formatsBusy = false
            win.applyFormats(formats)
        }
        function onFormatsFailed(message) {
            formatsBusy = false
            videoFormats = []
            audioFormats = []
            mediaError = message
        }
    }

    function startMedia() {
        if (mediaUrlField.text.trim() === "") {
            mediaError = qsTr("Enter a URL first")
            return
        }
        var video = videoCombo.currentIndex >= 0 ? videoCombo.currentValue : ""
        var audio = audioCombo.currentIndex >= 0 ? audioCombo.currentValue : ""
        backend.addMediaOptions(mediaUrlField.text.trim(), playlistBox.checked,
                                video, audio, subsBox.checked, chaptersBox.checked,
                                descriptionBox.checked, dirField.text.trim())
        mediaDialogVisible = false
    }

    Shortcut {
        sequence: "?"
        context: Qt.ApplicationShortcut
        enabled: !mediaDialogVisible
        onActivated: win.helpVisible = !win.helpVisible
    }
    Shortcut {
        sequence: "Ctrl+M"
        context: Qt.ApplicationShortcut
        onActivated: win.openMediaDialog()
    }
    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        enabled: win.helpVisible
        onActivated: win.helpVisible = false
    }
    Shortcut {
        sequence: "Q"
        context: Qt.ApplicationShortcut
        onActivated: Qt.quit()
    }
    Shortcut {
        sequence: "Ctrl+R"
        context: Qt.ApplicationShortcut
        onActivated: backend.refresh()
    }
    Shortcut {
        sequence: "Ctrl+L"
        context: Qt.ApplicationShortcut
        onActivated: urlField.forceActiveFocus()
    }
    Shortcut {
        sequence: "Space"
        context: Qt.ApplicationShortcut
        enabled: !urlField.activeFocus && !win.helpVisible
        onActivated: backend.add(urlField.text)
    }
    Shortcut {
        sequence: "Ctrl+1"
        context: Qt.ApplicationShortcut
        onActivated: tabs.setCurrentIndex(0)
    }
    Shortcut {
        sequence: "Ctrl+2"
        context: Qt.ApplicationShortcut
        onActivated: tabs.setCurrentIndex(1)
    }
    Shortcut {
        sequence: "Ctrl+3"
        context: Qt.ApplicationShortcut
        onActivated: tabs.setCurrentIndex(2)
    }

    // Downloads can be added from the terminal too, so keep the window live.
    Timer {
        interval: 2500
        running: !win.helpVisible
        repeat: true
        onTriggered: { if (!backend.busy) backend.refresh() }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: urlField
                    Layout.fillWidth: true
                    placeholderText: qsTr("URL or .torrent file")
                    selectByMouse: true
                    onAccepted: backend.add(text)
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    text: qsTr("Add")
                    onClicked: backend.add(urlField.text)
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    text: qsTr("Media")
                    onClicked: win.openMediaDialog()
                    Material.roundedScale: Math.min(4, theme.radius)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Label { text: qsTr("Speed limit") }
                TextField {
                    id: limitField
                    implicitWidth: 90
                    text: backend.speedLimit
                    placeholderText: "2M"
                    onAccepted: backend.setSpeedLimit(text)
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    text: qsTr("Apply")
                    onClicked: backend.setSpeedLimit(limitField.text)
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    text: qsTr("Refresh")
                    onClicked: backend.refresh()
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                BusyIndicator { running: backend.busy; visible: backend.busy }
                Label {
                    Layout.fillWidth: true
                    text: backend.status
                    elide: Text.ElideRight
                    color: theme.accent
                }
                Label { text: "?" }
            }

            TabBar {
                id: tabs
                Layout.fillWidth: true
                Material.roundedScale: Math.min(4, theme.radius)

                TabButton { text: qsTr("%n active", "", backend.active.length) }
                TabButton { text: qsTr("%n waiting", "", backend.queue.length) }
                TabButton { text: qsTr("History") }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: tabs.currentIndex

                ListView {
                    id: activeList
                    clip: true
                    model: backend.active
                    spacing: 8
                    delegate: Item {
                        width: ListView.view.width
                        height: 94

                        Rectangle {
                            anchors.fill: parent
                            color: "#18181b"
                            radius: Math.min(4, theme.radius)
                        }
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 4

                            Label {
                                Layout.fillWidth: true
                                text: model.name || qsTr("Waiting for metadata…")
                                elide: Text.ElideRight
                            }
                            ProgressBar {
                                Layout.fillWidth: true
                                value: (model.progress || 0) / 100
                                Material.accent: theme.accent
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: (model.speed || "0") + "   " + qsTr("ETA") + ": " + (model.eta || "?")
                                    elide: Text.ElideRight
                                }
                                Button {
                                    text: qsTr("Pause")
                                    onClicked: backend.pause(model.id)
                                    Material.roundedScale: Math.min(4, theme.radius)
                                }
                                Button {
                                    text: qsTr("Resume")
                                    onClicked: backend.resume(model.id)
                                    Material.roundedScale: Math.min(4, theme.radius)
                                }
                                Button {
                                    text: qsTr("Cancel")
                                    onClicked: backend.cancel(model.id)
                                    Material.roundedScale: Math.min(4, theme.radius)
                                }
                            }
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: activeList.count === 0
                        text: qsTr("No active downloads")
                        color: "#888"
                    }
                }

                ListView {
                    id: queueList
                    clip: true
                    model: backend.queue
                    spacing: 8
                    delegate: Item {
                        width: ListView.view.width
                        height: 62

                        Rectangle {
                            anchors.fill: parent
                            color: "#18181b"
                            radius: Math.min(4, theme.radius)
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Label {
                                    Layout.fillWidth: true
                                    text: model.label || qsTr("Unknown task")
                                    elide: Text.ElideRight
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: model.detail || ""
                                    elide: Text.ElideRight
                                    color: "#888"
                                }
                            }
                            Button {
                                text: qsTr("Retry")
                                onClicked: backend.retry(model.kind, model.job || model.detail)
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Button {
                                text: qsTr("Clear")
                                onClicked: backend.clearItem(model.kind, model.job || model.detail)
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: queueList.count === 0
                        text: qsTr("Nothing waiting")
                        color: "#888"
                    }
                }

                ListView {
                    id: historyList
                    clip: true
                    model: backend.history
                    spacing: 4
                    delegate: Item {
                        width: ListView.view.width
                        height: 36
                        Label {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: model.text || ""
                            color: "#bbb"
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: historyList.count === 0
                        text: qsTr("No history yet")
                        color: "#888"
                    }
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: mediaDialogVisible
            color: "#cc000000"
            MouseArea {
                anchors.fill: parent
                onClicked: mediaDialogVisible = false
            }
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(560, parent.width - 48)
                height: 470
                color: "#18181b"
                radius: Math.min(8, theme.radius)
                border.color: theme.accent

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 8

                    Label {
                        text: qsTr("Add media")
                        font.pixelSize: 20
                        color: theme.accent
                    }
                    TextField {
                        id: mediaUrlField
                        objectName: "mediaUrlField"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Media URL")
                        selectByMouse: true
                        Material.roundedScale: Math.min(4, theme.radius)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        CheckBox {
                            id: playlistBox
                            text: qsTr("Playlist")
                            Material.roundedScale: Math.min(4, theme.radius)
                        }
                        Button {
                            text: qsTr("Fetch formats")
                            onClicked: win.fetchMediaFormats()
                            Material.roundedScale: Math.min(4, theme.radius)
                        }
                        BusyIndicator {
                            running: win.formatsBusy
                            visible: win.formatsBusy
                        }
                        Item { Layout.fillWidth: true }
                    }
                    Label { text: qsTr("Video format") }
                    ComboBox {
                        id: videoCombo
                        Layout.fillWidth: true
                        model: videoFormats
                        textRole: "label"
                        valueRole: "id"
                        displayText: currentIndex >= 0 ? currentText : qsTr("Best available")
                        Material.roundedScale: Math.min(4, theme.radius)
                    }
                    Label { text: qsTr("Audio format") }
                    ComboBox {
                        id: audioCombo
                        Layout.fillWidth: true
                        model: audioFormats
                        textRole: "label"
                        valueRole: "id"
                        displayText: currentIndex >= 0 ? currentText : qsTr("Best available")
                        Material.roundedScale: Math.min(4, theme.radius)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        CheckBox {
                            id: subsBox
                            text: qsTr("Subtitles")
                            Material.roundedScale: Math.min(4, theme.radius)
                        }
                        CheckBox {
                            id: chaptersBox
                            text: qsTr("Chapters")
                            Material.roundedScale: Math.min(4, theme.radius)
                        }
                        CheckBox {
                            id: descriptionBox
                            text: qsTr("Description")
                            Material.roundedScale: Math.min(4, theme.radius)
                        }
                    }
                    TextField {
                        id: dirField
                        Layout.fillWidth: true
                        text: "~/Downloads"
                        placeholderText: qsTr("Save folder")
                        selectByMouse: true
                        Material.roundedScale: Math.min(4, theme.radius)
                    }
                    Label {
                        Layout.fillWidth: true
                        text: mediaError
                        visible: mediaError !== ""
                        wrapMode: Text.WordWrap
                        color: "#ff6666"
                    }
                    Item { Layout.fillHeight: true }
                    RowLayout {
                        Layout.fillWidth: true
                        Button {
                            text: qsTr("Cancel")
                            onClicked: mediaDialogVisible = false
                            Material.roundedScale: Math.min(4, theme.radius)
                        }
                        Item { Layout.fillWidth: true }
                        Button {
                            text: qsTr("Start")
                            onClicked: win.startMedia()
                            Material.roundedScale: Math.min(4, theme.radius)
                        }
                    }
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: win.helpVisible
            color: "#cc000000"
            MouseArea {
                anchors.fill: parent
                onClicked: win.helpVisible = false
            }
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(480, parent.width - 48)
                height: 300
                color: "#18181b"
                radius: Math.min(8, theme.radius)
                border.color: theme.accent
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 8
                    Label {
                        text: qsTr("Shortcuts")
                        font.pixelSize: 20
                        color: theme.accent
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: qsTr("Space — add the URL above\n"
                                   + "Ctrl+L — focus the URL field\n"
                                   + "Ctrl+M — media options\n"
                                   + "Ctrl+R — refresh\n"
                                   + "Ctrl+1/2/3 — switch tabs\n"
                                   + "Q — quit\n"
                                   + "? — toggle this help")
                    }
                    Item { Layout.fillHeight: true }
                    Label {
                        text: qsTr("Backend: %1").arg(backend.scriptPath)
                        font.pixelSize: 11
                        color: "#888"
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
