import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Dialogs
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 960
    height: 680
    minimumWidth: 720
    minimumHeight: 520
    visible: true
    title: qsTr("Simple Download Manager — Downloads")
    color: theme.background

    Material.theme: Material.Dark
    Material.accent: theme.accent
    Material.primary: theme.accent
    Material.foreground: theme.foreground
    Material.background: theme.panel

    readonly property color accentColor: theme.accent
    readonly property color foregroundColor: theme.foreground
    readonly property color mutedColor: theme.muted
    readonly property color panelColor: theme.panel
    readonly property color backgroundColor: theme.background
    readonly property color deepColor: theme.darkerBackground
    readonly property color successColor: theme.green
    readonly property color dangerColor: theme.red
    readonly property color warningColor: theme.yellow
    readonly property color infoColor: theme.blue
    readonly property real textScale: theme.textSize / 14

    // Scale every explicit size from the original 14px baseline so the text
    // setting affects labels, dense rows, fields, and dialogs consistently.
    font.pixelSize: fs(14)

    property bool helpVisible: false
    property bool mediaDialogVisible: false
    property bool depsDialogVisible: false
    property bool formatsBusy: false
    property var videoFormats: []
    property var audioFormats: []
    property string mediaError: ""
    property string completionMessage: ""

    property var selectedActive: ({})
    // Bindings cannot reliably track map keys read through helper functions,
    // so the state-aware action buttons depend on this scalar mirror instead.
    property int selectedActiveCount: 0
    property var selectedQueue: ({})
    // Scalar mirror for the queue toolbar's state-aware Resume action.
    property int selectedQueueResumeCount: 0
    property var selectedHistory: ({})
    property var selectedCompleted: ({})
    property var shownActive: []
    property var shownQueue: []
    property var shownHistory: []
    property var shownCompleted: []

    // Single-key shortcuts must never steal characters while the user is
    // typing a URL, a folder, a speed, or a filter.
    function typing() {
        return urlField.activeFocus || searchField.activeFocus || limitField.activeFocus
                || mediaUrlField.activeFocus || dirField.activeFocus
    }

    function fs(size) { return Math.max(9, Math.round(size * textScale)) }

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
        case "selectedActive":
            win.selectedActive = map
            win.selectedActiveCount = Object.keys(map).length
            break
        case "selectedQueue":
            win.selectedQueue = map
            win.selectedQueueResumeCount = win.selectedQueueResumeIds().length
            break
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

    // Actions only receive the selected tasks for which they make sense: a
    // paused task is resumed, a running task is paused, and finished or failed
    // tasks are never sent another control action.
    function selectedActiveIds(action) {
        var ids = []
        for (var i = 0; i < backend.active.length; ++i) {
            var item = backend.active[i]
            if (!win.selectedActive[win.keyActive(item)]) continue
            var paused = win.taskIsPaused(item)
            var done = win.taskIsDone(item)
            if (action === "pause" && (paused || done)) continue
            if (action === "resume" && !paused) continue
            if (action === "cancel" && done) continue
            ids.push(String(item.id || ""))
        }
        return ids
    }

    function selectedQueueResumeIds() {
        var ids = []
        for (var i = 0; i < backend.queue.length; ++i) {
            var item = backend.queue[i]
            if (win.selectedQueue[win.keyQueue(item)] && item.kind === "aria2")
                ids.push(String(item.detail || item.id || ""))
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
                return -Infinity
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
            // A poor subsequence match can score below zero; only an
            // impossible match is not finite.
            if (isFinite(score))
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

        // `info` is a free-form detail from the script and often stays at its
        // generic "Downloading" value. The explicit task state must win so a
        // paused or queued task is not mislabeled as downloading.
        var state = String(task.state || "").toLowerCase()
        switch (state) {
        case "paused": return qsTr("Paused")
        case "queued":
        case "waiting": return qsTr("Queued")
        case "complete":
        case "completed": return qsTr("Completed")
        case "canceled":
        case "cancelled":
        case "removed": return qsTr("Canceled")
        }

        var info = String(task.info || "")
        if (info && info !== "Downloading") return info
        if (state === "active" || state === "running") return qsTr("Downloading")
        if (info) return info
        if (state) return state.charAt(0).toUpperCase() + state.slice(1)
        return qsTr("Downloading")
    }

    function taskIsPaused(task) {
        var state = String(task.state || "").toLowerCase()
        return state === "paused" || String(task.info || "").toLowerCase() === "paused"
    }

    function taskIsDone(task) {
        var state = String(task.state || "").toLowerCase()
        return state === "complete" || state === "completed" || state === "error"
               || state === "canceled" || state === "cancelled" || state === "removed"
    }

    // Short state shown on each row. Error details stay in the detail line, so
    // the badge remains readable even when the script reports a long message.
    function taskStatus(task) {
        var text = taskState(task)
        var colon = text.indexOf(":")
        return colon > 0 ? text.slice(0, colon) : text
    }

    function taskStatusColor(task) {
        var state = String(task.state || "").toLowerCase()
        if (task.error || state === "error") return win.dangerColor
        if (win.taskIsPaused(task)) return win.warningColor
        if (state === "queued" || state === "waiting") return win.infoColor
        if (win.taskIsDone(task)) return win.mutedColor
        return win.successColor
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
        win.depsDialogVisible = false
        mediaDialogVisible = true
        // The dialog is keyboard-first too: land in the URL field so the user
        // can paste or type immediately without reaching for the mouse.
        Qt.callLater(function () { mediaUrlField.forceActiveFocus() })
    }

    function openDepsDialog() {
        win.helpVisible = false
        win.mediaDialogVisible = false
        backend.verifyDependencies()
        win.depsDialogVisible = true
    }

    function applyFormats(all) {
        var videos = [], audios = []
        for (var i = 0; i < all.length; ++i) {
            if (all[i].kind === "video") videos.push(all[i])
            else if (all[i].kind === "audio") audios.push(all[i])
        }
        videoFormats = videos
        audioFormats = audios
        // Keep the pickers on "Best available". Otherwise the first row would
        // be chosen implicitly, which is not necessarily yt-dlp's best format.
        videoCombo.currentIndex = -1
        audioCombo.currentIndex = -1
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

    FileDialog {
        id: torrentFileDialog
        objectName: "torrentFileDialog"
        title: qsTr("Select a .torrent file")
        nameFilters: [qsTr("Torrent files (*.torrent)"), qsTr("All files (*)")]
        onAccepted: {
            urlField.text = backend.localFilePath(selectedFile)
            urlField.forceActiveFocus()
            urlField.cursorPosition = urlField.length
        }
    }

    Shortcut {
        objectName: "helpShortcut"
        sequence: "?"
        context: Qt.ApplicationShortcut
        enabled: !mediaDialogVisible && !depsDialogVisible && !win.typing()
        onActivated: win.helpVisible = !win.helpVisible
    }
    Shortcut {
        sequence: "Ctrl+M"
        context: Qt.ApplicationShortcut
        onActivated: win.openMediaDialog()
    }
    Shortcut {
        objectName: "escapeShortcut"
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        enabled: win.helpVisible || win.mediaDialogVisible || win.depsDialogVisible
        onActivated: {
            if (win.mediaDialogVisible)
                win.mediaDialogVisible = false
            else if (win.depsDialogVisible)
                win.depsDialogVisible = false
            else
                win.helpVisible = false
        }
    }
    Shortcut {
        objectName: "quitShortcut"
        sequence: "Q"
        context: Qt.ApplicationShortcut
        enabled: !win.typing()
        onActivated: Qt.quit()
    }
    Shortcut {
        sequence: "Ctrl+L"
        context: Qt.ApplicationShortcut
        onActivated: urlField.forceActiveFocus()
    }
    Shortcut {
        objectName: "textSizeIncreaseShortcut"
        sequences: ["Ctrl++", "Ctrl+="]
        context: Qt.ApplicationShortcut
        onActivated: theme.textSize = Math.min(18, theme.textSize + 2)
    }
    Shortcut {
        objectName: "textSizeDecreaseShortcut"
        sequence: "Ctrl+-"
        context: Qt.ApplicationShortcut
        onActivated: theme.textSize = Math.max(12, theme.textSize - 2)
    }
    Shortcut {
        objectName: "filterShortcut"
        sequence: "/"
        context: Qt.ApplicationShortcut
        enabled: !mediaDialogVisible && !win.helpVisible && !win.depsDialogVisible && !win.typing()
        onActivated: searchField.forceActiveFocus()
    }
    Shortcut {
        sequence: "Space"
        context: Qt.ApplicationShortcut
        enabled: !win.helpVisible && !mediaDialogVisible && !win.depsDialogVisible && !win.typing()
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
        running: !win.helpVisible && !mediaDialogVisible && !win.depsDialogVisible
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
            // Overlays are modal: Tab and clicks must not reach the window
            // underneath while one of them is open.
            enabled: !win.mediaDialogVisible && !win.helpVisible && !win.depsDialogVisible

            // Ledger-style app header: small accent mark, wordmark, live counts.
            RowLayout {
                Layout.fillWidth: true
                implicitHeight: 36
                spacing: 12

                Rectangle {
                    width: 12
                    height: 12
                    radius: Math.min(3, theme.radius)
                    color: win.accentColor
                }
                Label {
                    text: "Simple Download Manager"
                    color: win.foregroundColor
                    font.pixelSize: fs(17)
                    font.bold: true
                    font.letterSpacing: 1
                }
                Label {
                    text: qsTr("%n active", "", backend.active.length)
                    color: win.accentColor
                    font.pixelSize: fs(12)
                    font.bold: true
                }
                Label {
                    text: qsTr("%n waiting", "", backend.queue.length)
                    color: win.mutedColor
                    font.pixelSize: fs(12)
                }
                Item { Layout.fillWidth: true }
                Label {
                    text: backend.status
                    color: win.mutedColor
                    font.pixelSize: fs(11)
                    elide: Text.ElideRight
                    Layout.maximumWidth: 260
                }
                QdlQuietButton {
                    id: depsButton
                    objectName: "depsButton"
                    implicitHeight: 26
                    labelSize: 11
                    leftPadding: 10
                    rightPadding: 10
                    text: backend.installingDependencies
                          ? qsTr("Installing deps…")
                          : (backend.missingRequiredCount > 0
                             ? qsTr("Deps: %1 missing").arg(backend.missingRequiredCount)
                             : (backend.missingOptionalCount > 0
                                ? qsTr("Deps: OK (%1 opt)").arg(backend.missingOptionalCount)
                                : qsTr("Deps: OK")))
                    onClicked: win.openDepsDialog()
                    ToolTip.visible: hovered
                    ToolTip.text: backend.missingRequiredCount > 0
                                  ? qsTr("Required runtime dependencies are missing. Click to verify and install.")
                                  : qsTr("Verify or install runtime dependencies")
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Qt.rgba(win.foregroundColor.r, win.foregroundColor.g,
                               win.foregroundColor.b, 0.08)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Item {
                    Layout.fillWidth: true
                    implicitHeight: urlField.implicitHeight

                    QdlField {
                        id: urlField
                        objectName: "urlField"
                        anchors.fill: parent
                        rightPadding: urlFieldButtons.width + 16
                        placeholderText: qsTr("URL or .torrent file")
                        selectByMouse: true
                        onAccepted: win.submitUrl()
                    }
                    Row {
                        id: urlFieldButtons
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        QdlQuietButton {
                            id: browseTorrentButton
                            objectName: "browseTorrentButton"
                            text: "+"
                            implicitHeight: 30
                            leftPadding: 9
                            rightPadding: 9
                            labelSize: 16
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Browse for .torrent file")
                            onClicked: torrentFileDialog.open()
                        }
                        QdlQuietButton {
                            id: pasteButton
                            objectName: "pasteButton"
                            text: qsTr("Paste")
                            implicitHeight: 30
                            leftPadding: 8
                            rightPadding: 8
                            labelSize: 11
                            onClicked: {
                                urlField.forceActiveFocus()
                                urlField.cursorPosition = urlField.length
                                urlField.paste()
                            }
                        }
                    }
                }
                QdlPrimaryButton {
                    objectName: "addButton"
                    text: qsTr("Add")
                    onClicked: win.submitUrl()
                }
                QdlQuietButton {
                    objectName: "mediaButton"
                    text: qsTr("Media")
                    onClicked: win.openMediaDialog()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                QdlField {
                    id: searchField
                    objectName: "searchField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Filter this list…")
                    selectByMouse: true
                    onTextChanged: win.rebuildViews()
                    Keys.onEscapePressed: text = ""
                }
                QdlQuietButton {
                    objectName: "selectAllButton"
                    text: qsTr("Select all")
                    onClicked: win.selectAll()
                }
                QdlQuietButton {
                    objectName: "clearSelectionButton"
                    text: qsTr("Clear selection")
                    onClicked: win.clearSelection()
                    enabled: win.selectedKeys(win[currentMapName()]).length > 0
                }
            }

            TabBar {
                id: tabs
                objectName: "tabs"
                Layout.fillWidth: true
                implicitHeight: 44
                background: Rectangle { color: "transparent" }

                QdlTabButton { text: qsTr("%n active", "", backend.active.length) }
                QdlTabButton { text: qsTr("%n waiting", "", backend.queue.length) }
                QdlTabButton { text: qsTr("History (%1)").arg(backend.history.length) }
                QdlTabButton { text: qsTr("Completed (%1)").arg(backend.completed.length) }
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
                            QdlQuietButton {
                                objectName: "activePauseSelected"
                                text: qsTr("Pause selected")
                                enabled: win.selectedActiveCount > 0 && win.selectedActiveIds("pause").length > 0
                                onClicked: backend.pauseMany(win.selectedActiveIds("pause"))
                            }
                            QdlQuietButton {
                                objectName: "activeResumeSelected"
                                text: qsTr("Resume selected")
                                enabled: win.selectedActiveCount > 0 && win.selectedActiveIds("resume").length > 0
                                onClicked: backend.resumeMany(win.selectedActiveIds("resume"))
                            }
                            QdlQuietButton {
                                objectName: "activeCancelSelected"
                                danger: true
                                text: qsTr("Cancel selected")
                                enabled: win.selectedActiveCount > 0 && win.selectedActiveIds("cancel").length > 0
                                onClicked: backend.cancelMany(win.selectedActiveIds("cancel"))
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                text: qsTr("%1 selected").arg(win.selectedActiveCount)
                                color: win.mutedColor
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
                                    color: parent.selected ? Qt.rgba(win.accentColor.r, win.accentColor.g, win.accentColor.b, 0.13)
                                    : activeRowMouse.containsMouse ? Qt.rgba(win.foregroundColor.r,
                                                                       win.foregroundColor.g,
                                                                       win.foregroundColor.b, 0.04)
                                    : Qt.rgba(1, 1, 1, 0.02)
                                    radius: Math.min(6, theme.radius)
                                    border.width: parent.selected ? 1 : 0
                                    border.color: win.accentColor

                                    Rectangle {
                                        x: 8
                                        y: 8
                                        width: 3
                                        height: parent.height - 16
                                        radius: Math.min(2, theme.radius)
                                        color: win.accentColor
                                        visible: parent.parent.selected
                                    }
                                }

                                MouseArea {
                                    id: activeRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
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
                                        Rectangle {
                                            id: statusChip
                                            implicitWidth: Math.min(150, statusText.implicitWidth + 16)
                                            implicitHeight: fs(20)
                                            color: Qt.rgba(statusText.color.r, statusText.color.g,
                                                           statusText.color.b, 0.12)
                                            border.width: 1
                                            border.color: Qt.rgba(statusText.color.r, statusText.color.g,
                                                                  statusText.color.b, 0.45)
                                            radius: Math.min(3, theme.radius)
                                            Label {
                                                id: statusText
                                                objectName: "activeStatusLabel"
                                                anchors.centerIn: parent
                                                width: Math.min(134, implicitWidth)
                                                text: win.taskStatus(modelData)
                                                color: win.taskStatusColor(modelData)
                                                elide: Text.ElideRight
                                                font.pixelSize: fs(10)
                                                font.bold: true
                                            }
                                        }
                                        Label {
                                            text: modelData.kind === "yt" ? "yt-dlp" : "aria2"
                                            color: theme.accent
                                            font.pixelSize: fs(11)
                                        }
                                        Label {
                                            objectName: "activeProgressLabel"
                                            text: Math.round(Number(modelData.progress || 0)) + "%"
                                            font.pixelSize: fs(11)
                                            color: win.mutedColor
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
                                            objectName: "activeDetailLabel"
                                            Layout.fillWidth: true
                                            text: modelData.error ? win.taskState(modelData) : win.taskDetail(modelData)
                                            elide: Text.ElideRight
                                            color: modelData.error ? "#ff8888" : "#aaa"
                                            font.pixelSize: fs(11)
                                        }
                                        QdlQuietButton {
                                            objectName: "activePauseDirect"
                                            visible: !win.taskIsPaused(modelData) && !win.taskIsDone(modelData)
                                            text: qsTr("Pause")
                                            onClicked: backend.pause(modelData.id)
                                        }
                                        QdlQuietButton {
                                            objectName: "activeResumeDirect"
                                            visible: win.taskIsPaused(modelData)
                                            text: qsTr("Resume")
                                            onClicked: backend.resume(modelData.id)
                                        }
                                        QdlQuietButton {
                                            objectName: "activeCancelDirect"
                                            danger: true
                                            visible: !win.taskIsDone(modelData)
                                            text: qsTr("Cancel")
                                            onClicked: backend.cancel(modelData.id)
                                        }
                                    }
                                }
                            }

                            Label {
                                anchors.centerIn: parent
                                visible: activeList.count === 0
                                text: qsTr("No active downloads")
                                color: win.mutedColor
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
                            QdlQuietButton {
                                objectName: "queueResumeSelected"
                                text: qsTr("Resume selected")
                                enabled: win.selectedQueueResumeCount > 0
                                onClicked: backend.resumeMany(win.selectedQueueResumeIds())
                            }
                            QdlQuietButton {
                                objectName: "queueRetrySelected"
                                text: qsTr("Retry selected")
                                enabled: win.selectedQueueParts().kinds.length > 0
                                onClicked: {
                                    var parts = win.selectedQueueParts()
                                    backend.retryItems(parts.kinds, parts.values)
                                }
                            }
                            QdlQuietButton {
                                objectName: "queueClearSelected"
                                danger: true
                                text: qsTr("Clear selected")
                                enabled: win.selectedQueueParts().kinds.length > 0
                                onClicked: {
                                    var parts = win.selectedQueueParts()
                                    backend.clearItems(parts.kinds, parts.values)
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                text: qsTr("%1 selected").arg(win.selectedQueueParts().kinds.length)
                                color: win.mutedColor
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
                                    color: parent.selected ? Qt.rgba(win.accentColor.r, win.accentColor.g, win.accentColor.b, 0.13)
                                    : queueRowMouse.containsMouse ? Qt.rgba(win.foregroundColor.r,
                                                                       win.foregroundColor.g,
                                                                       win.foregroundColor.b, 0.04)
                                    : Qt.rgba(1, 1, 1, 0.02)
                                    radius: Math.min(6, theme.radius)
                                    border.width: parent.selected ? 1 : 0
                                    border.color: win.accentColor

                                    Rectangle {
                                        x: 8
                                        y: 8
                                        width: 3
                                        height: parent.height - 16
                                        radius: Math.min(2, theme.radius)
                                        color: win.accentColor
                                        visible: parent.parent.selected
                                    }
                                }

                                MouseArea {
                                    id: queueRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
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
                                            color: win.mutedColor
                                            font.pixelSize: fs(11)
                                        }
                                    }
                                    QdlQuietButton {
                                        objectName: "queueResumeDirect"
                                        visible: modelData.kind === "aria2"
                                        text: qsTr("Resume")
                                        onClicked: backend.resume(win.queueValue(modelData))
                                    }
                                    QdlQuietButton {
                                        objectName: "queueRetryDirect"
                                        text: qsTr("Retry")
                                        onClicked: backend.retry(modelData.kind, win.queueValue(modelData))
                                    }
                                    QdlQuietButton {
                                        objectName: "queueClearDirect"
                                        danger: true
                                        text: qsTr("Clear")
                                        onClicked: backend.clearItem(modelData.kind, win.queueValue(modelData))
                                    }
                                }
                            }

                            Label {
                                anchors.centerIn: parent
                                visible: queueList.count === 0
                                text: qsTr("Nothing waiting")
                                color: win.mutedColor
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
                            QdlQuietButton {
                                objectName: "historyClearSelected"
                                danger: true
                                text: qsTr("Clear selected")
                                enabled: win.selectedTexts(backend.history, win.selectedHistory).length > 0
                                onClicked: backend.clearHistory(win.selectedTexts(backend.history, win.selectedHistory))
                            }
                            QdlQuietButton {
                                objectName: "historyClearAll"
                                danger: true
                                text: qsTr("Clear all")
                                enabled: backend.history.length > 0
                                onClicked: backend.clearHistory(win.allTexts(backend.history))
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                text: qsTr("%1 selected").arg(win.selectedTexts(backend.history, win.selectedHistory).length)
                                color: win.mutedColor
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
                                    color: parent.selected ? Qt.rgba(win.accentColor.r, win.accentColor.g, win.accentColor.b, 0.13)
                                    : historyRowMouse.containsMouse ? Qt.rgba(win.foregroundColor.r,
                                                                       win.foregroundColor.g,
                                                                       win.foregroundColor.b, 0.04)
                                    : Qt.rgba(1, 1, 1, 0.02)
                                    radius: Math.min(4, theme.radius)
                                    border.width: parent.selected ? 1 : 0
                                    border.color: win.accentColor

                                    Rectangle {
                                        x: 8
                                        y: 8
                                        width: 3
                                        height: parent.height - 16
                                        radius: Math.min(2, theme.radius)
                                        color: win.accentColor
                                        visible: parent.parent.selected
                                    }
                                }

                                MouseArea {
                                    id: historyRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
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
                                        font.pixelSize: fs(12)
                                    }
                                    QdlQuietButton {
                                        objectName: "historyOpenDirect"
                                        text: qsTr("Open")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: fs(11)
                                        onClicked: backend.openHistory(modelData)
                                    }
                                    QdlQuietButton {
                                        objectName: "historyCopyDirect"
                                        text: qsTr("Copy")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: fs(11)
                                        onClicked: backend.copyHistory(modelData)
                                    }
                                    QdlQuietButton {
                                        objectName: "historyClearDirect"
                                        danger: true
                                        text: qsTr("Clear")
                                        onClicked: backend.clearHistory([win.keyText(modelData)])
                                    }
                                }
                            }

                            Label {
                                anchors.centerIn: parent
                                visible: historyList.count === 0
                                text: qsTr("No history yet")
                                color: win.mutedColor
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
                            QdlQuietButton {
                                objectName: "completedClearSelected"
                                danger: true
                                text: qsTr("Clear selected")
                                enabled: win.selectedTexts(backend.completed, win.selectedCompleted).length > 0
                                onClicked: backend.clearCompleted(win.selectedTexts(backend.completed, win.selectedCompleted))
                            }
                            QdlQuietButton {
                                objectName: "completedClearAll"
                                danger: true
                                text: qsTr("Clear all")
                                enabled: backend.completed.length > 0
                                onClicked: backend.clearCompleted(win.allTexts(backend.completed))
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                text: qsTr("%1 selected").arg(win.selectedTexts(backend.completed, win.selectedCompleted).length)
                                color: win.mutedColor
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
                                    color: parent.selected ? Qt.rgba(win.accentColor.r, win.accentColor.g, win.accentColor.b, 0.13)
                                    : completedRowMouse.containsMouse ? Qt.rgba(win.foregroundColor.r,
                                                                       win.foregroundColor.g,
                                                                       win.foregroundColor.b, 0.04)
                                    : Qt.rgba(1, 1, 1, 0.02)
                                    radius: Math.min(4, theme.radius)
                                    border.width: parent.selected ? 1 : 0
                                    border.color: win.accentColor

                                    Rectangle {
                                        x: 8
                                        y: 8
                                        width: 3
                                        height: parent.height - 16
                                        radius: Math.min(2, theme.radius)
                                        color: win.accentColor
                                        visible: parent.parent.selected
                                    }
                                }

                                MouseArea {
                                    id: completedRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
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
                                            font.pixelSize: fs(12)
                                            font.bold: true
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            objectName: "completedTimeLabel"
                                            text: win.logTime(modelData.text)
                                            visible: text !== ""
                                            color: win.mutedColor
                                            font.family: "monospace"
                                            font.pixelSize: fs(10)
                                        }
                                    }
                                    QdlQuietButton {
                                        objectName: "completedOpenDirect"
                                        text: qsTr("Open")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: fs(11)
                                        onClicked: backend.openCompleted(modelData)
                                    }
                                    QdlQuietButton {
                                        objectName: "completedRevealDirect"
                                        text: qsTr("Show")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: fs(11)
                                        onClicked: backend.revealCompleted(modelData)
                                    }
                                    QdlQuietButton {
                                        objectName: "completedCopyDirect"
                                        text: qsTr("Copy")
                                        flat: true
                                        padding: 6
                                        font.pixelSize: fs(11)
                                        onClicked: backend.copyCompleted(modelData)
                                    }
                                    QdlQuietButton {
                                        objectName: "completedClearDirect"
                                        danger: true
                                        text: qsTr("Clear")
                                        onClicked: backend.clearCompleted([win.keyText(modelData)])
                                    }
                                }
                            }

                            Label {
                                anchors.centerIn: parent
                                visible: completedList.count === 0
                                text: qsTr("No completed downloads")
                                color: win.mutedColor
                            }
                        }
                    }
                }
            }

            // The bottom bar is split by purpose: status and display settings
            // on top, speed controls below. All speed controls stay left-aligned
            // so the custom field and presets read as one compact row.
            Rectangle {
                id: bottomBar
                objectName: "bottomBar"
                readonly property int controlHeight: Math.max(32, fs(26))
                Layout.fillWidth: true
                implicitHeight: bottomBarLayout.implicitHeight + 20
                radius: Math.min(6, theme.radius)
                color: win.deepColor
                border.width: 1
                border.color: Qt.rgba(win.foregroundColor.r, win.foregroundColor.g,
                                      win.foregroundColor.b, 0.08)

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
                            text: win.completionMessage
                                  ? qsTr("Completed: %1").arg(win.logName(win.completionMessage))
                                  : backend.status
                            elide: Text.ElideRight
                            color: win.completionMessage ? win.successColor
                                   : backend.busy ? win.accentColor : win.mutedColor
                            font.pixelSize: fs(12)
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
                            color: win.mutedColor
                            font.pixelSize: fs(12)
                        }
                        QdlCombo {
                            id: textSizeCombo
                            objectName: "textSizeCombo"
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Math.max(150, Math.round(162 * win.textScale))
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
                        CheckBox {
                            id: themeFollowCheck
                            objectName: "themeFollowCheck"
                            Layout.alignment: Qt.AlignVCenter
                            implicitHeight: bottomBar.controlHeight
                            topPadding: 0
                            bottomPadding: 0
                            font.pixelSize: fs(12)
                            text: qsTr("Follow Omarchy")
                            checked: theme.followOmarchy
                            onClicked: theme.followOmarchy = !theme.followOmarchy
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Use Omarchy's accent and rounding instead of the default theme")
                        }
                        QdlQuietButton {
                            objectName: "helpButton"
                            Layout.alignment: Qt.AlignVCenter
                            implicitHeight: bottomBar.controlHeight
                            labelSize: 14
                            leftPadding: 10
                            rightPadding: 10
                            text: "?"
                            onClicked: win.helpVisible = !win.helpVisible
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Keyboard shortcuts (?)")
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Label {
                            objectName: "limitLabel"
                            Layout.alignment: Qt.AlignVCenter
                            text: qsTr("Speed limit")
                            color: win.mutedColor
                            font.pixelSize: fs(12)
                        }
                        QdlField {
                            id: limitField
                            objectName: "limitField"
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 84
                            implicitHeight: bottomBar.controlHeight
                            font.pixelSize: fs(13)
                            // Assign once instead of binding so live refreshes
                            // cannot replace the value while it is being edited.
                            Component.onCompleted: text = win.limitText(backend.speedLimit)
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
                                border.color: Qt.rgba(win.foregroundColor.r,
                                                      win.foregroundColor.g,
                                                      win.foregroundColor.b, 0.18)
                            }
                            RowLayout {
                                id: presetRow
                                anchors.centerIn: parent
                                spacing: 2

                                QdlQuietButton {
                                    objectName: "presetLimitUnlimited"
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitHeight: bottomBar.controlHeight - 4
                                    labelSize: 11
                                    leftPadding: 10
                                    rightPadding: 10
                                    activeChoice: backend.speedLimit === "0"
                                    text: "∞"
                                    onClicked: backend.setSpeedLimit("0")
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Unlimited")
                                }
                                QdlQuietButton {
                                    objectName: "presetLimit1M"
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitHeight: bottomBar.controlHeight - 4
                                    labelSize: 11
                                    leftPadding: 10
                                    rightPadding: 10
                                    activeChoice: backend.speedLimit === "1M"
                                    text: "1M"
                                    onClicked: backend.setSpeedLimit("1M")
                                }
                                QdlQuietButton {
                                    objectName: "presetLimit2M"
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitHeight: bottomBar.controlHeight - 4
                                    labelSize: 11
                                    leftPadding: 10
                                    rightPadding: 10
                                    activeChoice: backend.speedLimit === "2M"
                                    text: "2M"
                                    onClicked: backend.setSpeedLimit("2M")
                                }
                                QdlQuietButton {
                                    objectName: "presetLimit5M"
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitHeight: bottomBar.controlHeight - 4
                                    labelSize: 11
                                    leftPadding: 10
                                    rightPadding: 10
                                    activeChoice: backend.speedLimit === "5M"
                                    text: "5M"
                                    onClicked: backend.setSpeedLimit("5M")
                                }
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: mediaDialogVisible
            color: Qt.rgba(0, 0, 0, 0.55)
            MouseArea {
                anchors.fill: parent
                onClicked: mediaDialogVisible = false
            }
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(640, parent.width - 48)
                // Tall enough for every option at the default window size; on
                // shorter windows the options above scroll instead of hiding
                // the action buttons.
                height: Math.min(620, parent.height - 48)
                color: win.panelColor
                radius: Math.min(8, theme.radius)
                border.width: 1
                border.color: Qt.rgba(win.foregroundColor.r, win.foregroundColor.g,
                                      win.foregroundColor.b, 0.12)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 8

                    Label {
                        text: qsTr("Add media")
                        font.pixelSize: fs(20)
                        font.bold: true
                        color: win.accentColor
                    }
                    // The options are taller than the dialog on a short window,
                    // so scroll them while keeping Cancel and Start in reach.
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

                            // The floating label of the first field sits above
                            // its top border; leave it inside the clip area.
                            Item { Layout.fillWidth: true; implicitHeight: 8 }

                            QdlField {
                                id: mediaUrlField
                                objectName: "mediaUrlField"
                                Layout.fillWidth: true
                                placeholderText: qsTr("Media URL")
                                selectByMouse: true
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                CheckBox {
                                    id: playlistBox
                                    text: qsTr("Playlist")
                                    // Formats fetched for one video do not
                                    // describe a playlist, so do not keep
                                    // silently using them.
                                    onCheckedChanged: {
                                        if (!formatsBusy) {
                                            videoFormats = []
                                            audioFormats = []
                                        }
                                    }
                                }
                                QdlQuietButton {
                                    objectName: "fetchFormatsButton"
                                    text: qsTr("Fetch formats")
                                    onClicked: win.fetchMediaFormats()
                                }
                                BusyIndicator {
                                    running: win.formatsBusy
                                    visible: win.formatsBusy
                                }
                                Item { Layout.fillWidth: true }
                            }
                            Label { text: qsTr("Video format") }
                            QdlCombo {
                                id: videoCombo
                                objectName: "videoCombo"
                                Layout.fillWidth: true
                                model: videoFormats
                                textRole: "label"
                                valueRole: "id"
                                displayText: currentIndex >= 0 ? currentText : qsTr("Best available")
                                popup.width: Math.max(width, 680)
                            }
                            Label {
                                objectName: "videoFormatMeta"
                                Layout.fillWidth: true
                                visible: videoCombo.currentIndex >= 0
                                text: videoCombo.currentIndex >= 0 ? win.formatMeta(videoFormats[videoCombo.currentIndex]) : ""
                                wrapMode: Text.WordWrap
                                color: win.mutedColor
                                font.pixelSize: fs(11)
                            }
                            Label { text: qsTr("Audio format") }
                            QdlCombo {
                                id: audioCombo
                                objectName: "audioCombo"
                                Layout.fillWidth: true
                                model: audioFormats
                                textRole: "label"
                                valueRole: "id"
                                displayText: currentIndex >= 0 ? currentText : qsTr("Best available")
                                popup.width: Math.max(width, 680)
                            }
                            Label {
                                objectName: "audioFormatMeta"
                                Layout.fillWidth: true
                                visible: audioCombo.currentIndex >= 0
                                text: audioCombo.currentIndex >= 0 ? win.formatMeta(audioFormats[audioCombo.currentIndex]) : ""
                                wrapMode: Text.WordWrap
                                color: win.mutedColor
                                font.pixelSize: fs(11)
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
                    // Keep the destination visible even when the format options
                    // have to scroll on a short window.
                    QdlField {
                        id: dirField
                        Layout.fillWidth: true
                        text: "~/Downloads"
                        placeholderText: qsTr("Save folder")
                        selectByMouse: true
                    }
                    Label {
                        Layout.fillWidth: true
                        text: mediaError
                        visible: mediaError !== ""
                        wrapMode: Text.WordWrap
                        color: win.dangerColor
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        QdlQuietButton {
                            text: qsTr("Cancel")
                            onClicked: mediaDialogVisible = false
                        }
                        Item { Layout.fillWidth: true }
                        QdlPrimaryButton {
                            objectName: "startMediaButton"
                            text: qsTr("Start")
                            onClicked: win.startMedia()
                        }
                    }
                }
            }
        }

        Rectangle {
            objectName: "depsDialog"
            anchors.fill: parent
            visible: win.depsDialogVisible
            color: Qt.rgba(0, 0, 0, 0.55)
            MouseArea {
                anchors.fill: parent
                onClicked: win.depsDialogVisible = false
            }
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(620, parent.width - 48)
                height: Math.min(540, parent.height - 48)
                color: win.panelColor
                radius: Math.min(8, theme.radius)
                border.width: 1
                border.color: Qt.rgba(win.foregroundColor.r, win.foregroundColor.g,
                                      win.foregroundColor.b, 0.12)
                MouseArea { anchors.fill: parent }
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            text: qsTr("Dependencies")
                            font.pixelSize: fs(20)
                            font.bold: true
                            color: win.accentColor
                        }
                        Item { Layout.fillWidth: true }
                        Label {
                            objectName: "depsSummaryLabel"
                            font.pixelSize: fs(12)
                            font.bold: true
                            color: backend.missingRequiredCount > 0
                                   ? "#ff5f6d"
                                   : (backend.missingOptionalCount > 0 ? "#f5a623" : "#5ad27a")
                            text: backend.missingRequiredCount > 0
                                  ? qsTr("%n required missing", "", backend.missingRequiredCount)
                                  : (backend.missingOptionalCount > 0
                                     ? qsTr("Required OK (%1 optional missing)").arg(backend.missingOptionalCount)
                                     : qsTr("All dependencies ready"))
                        }
                    }

                    ListView {
                        objectName: "depsListView"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 6
                        model: backend.dependencies
                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width
                            height: depRow.implicitHeight + 14
                            radius: Math.min(6, theme.radius)
                            color: Qt.rgba(win.foregroundColor.r, win.foregroundColor.g,
                                           win.foregroundColor.b, 0.04)
                            border.width: 1
                            border.color: Qt.rgba(win.foregroundColor.r, win.foregroundColor.g,
                                                  win.foregroundColor.b, 0.08)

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
                                           ? "#5ad27a"
                                           : (modelData.required ? "#ff5f6d" : "#f5a623")
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    RowLayout {
                                        spacing: 8
                                        Label {
                                            text: modelData.name
                                            font.pixelSize: fs(13)
                                            font.bold: true
                                            color: win.foregroundColor
                                        }
                                        Label {
                                            text: modelData.required ? qsTr("Required") : qsTr("Optional")
                                            font.pixelSize: fs(10)
                                            color: modelData.required ? win.accentColor : win.mutedColor
                                        }
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData.installed && modelData.path
                                              ? "%1 — %2".arg(modelData.role).arg(modelData.path)
                                              : modelData.role
                                        font.pixelSize: fs(11)
                                        color: win.mutedColor
                                        elide: Text.ElideMiddle
                                    }
                                }
                                Label {
                                    text: modelData.installed ? qsTr("Installed") : qsTr("Missing")
                                    font.pixelSize: fs(11)
                                    font.bold: true
                                    color: modelData.installed
                                           ? "#5ad27a"
                                           : (modelData.required ? "#ff5f6d" : "#f5a623")
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        QdlQuietButton {
                            objectName: "copyDepsCmdButton"
                            text: qsTr("Copy command")
                            onClicked: backend.copyText(backend.dependencyInstallCommand)
                            ToolTip.visible: hovered
                            ToolTip.text: backend.dependencyInstallCommand
                        }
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
                            onClicked: win.depsDialogVisible = false
                        }
                    }
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: win.helpVisible
            color: Qt.rgba(0, 0, 0, 0.55)
            MouseArea {
                anchors.fill: parent
                onClicked: win.helpVisible = false
            }
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(500, parent.width - 48)
                height: 350
                color: win.panelColor
                radius: Math.min(8, theme.radius)
                border.width: 1
                border.color: Qt.rgba(win.foregroundColor.r, win.foregroundColor.g,
                                      win.foregroundColor.b, 0.12)
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 8
                    Label {
                        text: qsTr("Shortcuts")
                        font.pixelSize: fs(20)
                        font.bold: true
                        color: win.accentColor
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: qsTr("Space — add the URL above\n"
                                   + "Ctrl+L — focus the URL field\n"
                                   + "Ctrl+M — media options\n"
                                   + "Ctrl+Plus / Ctrl+Minus — text size\n"
                                   + "/ — filter the current list\n"
                                   + "Ctrl+1/2/3/4 — switch tabs\n"
                                   + "Q — quit\n"
                                   + "? — toggle this help")
                    }
                    Item { Layout.fillHeight: true }
                    Label {
                        text: qsTr("Backend: %1").arg(backend.scriptPath)
                        font.pixelSize: fs(11)
                        color: win.mutedColor
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
