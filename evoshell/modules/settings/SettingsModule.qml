import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.commons
import "."

Item {
    id: root

    property var host: null
    property var shell: null
    property string menuFilterText: ""
    property int settingsKeyIndex: 0
    property var settingsNavItems: []

    readonly property string hyprScript: Util.evoshellScript(Quickshell.env("HOME"), shell, "evo-hyprland")
    readonly property string barScript: Util.evoshellScript(Quickshell.env("HOME"), shell, "evo-layout")
    readonly property string fontScript: Util.evoshellScript(Quickshell.env("HOME"), shell, "evo-font")

    property bool roundingOn: false
    property bool gapsOn: false
    property bool animationsOn: false
    property bool wallpaperAnimationsOn: true
    property bool windowMode: false
    property int activeOpacityPercent: 97
    property int inactiveOpacityPercent: 88
    property bool fieldsetRoundingOn: true
    property bool hyprReady: false
    property bool uiReady: false
    property bool fontReady: false
    property string fontFamily: Theme.fontFamily
    property var fontFamilies: []
    property var barModuleRows: []
    readonly property bool settingsBusy: hyprToggleProc.running || hyprSetProc.running
        || uiToggleProc.running || fontSetProc.running
    readonly property bool active: host && host.opened
        && (host.activeModule === "settings" || host.settingsEmbedded === true)

    Keys.onEscapePressed: {
        if (root.focusInTextInput()) {
            root.releaseTextFocus()
            return
        }
        if (host)
            host.dismiss()
    }

    function focusInTextInput() {
        var item = root.activeFocusItem
        while (item) {
            if (item instanceof TextInput || item instanceof TextField)
                return true
            item = item.parent
        }
        return false
    }

    function isEffectivelyVisible(item) {
        var node = item
        while (node) {
            if (node.visible === false || node.opacity === 0)
                return false
            node = node.parent
        }
        return true
    }

    function collectSettingsNavItems(item, out) {
        if (!item)
            return
        if (item.enabled !== false && root.isEffectivelyVisible(item)) {
            if (item.settingsNavInput !== undefined)
                out.push({ kind: "input", target: item, input: item.settingsNavInput })
            else if (item.settingsNavActivate === true && item.keyboardSelected !== undefined)
                out.push({ kind: "activate", target: item })
            else if (typeof item.toggled === "function" && item.keyboardSelected !== undefined)
                out.push({ kind: "toggle", target: item })
            else if (typeof item.valueCommitted === "function" && item.maximum !== undefined)
                out.push({ kind: "slider", target: item })
        }
        var kids = item.children
        if (!kids)
            return
        for (var i = 0; i < kids.length; i++)
            root.collectSettingsNavItems(kids[i], out)
    }

    function currentSettingsNavEntry() {
        var list = root.settingsNavItems
        if (!list || list.length === 0)
            return null
        var idx = Math.max(0, Math.min(root.settingsKeyIndex, list.length - 1))
        return list[idx]
    }

    function clearSettingsNavHighlights() {
        var list = root.settingsNavItems
        for (var i = 0; i < list.length; i++) {
            var target = list[i].target
            if (target && target.keyboardSelected !== undefined)
                target.keyboardSelected = false
        }
    }

    function releaseTextFocus() {
        if (!root.focusInTextInput())
            return
        var item = root.activeFocusItem
        if (item && item.focus !== undefined)
            item.focus = false
        if (host && typeof host.focusSearch === "function")
            host.focusSearch()
        else
            root.forceActiveFocus()
    }

    function activeTabContent() {
        return looksTab
    }

    function activeTabFlickable() {
        return looksTabScroll
    }

    function rebuildSettingsNav() {
        var out = []
        root.collectSettingsNavItems(root.activeTabContent(), out)
        root.clearSettingsNavHighlights()
        root.settingsNavItems = out
        if (root.settingsKeyIndex >= out.length)
            root.settingsKeyIndex = Math.max(0, out.length - 1)
        root.applySettingsKeyFocus()
    }

    function applySettingsKeyFocus() {
        root.clearSettingsNavHighlights()
        var entry = root.currentSettingsNavEntry()
        if (!entry)
            return
        if (entry.target && entry.target.keyboardSelected !== undefined)
            entry.target.keyboardSelected = true
        root.ensureSettingsNavVisible(entry.target)
    }

    function ensureSettingsNavVisible(target) {
        var flick = root.activeTabFlickable()
        if (!flick || !target)
            return
        var pos = target.mapToItem(flick.contentItem, 0, 0)
        var y = pos.y
        var bottom = y + target.height
        if (y < flick.contentY)
            flick.contentY = Math.max(0, y)
        else if (bottom > flick.contentY + flick.height)
            flick.contentY = Math.max(0, bottom - flick.height)
    }

    function moveSettingsFocus(delta) {
        root.releaseTextFocus()
        root.rebuildSettingsNav()
        var count = root.settingsNavItems.length
        if (count <= 0)
            return
        root.settingsKeyIndex = (root.settingsKeyIndex + delta + count) % count
        root.applySettingsKeyFocus()
    }

    function adjustSettingsNavHorizontal(delta) {
        if (root.focusInTextInput())
            return false
        root.rebuildSettingsNav()
        var entry = root.currentSettingsNavEntry()
        if (!entry || entry.kind !== "slider" || !entry.target || entry.target.enabled === false)
            return false
        var slider = entry.target
        var next = Math.max(slider.minimum, Math.min(slider.maximum, slider.value + delta * slider.step))
        if (next === slider.value)
            return true
        slider.dragValue = next
        slider.value = next
        slider.valueEdited(next)
        slider.valueCommitted(next)
        return true
    }

    function activateSettingsFocus() {
        root.rebuildSettingsNav()
        var entry = root.currentSettingsNavEntry()
        if (!entry || !entry.target || entry.target.enabled === false)
            return
        if (entry.kind === "toggle")
            entry.target.toggled()
        else if (entry.kind === "activate" && typeof entry.target.clicked === "function")
            entry.target.clicked()
        else if (entry.kind === "input" && entry.input)
            entry.input.forceActiveFocus()
    }

    onMenuFilterTextChanged: Qt.callLater(root.rebuildSettingsNav)

    function sectionFilterVisible(label) {
        var q = String(menuFilterText || "").trim().toLowerCase()
        if (!q)
            return true
        return String(label || "").toLowerCase().indexOf(q) >= 0
    }

    property var jsonJobs: []

    function runJsonScript(command, applyFn) {
        var key = JSON.stringify(command || [])
        if (jsonScriptProc.running && JSON.stringify(jsonScriptProc.command) === key)
            return
        for (var i = 0; i < jsonJobs.length; i++) {
            if (JSON.stringify(jsonJobs[i].command) === key)
                return
        }
        var jobs = jsonJobs.slice()
        jobs.push({ command: command, apply: applyFn })
        jsonJobs = jobs
        if (!jsonScriptProc.running)
            startNextJsonJob()
    }

    function startNextJsonJob() {
        if (jsonJobs.length === 0)
            return
        var job = jsonJobs[0]
        jsonScriptProc.applyFn = job.apply
        jsonScriptProc.command = job.command
        jsonScriptProc.running = true
    }

    function finishJsonJob(text) {
        var jobs = jsonJobs.slice()
        var job = jobs.shift()
        jsonJobs = jobs
        if (job && job.apply)
            job.apply(text)
        if (jsonJobs.length > 0)
            Qt.callLater(startNextJsonJob)
    }

    function refresh() {
        Theme.reloadLooks()
        runJsonScript(["bash", hyprScript, "get"], function(text) {
            root.parseHyprState(text)
            Theme.reloadLooks()
        })
        runJsonScript(["bash", barScript, "ui", "get"], function(text) { root.parseUiState(text) })
        runJsonScript(["bash", fontScript, "get"], function(text) { root.parseFontState(text) })
        runJsonScript(["bash", fontScript, "list"], function(text) { root.parseFontList(text) })
    }

    function setFontFamily(family) {
        var next = String(family || "").trim()
        if (!fontReady || settingsBusy || next === "" || next === root.fontFamily)
            return
        fontSetProc.family = next
        fontSetProc.running = true
    }

    function toggleHypr(key) {
        if (!hyprReady || settingsBusy) return
        hyprToggleProc.command = ["bash", root.hyprScript, "toggle", String(key)]
        hyprToggleProc.running = true
    }

    function setHyprOpacity(key, percent) {
        if (!hyprReady || settingsBusy) return
        hyprSetProc.key = key
        hyprSetProc.value = String(percent)
        hyprSetProc.running = true
    }

    function toggleFieldsetRounding() {
        if (!uiReady || settingsBusy) return
        uiToggleProc.running = true
    }

    function moduleHideKey(entry) {
        var id = String(entry && entry.id || "")
        if (!id)
            return ""
        if (entry.market)
            return id + ":" + String(entry.market)
        return id
    }

    function barModuleLabel(entry) {
        var id = String(entry && entry.id || "")
        var market = entry && entry.market ? String(entry.market).toUpperCase() : ""
        if (id === "evo.stocks" && market)
            return market
        if (id === "evo.notifications" || id === "evo.notification" || id === "evo.panels.notifications")
            return "Notifications"
        var meta = shell && shell.pluginTable ? shell.pluginTable[id] : null
        var manifest = meta && meta.manifest ? meta.manifest : null
        var widget = manifest && manifest.barWidget ? manifest.barWidget : null
        var name = widget && widget.displayName ? String(widget.displayName)
            : (manifest && manifest.name ? String(manifest.name) : id)
        if (name === "My Clock")
            return "Clock"
        return name
    }

    function hiddenBarModules() {
        var bar = shell && shell.barConfig ? shell.barConfig : null
        return bar && Array.isArray(bar.hidden) ? bar.hidden : []
    }

    function barModuleEnabled(key) {
        var hidden = root.hiddenBarModules()
        return hidden.indexOf(String(key || "")) < 0
    }

    function refreshBarModuleRows() {
        var flick = looksTabScroll
        var y = flick ? flick.contentY : 0
        root.barModuleRows = root.buildBarModuleRows()
        Qt.callLater(function() {
            if (flick)
                flick.contentY = Math.min(y, Math.max(0, flick.contentHeight - flick.height))
        })
    }

    function buildBarModuleRows() {
        var bar = shell && shell.barConfig ? shell.barConfig : null
        var layout = bar && bar.layout ? bar.layout : {}
        var sections = ["left", "center", "right"]
        var seen = ({})
        var rows = []
        for (var s = 0; s < sections.length; s++) {
            var entries = Array.isArray(layout[sections[s]]) ? layout[sections[s]] : []
            for (var i = 0; i < entries.length; i++) {
                var entry = entries[i]
                var key = root.moduleHideKey(entry)
                if (!key || seen[key])
                    continue
                seen[key] = true
                rows.push({
                    key: key,
                    label: root.barModuleLabel(entry),
                    enabled: root.barModuleEnabled(key)
                })
            }
        }
        return rows
    }

    function toggleBarModule(key) {
        var hideKey = String(key || "")
        if (!shell || typeof shell.mutateShellConfig !== "function" || !hideKey)
            return
        var enable = !root.barModuleEnabled(hideKey)
        shell.mutateShellConfig(function(config) {
            if (!Util.isPlainObject(config.bar))
                config.bar = {}
            var list = Array.isArray(config.bar.hidden) ? config.bar.hidden.slice() : []
            var idx = list.indexOf(hideKey)
            if (enable && idx >= 0)
                list.splice(idx, 1)
            if (!enable && idx < 0)
                list.push(hideKey)
            if (list.length === 0)
                delete config.bar.hidden
            else
                config.bar.hidden = list
        })
        root.refreshBarModuleRows()
    }

    function onActivated() {
        refresh()
        refreshBarModuleRows()
        Qt.callLater(function() {
            if (!(host && host.keepSearchFocus))
                root.forceActiveFocus()
            root.rebuildSettingsNav()
        })
    }

    onActiveChanged: {
        if (active && !(host && host.keepSearchFocus))
            Qt.callLater(function() { root.forceActiveFocus() })
    }

    onShellChanged: refreshBarModuleRows()
    Component.onCompleted: refreshBarModuleRows()

    Connections {
        target: root.shell
        enabled: root.shell !== null
        function onBarConfigChanged() { root.refreshBarModuleRows() }
        function onPluginTableChanged() { root.refreshBarModuleRows() }
    }

    function parseHyprState(raw) {
        try {
            var data = JSON.parse(String(raw || "{}"))
            root.roundingOn = data.roundingOn === true
            root.gapsOn = data.gapsOn === true
            root.animationsOn = data.animationsOn === true
            root.wallpaperAnimationsOn = data.wallpaperAnimationsOn !== false
            root.windowMode = data.windowMode === true
            root.activeOpacityPercent = Math.round(Number(data.activeOpacity || 0.97) * 100)
            root.inactiveOpacityPercent = Math.round(Number(data.inactiveOpacity || 0.88) * 100)
            root.hyprReady = true
        } catch (e) {
            root.hyprReady = false
        }
    }

    function parseUiState(raw) {
        try {
            var data = JSON.parse(String(raw || "{}"))
            root.fieldsetRoundingOn = data.fieldsetRounding !== false
            root.uiReady = true
        } catch (e) {
            root.uiReady = false
        }
    }

    function parseFontState(raw) {
        try {
            var data = JSON.parse(String(raw || "{}"))
            var family = String(data.family || "").trim()
            if (family !== "")
                root.fontFamily = family
            root.fontReady = family !== ""
        } catch (e) {
            root.fontReady = false
        }
    }

    function parseFontList(raw) {
        try {
            var data = JSON.parse(String(raw || "{}"))
            var families = Array.isArray(data.families) ? data.families : []
            var out = []
            for (var i = 0; i < families.length; i++) {
                var name = String(families[i] || "").trim()
                if (name !== "")
                    out.push(name)
            }
            root.fontFamilies = out
        } catch (e) {
            root.fontFamilies = []
        }
    }

    Process {
        id: jsonScriptProc
        property var applyFn: null
        stdout: StdioCollector {
            onStreamFinished: root.finishJsonJob(text)
        }
    }

    Process {
        id: hyprToggleProc
        stdout: StdioCollector {
            onStreamFinished: root.parseHyprState(text)
        }
        onExited: Theme.reloadLooks()
    }

    Process {
        id: hyprSetProc
        property string key: ""
        property string value: ""
        command: ["bash", root.hyprScript, "set", hyprSetProc.key, hyprSetProc.value]
        stdout: StdioCollector {
            onStreamFinished: root.parseHyprState(text)
        }
        onExited: Theme.reloadLooks()
    }

    Process {
        id: uiToggleProc
        command: ["bash", root.barScript, "ui", "toggle", "fieldsetRounding"]
        stdout: StdioCollector {
            onStreamFinished: root.parseUiState(text)
        }
        onExited: Theme.reloadUi()
    }

    Process {
        id: fontSetProc
        property string family: ""
        command: ["bash", root.fontScript, "set", "family", fontSetProc.family]
        stdout: StdioCollector {
            onStreamFinished: root.parseFontState(text)
        }
    }

    implicitHeight: parent && parent.height > 0 ? parent.height : looksTabScroll.implicitHeight
    implicitWidth: host && host.width > 0
        ? host.width
        : Theme.menuPanelWidth(Quickshell.screens.length > 0 ? Quickshell.screens[0].width : 1920)

    Flickable {
        id: looksTabScroll
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: looksTab.implicitHeight
        implicitHeight: looksTab.implicitHeight

        LooksTab {
            id: looksTab
            width: parent.width
            module: root
        }
    }
}
