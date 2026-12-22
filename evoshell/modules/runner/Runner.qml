import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.commons
import qs.ui
import "../menu/MenuEntries.js" as MenuEntries
import "../menu/LauncherSources.js" as LauncherSources

Item {
    id: root

    property var shell: null
    property bool pointerSettled: false

    SlideLifecycle {
        id: life
        primeFocus: false
        durationMs: Theme.duration(180)
        onSettled: root.settlePointer()
    }
    readonly property bool opened: life.opened
    // 1 is parked above the screen, 0 is the resting card.
    readonly property real slide: 1 - life.progress
    property string query: ""
    property int selectedIndex: 0
    ActionsMenu { id: actions }
    readonly property alias actionsOpen: actions.open
    readonly property alias actionIndex: actions.index
    property var openScreen: null

    property var cachedApps: []
    property var appIconMap: ({})
    property var programRunCounts: ({})
    property var themeEntries: []
    property var wallpaperEntries: []
    property var binEntries: []

    property bool gapsOn: false
    property bool animationsOn: false
    property bool wallpaperAnimationsOn: true
    property bool roundingOn: false
    property bool windowMode: false
    property bool fieldsetRoundingOn: true

    readonly property string home: Quickshell.env("HOME")
    readonly property string userName: Quickshell.env("USER") || "user"
    readonly property string evo: home + "/.local/bin/evo"
    readonly property string terminal: Quickshell.env("EVOSHELL_TERMINAL") || "ghostty"
    readonly property bool isStartMenu: Theme.windowMode
    readonly property bool showAppGrid: isStartMenu && String(query || "").trim() === ""
    readonly property int startPinCount: {
        var _rev = DockPins.entriesRevision
        var pins = Array.isArray(DockPins.pins) ? DockPins.pins : []
        var count = 0
        var seen = ({})
        for (var i = 0; i < pins.length; i++) {
            var entry = DockPins.lookupEntry(pins[i])
            var key = entry ? DockPins.pinKey(entry.id) : ""
            if (!key || seen[key])
                continue
            seen[key] = true
            count++
        }
        return count
    }
    readonly property var startGridApps: {
        var _rev = DockPins.entriesRevision
        var list = Array.isArray(cachedApps) ? cachedApps : []
        var byId = ({})
        for (var n = 0; n < list.length; n++) {
            var cached = list[n]
            if (cached && cached.id)
                byId[DockPins.pinKey(cached.id)] = cached
        }
        var priority = ["brave-browser", "thunar", "ghostty", "libreoffice", "vlc", "mpv", "spotify", "gimp", "imv"]
        var picked = []
        var seen = ({})
        var pins = Array.isArray(DockPins.pins) ? DockPins.pins : []
        for (var p = 0; p < pins.length; p++) {
            var pinEntry = DockPins.lookupEntry(pins[p])
            if (!pinEntry || !pinEntry.id)
                continue
            if (hiddenStartMenuApp(pinEntry.id, pinEntry.name))
                continue
            var pinKey = DockPins.pinKey(pinEntry.id)
            if (!pinKey || seen[pinKey])
                continue
            var pinnedApp = byId[pinKey]
            if (!pinnedApp) {
                pinnedApp = {
                    kind: "app",
                    name: String(pinEntry.name || pinEntry.id),
                    id: pinEntry.id,
                    entryRef: pinEntry,
                    iconSource: appIconMap[pinEntry.id] || Util.iconSourceForName(String(pinEntry.icon || "")) || ""
                }
            }
            seen[pinKey] = true
            picked.push(pinnedApp)
        }
        var pinCount = picked.length
        function score(app) {
            var id = String(app && app.id || "").toLowerCase()
            var name = String(app && app.name || "").toLowerCase()
            for (var s = 0; s < priority.length; s++) {
                if (id.indexOf(priority[s]) >= 0 || name.indexOf(priority[s]) >= 0)
                    return 1000 - s * 10
            }
            var runs = Number(programRunCounts[app.id] || 0)
            return runs > 0 ? 500 + runs : 0
        }
        var copy = list.slice().sort(function(a, b) {
            var sa = score(a), sb = score(b)
            if (sa !== sb) return sb - sa
            return String(a.name || "").localeCompare(String(b.name || ""))
        })
        var limit = Math.max(24, pinCount)
        for (var i = 0; i < copy.length && picked.length < limit; i++) {
            var app = copy[i]
            if (!app || !app.id)
                continue
            if (hiddenStartMenuApp(app.id, app.name))
                continue
            var key = DockPins.pinKey(app.id)
            if (!key || seen[key])
                continue
            seen[key] = true
            picked.push(app)
        }
        return picked
    }
    readonly property var startPowerActions: [
        { label: "Lock", icon: "󰌾", cmd: [evo, "system", "lock"] },
        { label: "Sleep", icon: "󰤄", cmd: ["systemctl", "suspend"] },
        { label: "Log out", icon: "󰍃", cmd: ["hyprctl", "dispatch", "hl.dsp.exit()"] },
        { label: "Restart", icon: "󰜉", cmd: [evo, "system", "reboot"] },
        { label: "Shut down", icon: "󰐥", cmd: [evo, "system", "shutdown"] }
    ]
    readonly property string hyprScript: Util.evoshellScript(home, shell, "evo-hyprland")
    readonly property string barScript: Util.evoshellScript(home, shell, "evo-layout")
    readonly property string programRunsPath: Util.statePath(home, "menu-program-runs.json")
    readonly property var extensionPanels: shell && shell.extensionSystemMenuPanels
        ? shell.extensionSystemMenuPanels
        : []
    readonly property var commandList: MenuEntries.commandEntries(home, extensionPanels)
    readonly property var settingsState: ({
        gapsOn: gapsOn,
        animationsOn: animationsOn,
        wallpaperAnimationsOn: wallpaperAnimationsOn,
        roundingOn: roundingOn,
        windowMode: windowMode,
        fieldsetRoundingOn: fieldsetRoundingOn
    })
    readonly property var results: LauncherSources.buildRoot(
        query, cachedApps, programRunCounts, commandList, settingsState,
        themeEntries, wallpaperEntries, DockPins.resolvedIds, binEntries, home)
    readonly property var selectedEntry: {
        var list = results
        if (!list || selectedIndex < 0 || selectedIndex >= list.length)
            return null
        return list[selectedIndex]
    }
    readonly property var actionItems: LauncherSources.actionsFor(selectedEntry)
    readonly property int listHeight: {
        var count = results.length
        if (count <= 0)
            return 0
        return count * Theme.launcherRowHeight + (count - 1) * 2
    }

    function hiddenStartMenuApp(id, name) {
        var key = String(id || "").trim().toLowerCase().replace(/\.desktop$/, "")
        var label = String(name || "").trim().toLowerCase()
        if (key === "thunar-bulk-rename" || label === "bulk rename")
            return true
        if (key === "thunar-settings" || label === "thunar preferences")
            return true
        if (key === "xfce4-about" || label === "about xfce")
            return true
        if (key === "btop" || label === "btop" || label === "btop++")
            return true
        if (key === "nvtop" || label === "nvtop")
            return true
        if (key === "qv4l2" || label === "qt v4l2 test utility" || label === "qt test utility")
            return true
        return false
    }

    // Snapshot the pointer once the card has landed. Hover stays off until
    // that position actually changes.
    function settlePointer() {
        if (pointerSettled)
            return
        pointerSettled = true
        resultList.readyPointer()
        pointerGate.captureAnchor()
    }

    function open(payloadJson) {
        if (shell) shell.hideExclusiveOverlays("evo.sys.runner")
        openScreen = Util.focusedScreen()
        var nextQuery = ""
        try {
            var payload = JSON.parse(payloadJson || "{}")
            if (payload.query)
                nextQuery = String(payload.query)
        } catch (e) {
            nextQuery = ""
        }
        pointerSettled = false
        resultList.disarmPointer()
        actions.reset()
        selectedIndex = 0
        query = nextQuery
        if (searchField.text !== nextQuery)
            searchField.text = nextQuery
        refreshCatalogs()
        life.show()
        Qt.callLater(function() {
            if (!root.opened)
                return
            searchField.forceActiveFocus()
        })
    }

    function close() {
        if (!opened)
            return
        life.hide()
        pointerSettled = false
        resultList.disarmPointer()
        actions.reset()
        query = ""
        selectedIndex = 0
        if (searchField.text !== "")
            searchField.text = ""
    }

    function dismiss() {
        if (shell)
            shell.hide("evo.sys.runner")
        else
            close()
    }

    function reopen(payloadJson) {
        if (!opened)
            return false
        var nextQuery = ""
        try {
            var payload = JSON.parse(payloadJson || "{}")
            if (payload.query)
                nextQuery = String(payload.query)
        } catch (e) {
            nextQuery = ""
        }
        if (!nextQuery)
            return false
        setQuery(nextQuery)
        if (searchField.text !== query)
            searchField.text = query
        searchField.forceActiveFocus()
        return true
    }

    function setQuery(text) {
        var next = String(text || "")
        if (query !== next)
            query = next
        selectedIndex = 0
        actions.reset()
    }

    function toggleActions() {
        actions.toggle(actionItems.length)
    }

    function runVisibleAction(index) {
        var action = actionItems[index]
        if (!action)
            return
        actions.reset()
        if (selectedEntry)
            runAction(selectedEntry, action.id)
    }

    function moveSelection(delta) {
        if (actionsOpen) {
            actions.move(delta, actionItems.length)
            return
        }
        var count = results.length
        if (count <= 0) {
            selectedIndex = 0
            return
        }
        var next = selectedIndex + delta
        if (next < 0)
            next = count - 1
        else if (next >= count)
            next = 0
        selectedIndex = next
    }

    function activateSelection() {
        if (actionsOpen) {
            runVisibleAction(actionIndex)
            return
        }
        if (selectedEntry)
            runAction(selectedEntry, "")
    }

    function runAction(entry, actionId) {
        if (!entry)
            return
        var action = String(actionId || "")
        if (!action) {
            var actions = LauncherSources.actionsFor(entry)
            action = actions.length > 0 ? actions[0].id : "run"
        }
        if (entry.kind === "setting") {
            if (entry.view) {
                var viewName = String(entry.view)
                dismiss()
                if (shell)
                    shell.summon("evo.sys.menu", JSON.stringify({ view: viewName }))
                return
            }
            if (entry.action === "toggleHypr")
                toggleHypr(entry.arg)
            else if (entry.action === "toggleFieldsetRounding")
                toggleFieldsetRounding()
            dismiss()
            return
        }
        if (entry.kind === "calc") {
            copyText(entry.result)
            recordCalc(entry.expr, entry.result)
            dismiss()
            return
        }
        if (entry.kind === "app") {
            if (action === "pin") {
                DockPins.toggle(entry.id)
                selectApp(entry.id)
                return
            }
            recordProgramRun(entry.id)
            launchDesktopEntry(entry)
            dismiss()
            return
        }
        if (entry.kind === "bin" || entry.kind === "run") {
            var cmd = String(entry.command || "")
            dismiss()
            if (action === "detach")
                runDetached(cmd)
            else
                runInTerminal(cmd)
            return
        }
        if (entry.command) {
            dismiss()
            runCommand(entry.command)
            return
        }
        dismiss()
    }

    function selectApp(appId) {
        var list = results
        for (var i = 0; i < list.length; i++) {
            if (list[i] && list[i].kind === "app" && list[i].id === appId) {
                selectedIndex = i
                return
            }
        }
    }

    function runCommand(cmd) {
        var command = String(cmd || "").trim()
        if (!command)
            return
        Quickshell.execDetached(["bash", "-lc", command])
    }

    function runInTerminal(cmd) {
        var command = String(cmd || "").trim()
        if (!command)
            return
        Quickshell.execDetached([terminal, "-e", "bash", "-lc", command])
    }

    function runDetached(cmd) {
        var command = String(cmd || "").trim()
        if (!command)
            return
        Quickshell.execDetached(["bash", "-lc", command])
    }

    function copyText(text) {
        Quickshell.execDetached(["bash", "-lc", "printf %s " + Util.shellQuote(String(text || "")) + " | wl-copy"])
    }

    function recordCalc(expr, result) {
        var script = Util.evoshellScript(home, shell, "evo-calculator")
        Quickshell.execDetached(["bash", script, "add", String(expr || ""), String(result || "")])
    }

    function launchDesktopEntry(entry) {
        var entryRef = entry.entryRef
        if (entryRef && entryRef.runInTerminal)
            Quickshell.execDetached(["gtk-launch", String(entry.id)])
        else if (entryRef && typeof entryRef.execute === "function")
            entryRef.execute()
        else
            Quickshell.execDetached(["gtk-launch", String(entry.id)])
    }

    function programRunCount(id) {
        var n = programRunCounts[String(id || "")]
        if (typeof n === "number")
            return n
        return parseInt(n, 10) || 0
    }

    function loadProgramRuns() {
        try {
            var raw = String(programRunsFile.text() || "").trim()
            if (!raw) {
                programRunCounts = {}
                return
            }
            var data = JSON.parse(raw)
            programRunCounts = data && data.counts && typeof data.counts === "object" ? data.counts : {}
        } catch (e) {
            programRunCounts = {}
        }
    }

    function saveProgramRuns() {
        var payload = JSON.stringify({ counts: programRunCounts })
        saveProgramRunsProc.command = ["bash", "-lc",
            "mkdir -p $(dirname " + Util.shellQuote(programRunsPath) + ") && printf '%s' "
                + Util.shellQuote(payload) + " > " + Util.shellQuote(programRunsPath)]
        if (!saveProgramRunsProc.running)
            saveProgramRunsProc.running = true
    }

    function recordProgramRun(id) {
        var key = String(id || "").trim()
        if (!key)
            return
        var next = {}
        for (var k in programRunCounts)
            next[k] = programRunCounts[k]
        next[key] = programRunCount(key) + 1
        programRunCounts = next
        saveProgramRuns()
    }

    function rebuildAppCache() {
        var list = []
        var indexByName = {}
        try {
            var values = DesktopEntries.applications.values || []
            for (var i = 0; i < values.length; i++) {
                var entry = values[i]
                if (!entry || !entry.id || entry.noDisplay)
                    continue
                var words = []
                if (entry.genericName)
                    words.push(String(entry.genericName))
                if (entry.comment)
                    words.push(String(entry.comment))
                var keywords = entry.keywords || []
                for (var k = 0; k < keywords.length; k++)
                    words.push(String(keywords[k]))
                var item = {
                    kind: "app",
                    name: String(entry.name || entry.id),
                    id: entry.id,
                    entryRef: entry,
                    keywords: words,
                    iconName: String(entry.icon || ""),
                    iconSource: appIconMap[entry.id] || Util.iconSourceForName(String(entry.icon || "")) || ""
                }
                var key = item.name.trim().toLowerCase()
                var existing = indexByName[key]
                if (existing === undefined) {
                    indexByName[key] = list.length
                    list.push(item)
                } else if (!list[existing].iconName && item.iconName) {
                    list[existing] = item
                }
            }
        } catch (e) {
            console.warn("runner app list failed:", e)
        }
        cachedApps = list
        loadAppIcons()
    }

    function loadAppIcons() {
        var listScript = Util.evoshellScript(home, shell, "evo-menu-list")
        loadAppIconsProc.command = ["bash", "-lc",
            "test -x " + Util.shellQuote(listScript) + " && " + Util.shellQuote(listScript) + " icons"]
        if (!loadAppIconsProc.running)
            loadAppIconsProc.running = true
    }

    function applyAppIconMap(raw) {
        var map = {}
        var lines = String(raw || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim()
            if (!line)
                continue
            var tab = line.indexOf("\t")
            if (tab === -1)
                continue
            map[line.slice(0, tab)] = line.slice(tab + 1)
        }
        appIconMap = map
        var rebuilt = []
        for (var j = 0; j < cachedApps.length; j++) {
            var app = cachedApps[j]
            rebuilt.push({
                kind: app.kind,
                name: app.name,
                id: app.id,
                entryRef: app.entryRef,
                keywords: app.keywords,
                iconSource: (app.id && map[app.id]) ? map[app.id] : (app.iconSource || ""),
                pinned: app.pinned
            })
        }
        cachedApps = rebuilt
    }

    function refreshCatalogs() {
        if (!themesProc.running)
            themesProc.running = true
        if (!wallpapersProc.running)
            wallpapersProc.running = true
        if (!binsProc.running)
            binsProc.running = true
        if (!hyprGetProc.running)
            hyprGetProc.running = true
        if (!uiGetProc.running)
            uiGetProc.running = true
    }

    function parseHyprState(raw) {
        try {
            var data = JSON.parse(String(raw || "{}"))
            gapsOn = data.gapsOn === true
            animationsOn = data.animationsOn === true
            wallpaperAnimationsOn = data.wallpaperAnimationsOn !== false
            roundingOn = data.roundingOn === true
            windowMode = data.windowMode === true
        } catch (e) {
        }
    }

    function parseUiState(raw) {
        try {
            var data = JSON.parse(String(raw || "{}"))
            fieldsetRoundingOn = data.fieldsetRounding !== false
        } catch (e) {
        }
    }

    function toggleHypr(key) {
        hyprToggleProc.command = ["bash", hyprScript, "toggle", String(key || "")]
        if (!hyprToggleProc.running)
            hyprToggleProc.running = true
    }

    function toggleFieldsetRounding() {
        if (!uiToggleProc.running)
            uiToggleProc.running = true
    }

    onResultsChanged: {
        if (selectedIndex >= results.length)
            selectedIndex = Math.max(0, results.length - 1)
    }

    Process { id: saveProgramRunsProc }

    FileView {
        id: programRunsFile
        path: root.programRunsPath
        watchChanges: false
        printErrors: false
        onLoaded: root.loadProgramRuns()
        onLoadFailed: root.programRunCounts = {}
    }

    Process {
        id: themesProc
        command: [Util.evoshellScript(root.home, root.shell, "evo-menu-list"), "themes"]
        stdout: StdioCollector {
            onStreamFinished: root.themeEntries = LauncherSources.parseCatalog(text, "theme")
        }
    }

    Process {
        id: wallpapersProc
        command: [Util.evoshellScript(root.home, root.shell, "evo-menu-list"), "wallpapers"]
        stdout: StdioCollector {
            onStreamFinished: root.wallpaperEntries = LauncherSources.parseCatalog(text, "wallpaper")
        }
    }

    Process {
        id: binsProc
        command: [Util.evoshellScript(root.home, root.shell, "evo-menu-list"), "bins"]
        stdout: StdioCollector {
            onStreamFinished: root.binEntries = LauncherSources.parseBins(text)
        }
    }

    Process {
        id: loadAppIconsProc
        stdout: StdioCollector {
            onStreamFinished: root.applyAppIconMap(text)
        }
    }

    Process {
        id: hyprGetProc
        command: ["bash", root.hyprScript, "get"]
        stdout: StdioCollector {
            onStreamFinished: root.parseHyprState(text)
        }
    }

    Process {
        id: uiGetProc
        command: ["bash", root.barScript, "ui", "get"]
        stdout: StdioCollector {
            onStreamFinished: root.parseUiState(text)
        }
    }

    Process {
        id: hyprToggleProc
        stdout: StdioCollector {
            onStreamFinished: root.parseHyprState(text)
        }
    }

    Process {
        id: uiToggleProc
        command: ["bash", root.barScript, "ui", "toggle", "fieldsetRounding"]
        stdout: StdioCollector {
            onStreamFinished: root.parseUiState(text)
        }
    }

    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            root.rebuildAppCache()
        }
    }

    Component.onCompleted: {
        rebuildAppCache()
        refreshCatalogs()
    }

    PanelWindow {
        id: panel
        visible: life.mapped
        screen: root.openScreen
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.namespace: "evo-sys-runner"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: life.focusMode
        exclusionMode: ExclusionMode.Ignore
        // Drop the input region as soon as the runner closes so the slide-up
        // does not eat clicks meant for the windows underneath.
        mask: Region {
            width: root.opened ? panel.width : 0
            height: root.opened ? panel.height : 0
        }

        HoverHandler {
            id: pointerGate

            function captureAnchor() {
                if (!hovered || !parent)
                    return
                var g = parent.mapToGlobal(point.position.x, point.position.y)
                resultList.anchorAt(g.x, g.y)
            }

            function track() {
                if (!hovered || !parent)
                    return
                var g = parent.mapToGlobal(point.position.x, point.position.y)
                resultList.notePointer(g.x, g.y)
            }

            readonly property real cursorX: point.position.x
            readonly property real cursorY: point.position.y
            onCursorXChanged: track()
            onCursorYChanged: track()
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.dismiss()
        }

        Rectangle {
            id: card
            z: 1
            width: root.isStartMenu
                ? Math.min(panel.width - Theme.space(24), Math.max(Theme.hoverPanelWidthWide, Theme.space(560)))
                : Theme.hoverPanelWidthWide
            x: root.isStartMenu ? Theme.space(10) : Math.round((panel.width - width) / 2)
            y: root.isStartMenu
                ? Math.max(Theme.space(10), panel.height - height - Theme.barHeight - Theme.space(10))
                : Math.round((panel.height - height) / 2)
            height: cardColumn.implicitHeight + Theme.launcherPad * 2
            transform: Translate {
                y: root.isStartMenu
                    ? root.slide * (card.height + Theme.barHeight + Theme.space(24))
                    : -root.slide * (card.parent.height / 2 + card.height / 2)
            }
            radius: Theme.cornerRadius
            color: Theme.background
            border.width: 2
            border.color: Theme.accent

            MouseArea {
                anchors.fill: parent
                z: -1
                onClicked: {}
            }

            Column {
                id: cardColumn
                x: Theme.launcherPad
                y: Theme.launcherPad
                width: parent.width - Theme.launcherPad * 2
                spacing: Theme.spacingS

                Rectangle {
                    width: cardColumn.width
                    height: Theme.launcherSearchHeight
                    radius: Theme.cornerRadius
                    color: Theme.panelMantle

                    Item {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            elide: Text.ElideRight
                            visible: searchField.text.length === 0
                            text: root.isStartMenu ? "Search apps, files, or calculate…" : "Run…"
                            color: Theme.foreground
                            opacity: Theme.opacityMuted
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeS
                            font.bold: Theme.fontBold
                        }

                        TextInput {
                            id: searchField
                            anchors.fill: parent
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.foreground
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeS
                            font.bold: Theme.fontBold
                            clip: true
                            selectByMouse: true
                            focus: root.opened
                            onTextEdited: function() { root.setQuery(searchField.text) }

                            Keys.onEscapePressed: function(event) {
                                if (root.actionsOpen) {
                                    root.actions.reset()
                                    event.accepted = true
                                    return
                                }
                                root.dismiss()
                                event.accepted = true
                            }
                            Keys.onUpPressed: function(event) {
                                root.moveSelection(-1)
                                event.accepted = true
                            }
                            Keys.onDownPressed: function(event) {
                                root.moveSelection(1)
                                event.accepted = true
                            }
                            Keys.onReturnPressed: function(event) {
                                root.activateSelection()
                                event.accepted = true
                            }
                            Keys.onEnterPressed: function(event) {
                                root.activateSelection()
                                event.accepted = true
                            }
                            Keys.onPressed: function(event) {
                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
                                    root.toggleActions()
                                    event.accepted = true
                                    return
                                }
                                var shortcut = actions.actionIndexForEvent(root.actionItems, event, text)
                                if (shortcut >= 0) {
                                    root.runVisibleAction(shortcut)
                                    event.accepted = true
                                    return
                                }
                                if (event.key === Qt.Key_Backspace && text.length === 0 && !root.actionsOpen) {
                                    root.dismiss()
                                    event.accepted = true
                                    return
                                }
                                event.accepted = false
                            }
                        }
                    }
                }

                // Start Menu App Grid (shown in Window mode when query is empty)
                Text {
                    visible: root.showAppGrid && root.startPinCount > 0
                    width: cardColumn.width
                    textFormat: Text.PlainText
                    text: "Pinned"
                    color: Theme.foreground
                    opacity: Theme.opacityMuted
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.caption
                    font.bold: true
                }

                Flickable {
                    id: appGridFlick
                    visible: root.showAppGrid && root.startGridApps.length > 0
                    width: cardColumn.width
                    height: Math.min(Theme.space(340), appGrid.implicitHeight + Theme.space(4))
                    contentWidth: width
                    contentHeight: appGrid.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Grid {
                        id: appGrid
                        width: appGridFlick.width
                        columns: 4
                        spacing: Theme.space(8)
                        readonly property real tileWidth: Math.floor((width - spacing * (columns - 1)) / columns)

                        Repeater {
                            model: root.startGridApps

                            delegate: Rectangle {
                                required property var modelData
                                width: appGrid.tileWidth
                                height: Theme.space(78)
                                radius: Theme.cornerRadius
                                color: tileMouse.containsMouse
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                                    : Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.05)
                                border.width: 1
                                border.color: tileMouse.containsMouse
                                    ? Theme.accent
                                    : Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.08)

                                Column {
                                    anchors.centerIn: parent
                                    width: parent.width - Theme.space(10)
                                    spacing: Theme.space(5)

                                    Item {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: Theme.space(32)
                                        height: Theme.space(32)

                                        Image {
                                            id: tileIcon
                                            anchors.fill: parent
                                            visible: status === Image.Ready && String(modelData.iconSource || "") !== ""
                                            source: String(modelData.iconSource || "")
                                            sourceSize.width: Theme.space(64)
                                            sourceSize.height: Theme.space(64)
                                            smooth: true
                                        }

                                        Text {
                                            anchors.centerIn: parent
                                            visible: !tileIcon.visible
                                            textFormat: Text.PlainText
                                            text: "󰣆"
                                            color: Theme.accent
                                            font.family: Theme.iconFontFamily
                                            font.pixelSize: Theme.space(22)
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        textFormat: Text.PlainText
                                        text: String(modelData.name || modelData.id || "")
                                        color: Theme.foreground
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.font.caption
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: tileMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.runAction(modelData, "run")
                                }
                            }
                        }
                    }
                }

                ResultList {
                    id: resultList
                    width: cardColumn.width
                    height: root.isStartMenu ? Math.min(Theme.space(340), root.listHeight) : root.listHeight
                    visible: !root.showAppGrid && root.results.length > 0
                    entries: root.results
                    selectedIndex: root.selectedIndex
                    onIndexMoved: function(index) { root.selectedIndex = index }
                    onActivated: function(entry) { root.runAction(entry, "") }
                }

                Item {
                    width: cardColumn.width
                    height: hintRow.implicitHeight
                    visible: !root.showAppGrid && root.results.length > 0 && root.actionItems.length > 0

                    ActionHintsBar {
                        id: hintRow
                        anchors.right: parent.right
                        items: root.actionItems
                        actionsOpen: root.actionsOpen
                        actionIndex: root.actionIndex
                        onTriggered: function(index) { root.runVisibleAction(index) }
                    }
                }

                // Session & Power footer (shown in Window mode)
                Rectangle {
                    visible: root.isStartMenu
                    width: cardColumn.width
                    height: 1
                    color: Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.12)
                }

                Item {
                    visible: root.isStartMenu
                    width: cardColumn.width
                    height: Theme.space(32)

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.space(6)

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "󰀄"
                            color: Theme.accent
                            font.family: Theme.iconFontFamily
                            font.pixelSize: Theme.font.body
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: root.userName
                            color: Theme.foreground
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.font.bodySmall
                            font.bold: true
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.space(4)

                        Repeater {
                            model: root.startPowerActions

                            delegate: Rectangle {
                                required property var modelData
                                height: Theme.space(26)
                                width: pwrRow.implicitWidth + Theme.space(12)
                                radius: Theme.cornerRadius
                                color: pwrMouse.containsMouse
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                                    : Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.06)
                                border.width: 1
                                border.color: pwrMouse.containsMouse
                                    ? Theme.accent
                                    : Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.10)

                                Row {
                                    id: pwrRow
                                    anchors.centerIn: parent
                                    spacing: Theme.space(4)

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        textFormat: Text.PlainText
                                        text: modelData.icon
                                        color: pwrMouse.containsMouse ? Theme.accent : Theme.foreground
                                        font.family: Theme.iconFontFamily
                                        font.pixelSize: Theme.font.caption
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        textFormat: Text.PlainText
                                        text: modelData.label
                                        color: Theme.foreground
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.font.caption
                                    }
                                }

                                MouseArea {
                                    id: pwrMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        var cmd = modelData.cmd
                                        root.dismiss()
                                        Quickshell.execDetached(cmd)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
