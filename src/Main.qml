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

    property bool mediaDialogVisible: false
    property bool depsDialogVisible: false
    property bool settingsDialogVisible: false
    property bool closeConfirmVisible: false
    property bool extensionDialogVisible: false
    property bool allowQuit: false

    onClosing: function(close) {
        if (!win.allowQuit && backend.active.length > 0) {
            close.accepted = false
            win.closeConfirmVisible = true
        }
    }

    function activeTypeLabel(item) {
        if (!item) return "HTTP"
        if (item.kind === "yt") return "yt-dlp"
        var name = String(item.name || "")
        var info = String(item.info || "")
        if (name.indexOf("magnet:") === 0 || info.toLowerCase().indexOf("magnet") >= 0) return "Magnet"
        if (/\.torrent$/i.test(name)) return "Torrent"
        return "HTTP"
    }

    function queueTypeLabel(item) {
        if (!item) return "HTTP"
        if (item.kind === "ytjob") return "yt-dlp"
        var detail = String(item.detail || "")
        var label = String(item.label || "")
        if (detail.indexOf("magnet:") === 0) return "Magnet"
        if (/\.torrent$/i.test(detail) || /\.torrent$/i.test(label)) return "Torrent"
        return "HTTP"
    }

    function textTypeLabel(text) {
        var s = String(text || "")
        if (s.indexOf("magnet:") >= 0) return "Magnet"
        if (/\.torrent(\s|$)/i.test(s)) return "Torrent"
        if (/youtube\.com|youtu\.be|vimeo\.com|soundcloud\.com|twitch\.tv/i.test(s)) return "yt-dlp"
        return "HTTP"
    }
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
        return urlField.activeFocus || searchField.activeFocus || bottomBar.typing
                || mediaDialog.typing || settingsDialog.typing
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
        var map = Object.assign({}, getSelection(mapName))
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
        openMediaDialogWithUrl(urlField.text)
    }

    function openMediaDialogWithUrl(initialUrl) {
        mediaDialog.resetForOpen(initialUrl, backend.defaultDownloadDir)
        win.depsDialogVisible = false
        win.settingsDialogVisible = false
        win.extensionDialogVisible = false
        mediaDialogVisible = true
    }

    function openDepsDialog() {
        win.mediaDialogVisible = false
        win.settingsDialogVisible = false
        win.extensionDialogVisible = false
        backend.verifyDependencies()
        win.depsDialogVisible = true
    }

    function openSettingsDialog(tabIndex) {
        win.mediaDialogVisible = false
        win.depsDialogVisible = false
        win.extensionDialogVisible = false
        settingsDialog.loadFromBackend(tabIndex)
        win.settingsDialogVisible = true
    }

    function openExtensionDialog() {
        win.mediaDialogVisible = false
        win.depsDialogVisible = false
        win.settingsDialogVisible = false
        win.extensionDialogVisible = true
    }

    Connections {
        target: backend
        function onActiveChanged() { win.syncAfterRefresh() }
        function onQueueChanged() { win.syncAfterRefresh() }
        function onHistoryChanged() { win.syncAfterRefresh() }
        function onCompletedChanged() { win.syncAfterRefresh() }
        function onFormatsReady(formats) { mediaDialog.applyFormats(formats) }
        function onFormatsFailed(message) { mediaDialog.setFormatsFailed(message) }
        function onTaskFinished(text) {
            win.completionMessage = text
            completionTimer.restart()
        }
        function onSpeedLimitChanged() {
            // Never overwrite what the user is in the middle of typing.
            bottomBar.syncSpeedLimit(backend.speedLimit)
        }
        function onFolderPicked(target, path) {
            if (target === "media")
                mediaDialog.setFolderPath(path)
            else if (target === "settings")
                settingsDialog.setFolderPath(path)
        }
        function onTorrentPicked(path) {
            urlField.text = path
            urlField.forceActiveFocus()
            urlField.cursorPosition = urlField.length
        }
        function onBackgroundWorkFinished() {
            win.allowQuit = true
            Qt.quit()
        }
        function onMediaOptionsRequested(url) {
            win.openMediaDialogWithUrl(url)
            win.show()
            win.raise()
            win.requestActivate()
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
        enabled: !mediaDialogVisible && !depsDialogVisible && !settingsDialogVisible && !closeConfirmVisible && !extensionDialogVisible && !win.typing()
        onActivated: win.openSettingsDialog(1)
    }
    Shortcut {
        objectName: "settingsShortcut"
        sequence: "Ctrl+,"
        context: Qt.ApplicationShortcut
        onActivated: win.settingsDialogVisible ? (win.settingsDialogVisible = false) : win.openSettingsDialog(0)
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
        enabled: win.mediaDialogVisible || win.depsDialogVisible || win.settingsDialogVisible || win.closeConfirmVisible || win.extensionDialogVisible
        onActivated: {
            if (win.closeConfirmVisible)
                win.closeConfirmVisible = false
            else if (win.extensionDialogVisible)
                win.extensionDialogVisible = false
            else if (win.mediaDialogVisible)
                win.mediaDialogVisible = false
            else if (win.depsDialogVisible)
                win.depsDialogVisible = false
            else
                win.settingsDialogVisible = false
        }
    }
    Shortcut {
        objectName: "quitShortcut"
        sequence: "Q"
        context: Qt.ApplicationShortcut
        enabled: !win.typing()
        onActivated: {
            if (backend.active.length > 0)
                win.closeConfirmVisible = true
            else
                Qt.quit()
        }
    }
    Shortcut {
        sequence: "Ctrl+L"
        context: Qt.ApplicationShortcut
        onActivated: urlField.forceActiveFocus()
    }
    Shortcut {
        objectName: "textSizeIncreaseShortcut"
        sequences: ["Ctrl++", "Ctrl+=", "Ctrl+Num++"]
        context: Qt.ApplicationShortcut
        onActivated: theme.textSize = Math.min(18, theme.textSize + 2)
    }
    Shortcut {
        objectName: "textSizeDecreaseShortcut"
        sequences: ["Ctrl+-", "Ctrl+Num+-"]
        context: Qt.ApplicationShortcut
        onActivated: theme.textSize = Math.max(12, theme.textSize - 2)
    }
    Shortcut {
        objectName: "textSizeResetShortcut"
        sequences: ["Ctrl+0", "Ctrl+Num+0"]
        context: Qt.ApplicationShortcut
        onActivated: theme.textSize = 14
    }
    Shortcut {
        objectName: "filterShortcut"
        sequence: "/"
        context: Qt.ApplicationShortcut
        enabled: !mediaDialogVisible && !win.depsDialogVisible && !win.settingsDialogVisible && !win.closeConfirmVisible && !win.extensionDialogVisible && !win.typing()
        onActivated: searchField.forceActiveFocus()
    }
    Shortcut {
        sequence: "Space"
        context: Qt.ApplicationShortcut
        enabled: !mediaDialogVisible && !win.depsDialogVisible && !win.settingsDialogVisible && !win.closeConfirmVisible && !win.extensionDialogVisible && !win.typing()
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
        running: !mediaDialogVisible && !win.depsDialogVisible && !win.settingsDialogVisible && !win.closeConfirmVisible && !win.extensionDialogVisible
        repeat: true
        onTriggered: backend.refreshQuietly()
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        DropArea {
            id: windowDropArea
            objectName: "windowDropArea"
            anchors.fill: parent
            enabled: !win.mediaDialogVisible && !win.depsDialogVisible && !win.settingsDialogVisible && !win.closeConfirmVisible && !win.extensionDialogVisible
            onDropped: function(drop) {
                var candidate = ""
                if (drop.hasUrls && drop.urls.length > 0) {
                    var u = drop.urls[0]
                    candidate = u.toString().indexOf("file://") === 0 ? backend.localFilePath(u) : u.toString()
                } else if (drop.hasText) {
                    candidate = drop.text.trim()
                }
                if (candidate.length === 0)
                    return
                if (/^(https?|ftp|magnet):/i.test(candidate) || /\.(torrent|txt)$/i.test(candidate)) {
                    urlField.text = candidate
                    win.submitUrl()
                } else {
                    urlField.text = candidate
                    urlField.forceActiveFocus()
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10
            // Overlays are modal: Tab and clicks must not reach the window
            // underneath while one of them is open.
            enabled: !win.mediaDialogVisible && !win.depsDialogVisible && !win.settingsDialogVisible && !win.closeConfirmVisible && !win.extensionDialogVisible

            QdlHeaderBar {
                onOpenDepsRequested: win.openDepsDialog()
                onOpenSettingsRequested: win.openSettingsDialog()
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
                        placeholderText: qsTr("URL, .torrent, or drop link/file")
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
                            onClicked: {
                                if (!backend.chooseTorrentFile(backend.defaultDownloadDir))
                                    torrentFileDialog.open()
                            }
                        }
                        QdlQuietButton {
                            id: pasteButton
                            objectName: "pasteButton"
                            visible: urlField.text.length === 0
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
                        QdlQuietButton {
                            id: clearUrlButton
                            objectName: "clearUrlButton"
                            visible: urlField.text.length > 0
                            text: "×"
                            danger: true
                            implicitHeight: 30
                            leftPadding: 9
                            rightPadding: 9
                            labelSize: 15
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Clear URL")
                            onClicked: {
                                urlField.text = ""
                                urlField.forceActiveFocus()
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

                QdlActiveTab { win: win }

                QdlQueueTab { win: win }

                QdlLogTab {
                    win: win
                    prefix: "history"
                    mapName: "selectedHistory"
                    allItems: backend.history
                    shownItems: win.shownHistory
                    selectedMap: win.selectedHistory
                    emptyText: qsTr("No history")
                    onClearItems: texts => backend.clearHistory(texts)
                    onOpenItem: item => backend.openHistory(item)
                    onCopyItem: item => backend.copyHistory(item)
                }

                QdlLogTab {
                    win: win
                    prefix: "completed"
                    mapName: "selectedCompleted"
                    allItems: backend.completed
                    shownItems: win.shownCompleted
                    selectedMap: win.selectedCompleted
                    emptyText: qsTr("No completed downloads")
                    showReveal: true
                    onClearItems: texts => backend.clearCompleted(texts)
                    onOpenItem: item => backend.openCompleted(item)
                    onRevealItem: item => backend.revealCompleted(item)
                    onCopyItem: item => backend.copyCompleted(item)
                }
            }

            QdlFooterBar {
                id: bottomBar
                completionMessage: win.completionMessage
                deepColor: win.deepColor
                successColor: win.successColor
            }
        }

        QdlMediaDialog {
            id: mediaDialog
            visible: win.mediaDialogVisible
            panelColor: win.panelColor
            foregroundColor: win.foregroundColor
            mutedColor: win.mutedColor
            accentColor: win.accentColor
            dangerColor: win.dangerColor
            onCloseRequested: win.mediaDialogVisible = false
            onMediaStarted: {
                urlField.text = ""
                win.mediaDialogVisible = false
            }
        }

        QdlDependenciesDialog {
            id: depsDialog
            visible: win.depsDialogVisible
            panelColor: win.panelColor
            foregroundColor: win.foregroundColor
            mutedColor: win.mutedColor
            accentColor: win.accentColor
            onCloseRequested: win.depsDialogVisible = false
        }

        QdlSettingsDialog {
            id: settingsDialog
            visible: win.settingsDialogVisible
            panelColor: win.panelColor
            foregroundColor: win.foregroundColor
            mutedColor: win.mutedColor
            accentColor: win.accentColor
            backendScriptPath: backend.scriptPath
            onCloseRequested: win.settingsDialogVisible = false
            onExtensionHelpRequested: win.openExtensionDialog()
        }

        QdlCloseConfirmDialog {
            id: closeConfirmDialog
            visible: win.closeConfirmVisible
            panelColor: win.panelColor
            foregroundColor: win.foregroundColor
            mutedColor: win.mutedColor
            accentColor: win.accentColor
            dangerColor: win.dangerColor
            activeCount: backend.active.length
            onFinishInBackgroundRequested: {
                win.closeConfirmVisible = false
                backend.finishInBackground = true
                win.hide()
            }
            onPauseAndQuitRequested: {
                win.closeConfirmVisible = false
                win.allowQuit = true
                backend.pauseAllAndQuit()
            }
            onCancelRequested: win.closeConfirmVisible = false
        }

        QdlExtensionDialog {
            id: extensionDialog
            visible: win.extensionDialogVisible
            panelColor: win.panelColor
            foregroundColor: win.foregroundColor
            mutedColor: win.mutedColor
            accentColor: win.accentColor
            onCloseRequested: win.extensionDialogVisible = false
        }
    }
}
