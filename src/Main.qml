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
    property string completionMessage: ""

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

    function logTime(text) {
        var parts = String(text || "").split(" | ")
        return parts.length > 1 ? parts[0] : ""
    }

    function logName(text) {
        var parts = String(text || "").split(" | ")
        return parts.length > 1 ? parts.slice(1).join(" | ") : String(text || "")
    }

    // Assigning through win[mapName] does not notify QML bindings, so use
    // explicit setters for every selection map.
    function getSelection(mapName) {
        switch (mapName) {
        case "selectedActive": return win.selectedActive
        case "selectedQueue": return win.selectedQueue
        case "selectedHistory": return win.selectedHistory
        default: return win.selectedCompleted
        }
    }

    function setSelection(mapName, map) {
        switch (mapName) {
        case "selectedActive": win.selectedActive = map; break
        case "selectedQueue": win.selectedQueue = map; break
        case "selectedHistory": win.selectedHistory = map; break
        default: win.selectedCompleted = map
        }
    }

    function toggle(mapName, key) {
        if (!key)
            return
        var map = getSelection(mapName)
        if (map[key])
            delete map[key]
        else
            map[key] = true
        setSelection(mapName, map)
    }

    function isSelected(mapName, key) {
        return !!getSelection(mapName)[key]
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
            if (selected && selected[text]) texts.push(text)
        }
        return texts
    }

    function allTexts(list) {
        var texts = []
        for (var i = 0; i < list.length; ++i)
            texts.push(win.keyText(list[i]))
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
        setSelection("selectedActive", pruneSelection(win.selectedActive, backend.active, function (item) { return win.keyActive(item) }))
        setSelection("selectedQueue", pruneSelection(win.selectedQueue, backend.queue, function (item) { return win.keyQueue(item) }))
        setSelection("selectedHistory", pruneSelection(win.selectedHistory, backend.history, function (item) { return win.keyText(item) }))
        setSelection("selectedCompleted", pruneSelection(win.selectedCompleted, backend.completed, function (item) { return win.keyText(item) }))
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
        setSelection(currentMapName(), map)
    }

    function clearSelection() { setSelection(currentMapName(), ({})) }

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

    // aria2 reports the limit in bytes; show the same shorthand users type.
    function limitText(value) {
        var bytes = Number(value || 0)
        if (!(bytes > 0)) return "0"
        if (bytes % 1048576 === 0) return (bytes / 1048576) + "M"
        if (bytes % 1024 === 0) return (bytes / 1024) + "K"
        return String(bytes)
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

    function formatBytes(value) {
        var bytes = Number(value || 0)
        if (bytes <= 0) return "0 B"
        var units = ["B", "KiB", "MiB", "GiB", "TiB"]
        var index = 0
        while (bytes >= 1024 && index < units.length - 1) {
            bytes /= 1024
            ++index
        }
        return (index === 0 ? bytes.toFixed(0) : bytes.toFixed(1)) + " " + units[index]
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

    function taskState(task) {
        var error = String(task.error || "")
        if (error) return qsTr("Error: %1").arg(error)
        var info = String(task.info || "")
        if (info) return info
        var state = String(task.state || "")
        return state ? state.charAt(0).toUpperCase() + state.slice(1) : qsTr("Downloading")
    }

    function taskDetail(task) {
        var parts = []
        if (task.id) parts.push(qsTr("ID: %1").arg(String(task.id)))
        var total = Number(task.total || 0), completed = Number(task.completed || 0)
        if (total > 0) parts.push(formatBytes(completed) + " / " + formatBytes(total))
        parts.push(qsTr("Speed: %1").arg(win.speedText(task)))
        parts.push(qsTr("ETA: %1").arg(win.etaText(task)))
        return parts.join(" · ")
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

    function submitUrl() {
        var value = urlField.text.trim()
        if (value === "")
            return
        backend.add(value)
        urlField.text = ""
    }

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
        urlField.text = ""
        mediaUrlField.text = ""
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
        function onTaskFinished(text) {
            win.completionMessage = text
            completionTimer.restart()
        }
        function onSpeedLimitChanged() {
            // Never overwrite what the user is in the middle of typing.
            if (!limitField.activeFocus)
                limitField.text = win.limitText(backend.speedLimit)
        }
    }

    Connections {
        target: theme
        function onChanged() {
            themeFollowCheck.checked = theme.followOmarchy
        }
    }

    Timer {
        id: completionTimer
        interval: 5000
        onTriggered: win.completionMessage = ""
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
        onActivated: win.submitUrl()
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
        onTriggered: backend.refreshQuietly()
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

                Item {
                    Layout.fillWidth: true
                    implicitHeight: urlField.implicitHeight

                    TextField {
                        id: urlField
                        objectName: "urlField"
                        anchors.fill: parent
                        rightPadding: pasteButton.width + 16
                        placeholderText: qsTr("URL or .torrent file")
                        selectByMouse: true
                        onAccepted: win.submitUrl()
                        Material.roundedScale: Math.min(4, theme.radius)
                    }
                    Button {
                        id: pasteButton
                        objectName: "pasteButton"
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Paste")
                        flat: true
                        padding: 6
                        font.pixelSize: 11
                        onClicked: {
                            urlField.forceActiveFocus()
                            urlField.cursorPosition = urlField.length
                            urlField.paste()
                        }
                        Material.roundedScale: Math.min(4, theme.radius)
                    }
                }
                Button {
                    objectName: "addButton"
                    text: qsTr("Add")
                    onClicked: win.submitUrl()
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "mediaButton"
                    text: qsTr("Media")
                    onClicked: win.openMediaDialog()
                    Material.roundedScale: Math.min(4, theme.radius)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: searchField
                    objectName: "searchField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Filter this list…")
                    selectByMouse: true
                    onTextChanged: win.rebuildViews()
                    Keys.onEscapePressed: text = ""
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "selectAllButton"
                    text: qsTr("Select all")
                    onClicked: win.selectAll()
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "clearSelectionButton"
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
                                objectName: "activePauseSelected"
                                text: qsTr("Pause selected")
                                enabled: win.selectedActiveIds().length > 0
                                onClicked: backend.pauseMany(win.selectedActiveIds())
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Button {
                                objectName: "activeResumeSelected"
                                text: qsTr("Resume selected")
                                enabled: win.selectedActiveIds().length > 0
                                onClicked: backend.resumeMany(win.selectedActiveIds())
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Button {
                                objectName: "activeCancelSelected"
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
                            objectName: "activeList"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.shownActive
                            spacing: 8
                            ScrollBar.vertical: ScrollBar { }

                            delegate: Item {
                                width: ListView.view.width
                                height: 126
                                property bool selected: win.isSelected("selectedActive", win.keyActive(modelData))

                                Rectangle {
                                    anchors.fill: parent
                                    color: parent.selected ? "#242430" : "#18181b"
                                    radius: Math.min(6, theme.radius)
                                    border.width: parent.selected ? 1 : 0
                                    border.color: theme.accent
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.toggle("selectedActive", win.keyActive(modelData))
                                }

                                CheckBox {
                                    objectName: "activeRowCheck"
                                    z: 1
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: parent.selected
                                    onClicked: win.toggle("selectedActive", win.keyActive(modelData))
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
                                        Label {
                                            text: modelData.kind === "yt" ? "yt-dlp" : "aria2"
                                            color: theme.accent
                                            font.pixelSize: 11
                                        }
                                        Label {
                                            objectName: "activeProgressLabel"
                                            text: Math.round(Number(modelData.progress || 0)) + "%"
                                            font.pixelSize: 11
                                            color: "#aaa"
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
                                            Layout.fillWidth: true
                                            text: win.taskState(modelData) + " · " + win.taskDetail(modelData)
                                            elide: Text.ElideRight
                                            color: modelData.error ? "#ff8888" : "#aaa"
                                            font.pixelSize: 11
                                        }
                                        Button {
                                            objectName: "activePauseDirect"
                                            text: qsTr("Pause")
                                            onClicked: backend.pause(modelData.id)
                                            Material.roundedScale: Math.min(4, theme.radius)
                                        }
                                        Button {
                                            objectName: "activeResumeDirect"
                                            text: qsTr("Resume")
                                            onClicked: backend.resume(modelData.id)
                                            Material.roundedScale: Math.min(4, theme.radius)
                                        }
                                        Button {
                                            objectName: "activeCancelDirect"
                                            text: qsTr("Cancel")
                                            onClicked: backend.cancel(modelData.id)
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
                                objectName: "queueRetrySelected"
                                text: qsTr("Retry selected")
                                enabled: win.selectedQueueParts().kinds.length > 0
                                onClicked: {
                                    var parts = win.selectedQueueParts()
                                    backend.retryItems(parts.kinds, parts.values)
                                }
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Button {
                                objectName: "queueClearSelected"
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
                            objectName: "queueList"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.shownQueue
                            spacing: 8
                            ScrollBar.vertical: ScrollBar { }

                            delegate: Item {
                                width: ListView.view.width
                                height: 88
                                property bool selected: win.isSelected("selectedQueue", win.keyQueue(modelData))

                                Rectangle {
                                    anchors.fill: parent
                                    color: parent.selected ? "#242430" : "#18181b"
                                    radius: Math.min(6, theme.radius)
                                    border.width: parent.selected ? 1 : 0
                                    border.color: theme.accent
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.toggle("selectedQueue", win.keyQueue(modelData))
                                }

                                CheckBox {
                                    objectName: "queueRowCheck"
                                    z: 1
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: parent.selected
                                    onClicked: win.toggle("selectedQueue", win.keyQueue(modelData))
                                }

                                RowLayout {
                                    z: 1
                                    anchors.fill: parent
                                    anchors.leftMargin: 48
                                    anchors.rightMargin: 12
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            Layout.fillWidth: true
                                            objectName: "queueTitleLabel"
                                            text: win.queueTitle(modelData)
                                            elide: Text.ElideRight
                                            font.bold: true
                                            color: modelData.kind === "error" ? "#ff8888" :
                                                   modelData.kind === "canceled" ? "#888" : theme.accent
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: win.queueDetail(modelData)
                                            elide: Text.ElideRight
                                            color: "#888"
                                            font.pixelSize: 11
                                        }
                                    }
                                    Button {
                                        objectName: "queueRetryDirect"
                                        text: qsTr("Retry")
                                        onClicked: backend.retry(modelData.kind, win.queueValue(modelData))
                                        Material.roundedScale: Math.min(4, theme.radius)
                                    }
                                    Button {
                                        objectName: "queueClearDirect"
                                        text: qsTr("Clear")
                                        onClicked: backend.clearItem(modelData.kind, win.queueValue(modelData))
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
                                objectName: "historyClearSelected"
                                text: qsTr("Clear selected")
                                enabled: win.selectedTexts(backend.history, win.selectedHistory).length > 0
                                onClicked: backend.clearHistory(win.selectedTexts(backend.history, win.selectedHistory))
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Button {
                                objectName: "historyClearAll"
                                text: qsTr("Clear all")
                                enabled: backend.history.length > 0
                                onClicked: backend.clearHistory(win.allTexts(backend.history))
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
                            objectName: "historyList"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.shownHistory
                            spacing: 4
                            ScrollBar.vertical: ScrollBar { }

                            delegate: Item {
                                width: ListView.view.width
                                height: 56
                                property bool selected: win.isSelected("selectedHistory", win.keyText(modelData))

                                Rectangle {
                                    anchors.fill: parent
                                    color: parent.selected ? "#242430" : "#18181b"
                                    radius: Math.min(4, theme.radius)
                                    border.width: parent.selected ? 1 : 0
                                    border.color: theme.accent
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.toggle("selectedHistory", win.keyText(modelData))
                                }

                                RowLayout {
                                    z: 1
                                    anchors.fill: parent
                                    anchors.leftMargin: 6
                                    anchors.rightMargin: 8
                                    spacing: 6
                                    CheckBox {
                                        objectName: "historyRowCheck"
                                        checked: win.isSelected("selectedHistory", win.keyText(modelData))
                                        onClicked: win.toggle("selectedHistory", win.keyText(modelData))
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        objectName: "historyTextLabel"
                                        text: modelData.text || ""
                                        color: win.isSelected("selectedHistory", win.keyText(modelData)) ? "#fff" : "#bbb"
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                    }
                                    Button {
                                        objectName: "historyOpenDirect"
                                        text: qsTr("Open")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: 11
                                        onClicked: backend.openHistory(modelData)
                                        Material.roundedScale: Math.min(4, theme.radius)
                                    }
                                    Button {
                                        objectName: "historyCopyDirect"
                                        text: qsTr("Copy")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: 11
                                        onClicked: backend.copyHistory(modelData)
                                        Material.roundedScale: Math.min(4, theme.radius)
                                    }
                                    Button {
                                        objectName: "historyClearDirect"
                                        text: qsTr("Clear")
                                        onClicked: backend.clearHistory([win.keyText(modelData)])
                                        Material.roundedScale: Math.min(4, theme.radius)
                                    }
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
                                objectName: "completedClearSelected"
                                text: qsTr("Clear selected")
                                enabled: win.selectedTexts(backend.completed, win.selectedCompleted).length > 0
                                onClicked: backend.clearCompleted(win.selectedTexts(backend.completed, win.selectedCompleted))
                                Material.roundedScale: Math.min(4, theme.radius)
                            }
                            Button {
                                objectName: "completedClearAll"
                                text: qsTr("Clear all")
                                enabled: backend.completed.length > 0
                                onClicked: backend.clearCompleted(win.allTexts(backend.completed))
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
                            objectName: "completedList"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.shownCompleted
                            spacing: 4
                            ScrollBar.vertical: ScrollBar { }

                            delegate: Item {
                                width: ListView.view.width
                                height: 56
                                property bool selected: win.isSelected("selectedCompleted", win.keyText(modelData))

                                Rectangle {
                                    anchors.fill: parent
                                    color: parent.selected ? "#242430" : "#18181b"
                                    radius: Math.min(4, theme.radius)
                                    border.width: parent.selected ? 1 : 0
                                    border.color: theme.accent
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.toggle("selectedCompleted", win.keyText(modelData))
                                }

                                RowLayout {
                                    z: 1
                                    anchors.fill: parent
                                    anchors.leftMargin: 6
                                    anchors.rightMargin: 8
                                    spacing: 6
                                    CheckBox {
                                        objectName: "completedRowCheck"
                                        checked: win.isSelected("selectedCompleted", win.keyText(modelData))
                                        onClicked: win.toggle("selectedCompleted", win.keyText(modelData))
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Label {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            objectName: "completedTextLabel"
                                            text: win.logName(modelData.text)
                                            color: win.isSelected("selectedCompleted", win.keyText(modelData)) ? "#fff" : "#bbb"
                                            font.family: "monospace"
                                            font.pixelSize: 12
                                            font.bold: true
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            objectName: "completedTimeLabel"
                                            text: win.logTime(modelData.text)
                                            visible: text !== ""
                                            color: "#777"
                                            font.family: "monospace"
                                            font.pixelSize: 10
                                        }
                                    }
                                    Button {
                                        objectName: "completedOpenDirect"
                                        text: qsTr("Open")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: 11
                                        onClicked: backend.openCompleted(modelData)
                                        Material.roundedScale: Math.min(4, theme.radius)
                                    }
                                    Button {
                                        objectName: "completedRevealDirect"
                                        text: qsTr("Show")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: 11
                                        onClicked: backend.revealCompleted(modelData)
                                        Material.roundedScale: Math.min(4, theme.radius)
                                    }
                                    Button {
                                        objectName: "completedCopyDirect"
                                        text: qsTr("Copy")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: 11
                                        onClicked: backend.copyCompleted(modelData)
                                        Material.roundedScale: Math.min(4, theme.radius)
                                    }
                                    Button {
                                        objectName: "completedClearDirect"
                                        text: qsTr("Clear")
                                        onClicked: backend.clearCompleted([win.keyText(modelData)])
                                        Material.roundedScale: Math.min(4, theme.radius)
                                    }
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

            RowLayout {
                objectName: "bottomBar"
                Layout.fillWidth: true
                spacing: 8

                Label { text: qsTr("Speed limit") }
                TextField {
                    id: limitField
                    objectName: "limitField"
                    implicitWidth: 90
                    // Assign once instead of binding so live refreshes cannot
                    // replace the value while it is being edited.
                    Component.onCompleted: text = win.limitText(backend.speedLimit)
                    placeholderText: "2M"
                    selectByMouse: true
                    onAccepted: backend.setSpeedLimit(text)
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "applyLimitButton"
                    text: qsTr("Apply")
                    onClicked: backend.setSpeedLimit(limitField.text)
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "presetLimitUnlimited"
                    text: "∞"
                    flat: true
                    padding: 6
                    font.pixelSize: 11
                    onClicked: backend.setSpeedLimit("0")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Unlimited")
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "presetLimit1M"
                    text: "1M"
                    flat: true
                    padding: 6
                    font.pixelSize: 11
                    onClicked: backend.setSpeedLimit("1M")
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "presetLimit2M"
                    text: "2M"
                    flat: true
                    padding: 6
                    font.pixelSize: 11
                    onClicked: backend.setSpeedLimit("2M")
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "presetLimit5M"
                    text: "5M"
                    flat: true
                    padding: 6
                    font.pixelSize: 11
                    onClicked: backend.setSpeedLimit("5M")
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "refreshButton"
                    text: qsTr("Refresh")
                    onClicked: backend.refresh()
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                BusyIndicator { running: backend.busy; visible: backend.busy }
                Label {
                    objectName: "statusLabel"
                    Layout.fillWidth: true
                    text: win.completionMessage
                          ? qsTr("Completed: %1").arg(win.logName(win.completionMessage))
                          : backend.status
                    elide: Text.ElideRight
                    color: win.completionMessage ? "#7ee787" : theme.accent
                }
                CheckBox {
                    id: themeFollowCheck
                    objectName: "themeFollowCheck"
                    text: qsTr("Follow Omarchy")
                    checked: theme.followOmarchy
                    onClicked: theme.followOmarchy = !theme.followOmarchy
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Use Omarchy's accent and rounding instead of the default theme")
                    Material.roundedScale: Math.min(4, theme.radius)
                }
                Button {
                    objectName: "helpButton"
                    text: "?"
                    flat: true
                    padding: 6
                    onClicked: win.helpVisible = !win.helpVisible
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Keyboard shortcuts (?)")
                    Material.roundedScale: Math.min(4, theme.radius)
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
                width: Math.min(640, parent.width - 48)
                height: Math.min(540, parent.height - 48)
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
                            objectName: "fetchFormatsButton"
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
                        objectName: "videoCombo"
                        Layout.fillWidth: true
                        model: videoFormats
                        textRole: "label"
                        valueRole: "id"
                        displayText: currentIndex >= 0 ? currentText : qsTr("Best available")
                        popup.width: Math.max(width, 680)
                        Material.roundedScale: Math.min(4, theme.radius)
                    }
                    Label {
                        objectName: "videoFormatMeta"
                        Layout.fillWidth: true
                        visible: videoCombo.currentIndex >= 0
                        text: videoCombo.currentIndex >= 0 ? win.formatMeta(videoFormats[videoCombo.currentIndex]) : ""
                        wrapMode: Text.WordWrap
                        color: "#888"
                        font.pixelSize: 11
                    }
                    Label { text: qsTr("Audio format") }
                    ComboBox {
                        id: audioCombo
                        objectName: "audioCombo"
                        Layout.fillWidth: true
                        model: audioFormats
                        textRole: "label"
                        valueRole: "id"
                        displayText: currentIndex >= 0 ? currentText : qsTr("Best available")
                        popup.width: Math.max(width, 680)
                        Material.roundedScale: Math.min(4, theme.radius)
                    }
                    Label {
                        objectName: "audioFormatMeta"
                        Layout.fillWidth: true
                        visible: audioCombo.currentIndex >= 0
                        text: audioCombo.currentIndex >= 0 ? win.formatMeta(audioFormats[audioCombo.currentIndex]) : ""
                        wrapMode: Text.WordWrap
                        color: "#888"
                        font.pixelSize: 11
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
                            objectName: "startMediaButton"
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
