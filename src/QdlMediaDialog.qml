import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Media options (yt-dlp formats, subtitles, chapters, folder) modal overlay.
Rectangle {
    id: root
    property color panelColor: theme.panel
    property color foregroundColor: theme.foreground
    property color mutedColor: theme.muted
    property color accentColor: theme.accent
    property color dangerColor: theme.red

    property bool formatsBusy: false
    property var videoFormats: []
    property var audioFormats: []
    property string mediaError: ""
    readonly property bool typing: mediaUrlField.activeFocus || dirField.activeFocus

    signal closeRequested()
    signal mediaStarted()

    function fs(base) { return Math.max(9, Math.round(base * theme.textSize / 14)) }

    function formatBytes(value) {
        var bytes = Number(value)
        if (!bytes || bytes <= 0) return ""
        var units = ["B", "KiB", "MiB", "GiB", "TiB"]
        var index = 0
        while (bytes >= 1024 && index < units.length - 1) {
            bytes /= 1024
            index++
        }
        return (index === 0 ? Math.round(bytes) : bytes.toFixed(1)) + " " + units[index]
    }

    function formatMeta(item) {
        var parts = []
        var size = Number(item.size || 0)
        if (item.kind === "audio") {
            var channels = Number(item.channels || 0)
            var abr = Number(item.abr || 0)
            var tbr = Number(item.tbr || 0)
            if (channels > 0) parts.push(channels + " ch")
            if (abr > 0) parts.push(Math.round(abr) + " kbps")
            else if (tbr > 0) parts.push(Math.round(tbr) + " kbps")
            if (size > 0) parts.push(formatBytes(size))
            if (item.language) parts.push(String(item.language))
        } else {
            var fps = Number(item.fps || 0)
            if (fps > 0) parts.push(Math.round(fps) + " fps")
            if (size > 0) parts.push(formatBytes(size))
        }
        if (item.is_default) parts.push(qsTr("default"))
        return parts.join(" · ")
    }

    function resetForOpen(initialUrl, defaultDir) {
        mediaUrlField.text = initialUrl
        videoFormats = []
        audioFormats = []
        mediaError = ""
        formatsBusy = false
        playlistBox.checked = false
        subsBox.checked = false
        chaptersBox.checked = false
        descriptionBox.checked = false
        dirField.text = defaultDir
        videoCombo.currentIndex = -1
        audioCombo.currentIndex = -1
        Qt.callLater(function () { mediaUrlField.forceActiveFocus() })
    }

    function setFolderPath(path) {
        dirField.text = path
    }

    function applyFormats(all) {
        formatsBusy = false
        var videos = [], audios = []
        for (var i = 0; i < all.length; ++i) {
            if (all[i].kind === "video") videos.push(all[i])
            else if (all[i].kind === "audio") audios.push(all[i])
        }
        videoFormats = videos
        audioFormats = audios
        videoCombo.currentIndex = -1
        audioCombo.currentIndex = -1
    }

    function setFormatsFailed(message) {
        formatsBusy = false
        videoFormats = []
        audioFormats = []
        mediaError = message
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
        mediaUrlField.text = ""
        root.mediaStarted()
    }

    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.55)

    MouseArea {
        anchors.fill: parent
        onClicked: root.closeRequested()
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(640, parent.width - 48)
        height: Math.min(620, parent.height - 48)
        color: root.panelColor
        radius: Math.min(8, theme.radius)
        border.width: 1
        border.color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g,
                              root.foregroundColor.b, 0.12)
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 8

            Label {
                text: qsTr("Add media")
                font.pixelSize: root.fs(20)
                font.bold: true
                color: root.accentColor
            }

            Flickable {
                id: mediaScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: mediaOptions.height
                clip: true
                ScrollBar.vertical: ScrollBar {
                    policy: mediaScroll.contentHeight > mediaScroll.height
                            ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                }

                ColumnLayout {
                    id: mediaOptions
                    width: mediaScroll.width
                    height: implicitHeight
                    spacing: 8

                    Item { Layout.fillWidth: true; implicitHeight: 8 }

                    QdlField {
                        id: mediaUrlField
                        objectName: "mediaUrlField"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Media URL")
                        selectByMouse: true
                        onAccepted: root.fetchMediaFormats()
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        CheckBox {
                            id: playlistBox
                            text: qsTr("Playlist")
                            onCheckedChanged: {
                                if (!root.formatsBusy) {
                                    root.videoFormats = []
                                    root.audioFormats = []
                                }
                            }
                        }
                        QdlQuietButton {
                            objectName: "fetchFormatsButton"
                            text: qsTr("Fetch formats")
                            onClicked: root.fetchMediaFormats()
                        }
                        BusyIndicator {
                            running: root.formatsBusy
                            visible: root.formatsBusy
                        }
                        Item { Layout.fillWidth: true }
                    }
                    Label { text: qsTr("Video format") }
                    QdlCombo {
                        id: videoCombo
                        objectName: "videoCombo"
                        Layout.fillWidth: true
                        model: root.videoFormats
                        textRole: "label"
                        valueRole: "id"
                        displayText: currentIndex >= 0 ? currentText : qsTr("Best available")
                        popup.width: Math.max(width, 680)
                    }
                    Label {
                        objectName: "videoFormatMeta"
                        Layout.fillWidth: true
                        visible: videoCombo.currentIndex >= 0
                        text: videoCombo.currentIndex >= 0 ? root.formatMeta(root.videoFormats[videoCombo.currentIndex]) : ""
                        wrapMode: Text.WordWrap
                        color: root.mutedColor
                        font.pixelSize: root.fs(11)
                    }
                    Label { text: qsTr("Audio format") }
                    QdlCombo {
                        id: audioCombo
                        objectName: "audioCombo"
                        Layout.fillWidth: true
                        model: root.audioFormats
                        textRole: "label"
                        valueRole: "id"
                        displayText: currentIndex >= 0 ? currentText : qsTr("Best available")
                        popup.width: Math.max(width, 680)
                    }
                    Label {
                        objectName: "audioFormatMeta"
                        Layout.fillWidth: true
                        visible: audioCombo.currentIndex >= 0
                        text: audioCombo.currentIndex >= 0 ? root.formatMeta(root.audioFormats[audioCombo.currentIndex]) : ""
                        wrapMode: Text.WordWrap
                        color: root.mutedColor
                        font.pixelSize: root.fs(11)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        CheckBox {
                            id: subsBox
                            text: qsTr("Subtitles")
                        }
                        CheckBox {
                            id: chaptersBox
                            text: qsTr("Chapters")
                        }
                        CheckBox {
                            id: descriptionBox
                            text: qsTr("Description")
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                QdlField {
                    id: dirField
                    Layout.fillWidth: true
                    text: "~/Downloads"
                    placeholderText: qsTr("Save folder")
                    selectByMouse: true
                }
                QdlQuietButton {
                    objectName: "browseMediaDirButton"
                    text: qsTr("Browse")
                    onClicked: backend.chooseFolder("media", dirField.text)
                }
            }
            Label {
                Layout.fillWidth: true
                text: root.mediaError
                visible: root.mediaError !== ""
                wrapMode: Text.WordWrap
                color: root.dangerColor
            }
            RowLayout {
                Layout.fillWidth: true
                QdlQuietButton {
                    text: qsTr("Cancel")
                    onClicked: root.closeRequested()
                }
                Item { Layout.fillWidth: true }
                QdlPrimaryButton {
                    objectName: "startMediaButton"
                    text: qsTr("Start")
                    onClicked: root.startMedia()
                }
            }
        }
    }
}
