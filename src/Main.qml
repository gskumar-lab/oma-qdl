import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 960
    height: 680
    minimumWidth: 720
    minimumHeight: 520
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

    property var selectedActive: ({})
    property var selectedQueue: ({})
    property var selectedHistory: ({})
    property var selectedCompleted: ({})
    property var shownActive: []
    property var shownQueue: []
    property var shownHistory: []
    property var shownCompleted: []

    function keyActive(item) { return String(item.id || "") }
    function keyQueue(item) { return String(item.kind || "") + "|" + String(item.job || item.detail || "") }
    function keyText(item) { return String(item.text || "") }

    function toggle(mapName, key) {
        if (!key)
            return
        var map = win[mapName]
        if (map[key])
            delete map[key]
        else
            map[key] = true
        win[mapName] = map
    }

    function selectedKeys(map) {
        var keys = []
        for (var key in map)
            if (map[key]) keys.push(key)
        return keys
    }

    function selectedActiveIds() {
        var ids = []
        for (var i = 0; i < backend.active.length; ++i) {
            var item = backend.active[i]
            if (win.selectedActive[win.keyActive(item)]) ids.push(String(item.id || ""))
        }
        return ids
    }

    function selectedQueueParts() {
        var kinds = [], values = []
        for (var i = 0; i < backend.queue.length; ++i) {
            var item = backend.queue[i]
            if (!win.selectedQueue[win.keyQueue(item)]) continue
            kinds.push(String(item.kind || ""))
            values.push(String(item.job || item.detail || ""))
        }
        return { kinds: kinds, values: values }
    }

    function selectedTexts(list, selected) {
        var texts = []
        for (var i = 0; i < list.length; ++i) {
            var text = win.keyText(list[i])
            if (selected[text]) texts.push(text)
        }
        return texts
    }

    function pruneSelection(selected, list, keyFn) {
        var valid = {}
        for (var i = 0; i < list.length; ++i) {
            var key = keyFn(list[i])
            if (selected[key]) valid[key] = true
        }
        return valid
    }

    function syncAfterRefresh() {
        selectedActive = pruneSelection(selectedActive, backend.active, function (item) { return win.keyActive(item) })
        selectedQueue = pruneSelection(selectedQueue, backend.queue, function (item) { return win.keyQueue(item) })
        selectedHistory = pruneSelection(selectedHistory, backend.history, function (item) { return win.keyText(item) })
        selectedCompleted = pruneSelection(selectedCompleted, backend.completed, function (item) { return win.keyText(item) })
        rebuildViews()
    }

    // A small fzf-like subsequence match: with no query the original order is
    // kept, and with a query the earliest, most contiguous matches rank first.
    function fuzzyScore(text, query) {
        if (!query)
            return 0
        var haystack = String(text).toLowerCase()
        var needle = query.toLowerCase()
        var score = 0, position = 0, previous = -2
        for (var i = 0; i < needle.length; ++i) {
            var found = haystack.indexOf(needle.charAt(i), position)
            if (found === -1)
                return -1
            score += found === previous + 1 ? 5 : 1
            if (found === 0 || " /-_|[".indexOf(haystack.charAt(found - 1)) !== -1)
                score += 3
            score -= Math.min(found - position, 5)
            previous = found
            position = found + 1
        }
        return score - haystack.length / 100
    }

    function filtered(list, query, textFn) {
        var result = []
        for (var i = 0; i < list.length; ++i) {
            var score = fuzzyScore(textFn(list[i]), query)
            if (score >= 0)
                result.push({ item: list[i], score: score, index: i })
        }
        result.sort(function (a, b) { return b.score - a.score || a.index - b.index })
        return result.map(function (entry) { return entry.item })
    }

    function rebuildViews() {
        var query = searchField.text.trim().toLowerCase()
        shownActive = filtered(backend.active, query, function (item) { return JSON.stringify(item) })
        shownQueue = filtered(backend.queue, query, function (item) {
            return win.queueTitle(item) + " " + win.queueDetail(item) + " " + String(item.kind || "")
        })
        shownHistory = filtered(backend.history, query, function (item) { return win.keyText(item) })
        shownCompleted = filtered(backend.completed, query, function (item) { return win.keyText(item) })
    }

    function currentList() {
        switch (tabs.currentIndex) {
        case 0: return backend.active
        case 1: return backend.queue
        case 2: return backend.history
        default: return backend.completed
        }
    }

    function currentMapName() {
        switch (tabs.currentIndex) {
        case 0: return "selectedActive"
        case 1: return "selectedQueue"
        case 2: return "selectedHistory"
        default: return "selectedCompleted"
        }
    }

    function currentShownList() {
        switch (tabs.currentIndex) {
        case 0: return win.shownActive
        case 1: return win.shownQueue
        case 2: return win.shownHistory
        default: return win.shownCompleted
        }
    }

    function currentKeyFn() {
        switch (tabs.currentIndex) {
        case 0: return function (item) { return win.keyActive(item) }
        case 1: return function (item) { return win.keyQueue(item) }
        case 2: return function (item) { return win.keyText(item) }
        default: return function (item) { return win.keyText(item) }
        }
    }

    function selectAll() {
        var map = {}, list = currentShownList(), keyFn = currentKeyFn()
        for (var i = 0; i < list.length; ++i) {
            var key = keyFn(list[i])
            if (key) map[key] = true
        }
        win[currentMapName()] = map
    }

    function clearSelection() { win[currentMapName()] = ({}) }

    function speedText(task) {
        var speed = task.speed
        if (typeof speed === "number") {
            var bytes = speed * 1024
            if (bytes >= 1048576) return (bytes / 1048576).toFixed(1) + " MB/s"
            if (bytes >= 1024) return (bytes / 1024).toFixed(1) + " KB/s"
            return bytes.toFixed(0) + " B/s"
        }
        return speed || "N/A"
    }

    function etaText(task) {
        var eta = task.eta
        if (typeof eta === "number") {
            if (eta <= 0) return "0s"
            if (eta < 60) return Math.round(eta) + "s"
            if (eta < 3600) return Math.floor(eta / 60) + "m " + Math.round(eta % 60) + "s"
            return Math.floor(eta / 3600) + "h " + Math.floor((eta % 3600) / 60) + "m"
        }
        return eta || "?"
    }

    function queueTitle(item) {
        var name = item.label || qsTr("Unknown task")
        switch (item.kind) {
        case "ytjob": return qsTr("[YTDLP-FAIL] %1").arg(name)
        case "aria2": return qsTr("[PAUSED] %1").arg(name)
        case "error": return qsTr("[ERROR] %1").arg(name)
        case "canceled": return qsTr("[CANCELED] %1").arg(name)
        default: return name
        }
    }

    function queueDetail(item) {
        if (item.kind === "ytjob") return qsTr("Failed media job: %1").arg(item.job || item.detail || "")
        if (item.kind === "canceled") return qsTr("Canceled URL: %1").arg(item.detail || "")
        return qsTr("ID: %1").arg(item.detail || item.id || "")
    }

    function queueValue(item) { return String(item.job || item.detail || "") }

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

    Connections {
        target: backend
        function onActiveChanged() { win.syncAfterRefresh() }
        function onQueueChanged() { win.syncAfterRefresh() }
        function onHistoryChanged() { win.syncAfterRefresh() }
        function onCompletedChanged() { win.syncAfterRefresh() }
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

    Component.onCompleted: win.syncAfterRefresh()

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
        sequence: "/"
        context: Qt.ApplicationShortcut
        enabled: !mediaDialogVisible && !win.helpVisible
        onActivated: searchField.forceActiveFocus()
    }
    Shortcut {
        sequence: "Space"
        context: Qt.ApplicationShortcut
        enabled: !urlField.activeFocus && !searchField.activeFocus && !win.helpVisible && !mediaDialogVisible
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
    Shortcut {
        sequence: "Ctrl+4"
        context: Qt.ApplicationShortcut
        onActivated: tabs.setCurrentIndex(3)
    }

    // Downloads can be added from the terminal too, so keep the window live.
    Timer {
        interval: 2500
        running: !win.helpVisible && !mediaDialogVisible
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
            spacing: 10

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

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: searchField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Filter this list…")
                    selectByMouse: true
                    onTextChanged: win.rebuildViews()
                    Keys.onEscapePressed: text = ""
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    text: qsTr("Select all")
                    onClicked: win.selectAll()
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    text: qsTr("Clear selection")
                    onClicked: win.clearSelection()
                    enabled: win.selectedKeys(win[currentMapName()]).length > 0
                    Material.roundedScale: Math.min(4, theme.radius)
                }
            }

            TabBar {
                id: tabs
                objectName: "tabs"
                Layout.fillWidth: true
                Material.roundedScale: Math.min(4, theme.radius)

                TabButton { text: qsTr("%n active", "", backend.active.length) }
                TabButton { text: qsTr("%n waiting", "", backend.queue.length) }
                TabButton { text: qsTr("History (%1)").arg(backend.history.length) }
                TabButton { text: qsTr("Completed (%1)").arg(backend.completed.length) }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: tabs.currentIndex

                // Active downloads
                Item {
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Button {
                                text: qsTr("Pause selected")
                                enabled: win.selectedActiveIds().length > 0
                                onClicked: backend.pauseMany(win.selectedActiveIds())
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Button {
                                text: qsTr("Resume selected")
                                enabled: win.selectedActiveIds().length > 0
                                onClicked: backend.resumeMany(win.selectedActiveIds())
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Button {
                                text: qsTr("Cancel selected")
                                enabled: win.selectedActiveIds().length > 0
                                onClicked: backend.cancelMany(win.selectedActiveIds())
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                text: qsTr("%1 selected").arg(win.selectedActiveIds().length)
                                color: "#888"
                            }
                        }

                        ListView {
                            id: activeList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.shownActive
                            spacing: 8
                            ScrollBar.vertical: ScrollBar { }

                            delegate: Item {
                                width: ListView.view.width
                                height: 116

                                Rectangle {
                                    anchors.fill: parent
                                    color: "#18181b"
                                    radius: Math.min(6, theme.radius)
                                }

                                CheckBox {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: !!win.selectedActive[win.keyActive(model)]
                                    onClicked: win.toggle("selectedActive", win.keyActive(model))
                                }

                                ColumnLayout {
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
                                            text: model.name || qsTr("Waiting for metadata…")
                                            elide: Text.ElideRight
                                            font.bold: true
                                        }
                                        Label {
                                            text: model.kind === "yt" ? "yt-dlp" : "aria2"
                                            color: theme.accent
                                            font.pixelSize: 11
                                        }
                                        Label {
                                            text: String(Math.round(model.progress || 0)) + "%"
                                            font.pixelSize: 11
                                            color: "#aaa"
                                        }
                                    }

                                    ProgressBar {
                                        Layout.fillWidth: true
                                        value: Math.min(1, Math.max(0, (model.progress || 0) / 100))
                                        Material.accent: theme.accent
                                        Behavior on value { NumberAnimation { duration: 200 } }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("ID: %1 · Speed: %2 · ETA: %3")
                                                  .arg(String(model.id || ""))
                                                  .arg(win.speedText(model))
                                                  .arg(win.etaText(model))
                                            elide: Text.ElideRight
                                            color: "#aaa"
                                            font.pixelSize: 11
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
                    }
                }

                // Incomplete queue
                Item {
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Button {
                                text: qsTr("Retry selected")
                                enabled: win.selectedQueueParts().kinds.length > 0
                                onClicked: {
                                    var parts = win.selectedQueueParts()
                                    backend.retryItems(parts.kinds, parts.values)
                                }
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Button {
                                text: qsTr("Clear selected")
                                enabled: win.selectedQueueParts().kinds.length > 0
                                onClicked: {
                                    var parts = win.selectedQueueParts()
                                    backend.clearItems(parts.kinds, parts.values)
                                }
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                text: qsTr("%1 selected").arg(win.selectedQueueParts().kinds.length)
                                color: "#888"
                            }
                        }

                        ListView {
                            id: queueList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.shownQueue
                            spacing: 8
                            ScrollBar.vertical: ScrollBar { }

                            delegate: Item {
                                width: ListView.view.width
                                height: 84

                                Rectangle {
                                    anchors.fill: parent
                                    color: "#18181b"
                                    radius: Math.min(6, theme.radius)
                                }

                                CheckBox {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: !!win.selectedQueue[win.keyQueue(model)]
                                    onClicked: win.toggle("selectedQueue", win.keyQueue(model))
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 48
                                    anchors.rightMargin: 12
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            Layout.fillWidth: true
                                            text: win.queueTitle(model)
                                            elide: Text.ElideRight
                                            font.bold: true
                                            color: model.kind === "error" ? "#ff8888" :
                                                   model.kind === "canceled" ? "#888" : theme.accent
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: win.queueDetail(model)
                                            elide: Text.ElideRight
                                            color: "#888"
                                            font.pixelSize: 11
                                        }
                                    }
                                    Button {
                                        text: qsTr("Retry")
                                        onClicked: backend.retry(model.kind, win.queueValue(model))
                                        Material.roundedScale: Math.min(4, theme.radius)
                                    }
                                    Button {
                                        text: qsTr("Clear")
                                        onClicked: backend.clearItem(model.kind, win.queueValue(model))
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
                    }
                }

                // History
                Item {
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            Button {
                                text: qsTr("Clear selected")
                                enabled: win.selectedTexts(backend.history, win.selectedHistory).length > 0
                                onClicked: backend.clearHistory(win.selectedTexts(backend.history, win.selectedHistory))
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                text: qsTr("%1 selected").arg(win.selectedTexts(backend.history, win.selectedHistory).length)
                                color: "#888"
                            }
                        }

                        ListView {
                            id: historyList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.shownHistory
                            spacing: 4
                            ScrollBar.vertical: ScrollBar { }

                            delegate: Item {
                                width: ListView.view.width
                                height: 52

                                Rectangle {
                                    anchors.fill: parent
                                    color: "#18181b"
                                    radius: Math.min(4, theme.radius)
                                }
                                CheckBox {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: !!win.selectedHistory[win.keyText(model)]
                                    onClicked: win.toggle("selectedHistory", win.keyText(model))
                                }
                                Label {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 48
                                    anchors.right: clearHistoryButton.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    text: model.text || ""
                                    color: "#bbb"
                                    font.family: "monospace"
                                    font.pixelSize: 12
                                }
                                Button {
                                    id: clearHistoryButton
                                    anchors.right: parent.right
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("Clear")
                                    onClicked: backend.clearHistory([win.keyText(model)])
                                    Material.roundedScale: Math.min(4, theme.radius)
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

                // Completed
                Item {
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            Button {
                                text: qsTr("Clear selected")
                                enabled: win.selectedTexts(backend.completed, win.selectedCompleted).length > 0
                                onClicked: backend.clearCompleted(win.selectedTexts(backend.completed, win.selectedCompleted))
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                text: qsTr("%1 selected").arg(win.selectedTexts(backend.completed, win.selectedCompleted).length)
                                color: "#888"
                            }
                        }

                        ListView {
                            id: completedList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.shownCompleted
                            spacing: 4
                            ScrollBar.vertical: ScrollBar { }

                            delegate: Item {
                                width: ListView.view.width
                                height: 52

                                Rectangle {
                                    anchors.fill: parent
                                    color: "#18181b"
                                    radius: Math.min(4, theme.radius)
                                }
                                CheckBox {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: !!win.selectedCompleted[win.keyText(model)]
                                    onClicked: win.toggle("selectedCompleted", win.keyText(model))
                                }
                                Label {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 48
                                    anchors.right: clearCompletedButton.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    text: model.text || ""
                                    color: "#bbb"
                                    font.family: "monospace"
                                    font.pixelSize: 12
                                }
                                Button {
                                    id: clearCompletedButton
                                    anchors.right: parent.right
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("Clear")
                                    onClicked: backend.clearCompleted([win.keyText(model)])
                                    Material.roundedScale: Math.min(4, theme.radius)
                                }
                            }

                            Label {
                                anchors.centerIn: parent
                                visible: completedList.count === 0
                                text: qsTr("No completed downloads")
                                color: "#888"
                            }
                        }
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
                width: Math.min(500, parent.width - 48)
                height: 350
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
                                   + "/ — filter the current list\n"
                                   + "Ctrl+1/2/3/4 — switch tabs\n"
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
