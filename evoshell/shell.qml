//@ pragma IconTheme evo-current

import QtQuick
import QtQml.Models
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.commons
import "pluginManifest.js" as PluginManifest

ShellRoot {
    id: shell

    readonly property string home: Quickshell.env("HOME")
    readonly property string shellDir: Quickshell.shellDir
    readonly property string configDir: {
        var env = Quickshell.env("EVOSHELL_CONFIG")
        if (env && String(env).trim() !== "")
            return String(env).trim()
        return home + "/.config/evoshell"
    }
    readonly property string defaultConfigPath: shell.shellDir + "/shell.json"
    readonly property string evoshellBin: Quickshell.env("EVOSHELL_BIN") || (home + "/.local/lib/evoshell/bin")
    readonly property string evoBin: home + "/.local/bin/evo"
    readonly property string stateDir: Util.stateDir(home)
    readonly property string cacheDir: Util.cacheDir(home)

    readonly property var builtinShellConfig: ({
        version: 1,
        idle: { lock: 900 },
        notifications: {
            durationMs: 3000
        },
        bar: {
            id: "evo.bar",
            position: "bottom",
            layout: {
                left: [{ id: "evo.sys.menu" }],
                center: [{ id: "evo.clock", format: "ddd d HH:mm" }],
                right: [{ id: "evo.now-playing" }, { id: "evo.tray" }]
            }
        },
        dashboards: {
            openOnStart: []
        }
    })

    readonly property string pluginOverlayPath: configDir + "/modules/manifest.json"
    property var pluginOverlay: ({})
    // Raw `evo-modules list` output: { id: { dir, manifest } }.
    property var discoveredRaw: ({})
    property bool pluginsDiscovered: false
    readonly property var disabledPlugins: shellConfig && Array.isArray(shellConfig.disabledPlugins)
        ? shellConfig.disabledPlugins : []
    readonly property var discoveredPlugins: PluginManifest.discoveredTable(discoveredRaw, disabledPlugins)

    readonly property var pluginTable: PluginManifest.mergePlugins(PluginManifest.plugins, pluginOverlay, discoveredPlugins)
    readonly property var panelPluginIdsList: PluginManifest.mergePanelPluginIds(PluginManifest.panelPluginIds, pluginOverlay, discoveredPlugins)
    readonly property var allDashboardIds: PluginManifest.mergeDashboardIds(PluginManifest.dashboardIds, pluginOverlay, discoveredPlugins)
    readonly property var extensionDashboardIds: PluginManifest.extensionDashboardIds(PluginManifest.dashboardIds, pluginOverlay, discoveredPlugins)
    readonly property var extensionStartupDashboards: PluginManifest.extensionStartupDashboards(PluginManifest.dashboardIds, pluginOverlay, discoveredPlugins)
    readonly property var extensionSystemMenuPanels: PluginManifest.systemMenuPanelEntries(home, pluginOverlay, discoveredRaw)
    readonly property var discoveredBarWidgetIds: PluginManifest.discoveredBarWidgets(discoveredPlugins)

    // Shared by every bar host so plugin widgets register once.
    readonly property var barWidgetRegistry: sharedBarWidgetRegistry
    // Live bar host instance (evo.bar or a plugin of kind "bar").
    readonly property var bar: barLoader.item
    readonly property string defaultBarId: "evo.bar"
    readonly property string activeBarId: {
        var id = barConfig && barConfig.id ? String(barConfig.id) : ""
        var meta = id ? pluginTable[id] : null
        if (meta && (meta.barPath || (meta.path && PluginManifest.hasKind(meta, "bar"))))
            return id
        return defaultBarId
    }
    readonly property var extensionTrayWidgets: PluginManifest.extensionTrayWidgets(pluginOverlay)
    readonly property var trayWidgetOrder: PluginManifest.resolveTrayWidgetOrder(
        pluginOverlay,
        shellConfig && shellConfig.bar && Array.isArray(shellConfig.bar.barWidgetOrder)
            && shellConfig.bar.barWidgetOrder.length > 0
            ? shellConfig.bar.barWidgetOrder
            : shellConfig && shellConfig.bar && Array.isArray(shellConfig.bar.trayWidgetOrder)
                ? shellConfig.bar.trayWidgetOrder : null)
    readonly property var trayWidgetSettingsOrder: trayWidgetOrder

    property var shellConfig: builtinShellConfig
    property var _lastGoodShellConfig: builtinShellConfig
    property var barConfig: builtinShellConfig.bar
    // The last config written from the shell. A late file read must not
    // restore the previous bar output while this is set.
    property var writtenShellConfig: null
    property string writtenShellText: ""
    property bool defaultConfigReady: false
    property string _barLoaderKey: ""
    property bool _barReloadPending: false
    property var _services: ({})
    property var openPanelIds: ({})
    property var panelLoaders: ({})
    property var dashboardLoaders: ({})
    property var pendingPayloads: ({})
    property var pendingDashboardOpenIds: ({})
    property var popupAnchorItem: null
    property var popupAnchorWindow: null
    property string hoverPanelId: ""
    property string pendingHoverId: ""
    property var pendingHoverItem: null
    property var pendingHoverWindow: null
    property var hoverPanelData: ({})
    property string peekHoverId: ""
    property var pinnedHoverPanelIds: ({})

    function isHoverPanelPinned(id) {
        var pluginId = canonicalPluginId(id)
        return pinnedHoverPanelIds[pluginId] === true
    }

    function pinHoverPanel(id) {
        var pluginId = canonicalPluginId(id)
        var next = ({})
        for (var k in pinnedHoverPanelIds)
            next[k] = pinnedHoverPanelIds[k]
        next[pluginId] = true
        pinnedHoverPanelIds = next
        hoverHideTimer.stop()
        peekHideTimer.stop()
    }

    function unpinHoverPanel(id) {
        var pluginId = canonicalPluginId(id)
        if (!pinnedHoverPanelIds[pluginId])
            return
        var next = ({})
        for (var k in pinnedHoverPanelIds) {
            if (k !== pluginId)
                next[k] = pinnedHoverPanelIds[k]
        }
        pinnedHoverPanelIds = next
    }

    function toggleHoverPanelPinFromBar(id) {
        var pluginId = canonicalPluginId(id)
        if (!pluginId || !isPluginOpen(pluginId))
            return false
        if (hoverPanelId !== pluginId && !isHoverPanelPinned(pluginId))
            return false
        hoverHideTimer.stop()
        peekHideTimer.stop()
        return invokeIfLoaded(pluginId, "togglePin", null)
    }

    function setHoverPanelData(key, json) {
        var id = String(key || "")
        if (!id || !Util.isPlainObject(json))
            return
        var next = ({})
        for (var k in hoverPanelData)
            next[k] = hoverPanelData[k]
        next[id] = json
        hoverPanelData = next
    }

    function hoverPanelDataFor(key) {
        var id = String(key || "")
        if (!id)
            return null
        return hoverPanelData[id] || null
    }

    FileView {
        id: defaultConfigFile
        path: shell.defaultConfigPath
        watchChanges: true
        printErrors: false
        onLoaded: {
            shell.defaultConfigReady = true
            shell.applyShellConfig()
        }
        onLoadFailed: {
            shell.defaultConfigReady = true
            shell.applyShellConfig()
        }
        onFileChanged: reload()
    }

    FileView {
        id: pluginOverlayFile
        path: shell.pluginOverlayPath
        watchChanges: true
        printErrors: false
        onLoaded: shell.applyPluginOverlay()
        onLoadFailed: shell.applyPluginOverlay()
        onFileChanged: reload()
    }

    function applyPluginOverlay() {
        var next = ({})
        var text = pluginOverlayFile.text()
        if (String(text || "").trim()) {
            try {
                var parsed = JSON.parse(text)
                if (Util.isPlainObject(parsed))
                    next = parsed
            } catch (e) {
                console.warn("plugin overlay parse failed:", String(e))
            }
        }
        pluginOverlay = next
        if (defaultConfigReady)
            scheduleStartupDashboards()
    }

    function parseShellConfig(text) {
        if (!String(text || "").trim())
            return null
        try {
            var parsed = JSON.parse(text)
            if (Util.isPlainObject(parsed) && parsed.version === 1)
                return parsed
        } catch (e) {}
        return null
    }

    function commitShellConfig(merged, scheduleDashboards) {
        if (merged && merged.version === 1) {
            shellConfig = merged
            _lastGoodShellConfig = merged
        } else {
            shellConfig = _lastGoodShellConfig || builtinShellConfig
        }
        barConfig = Util.isPlainObject(shellConfig.bar) ? shellConfig.bar : builtinShellConfig.bar
        syncServices()
        reloadBar()
        if (scheduleDashboards && defaultConfigReady)
            scheduleStartupDashboards()
    }

    function applyShellConfig() {
        if (writtenShellConfig && String(defaultConfigFile.text() || "") !== writtenShellText) {
            commitShellConfig(writtenShellConfig, false)
            return
        }
        writtenShellConfig = null
        writtenShellText = ""
        var merged = Util.deepMerge(builtinShellConfig, {})
        var repo = parseShellConfig(defaultConfigFile.text())
        if (repo)
            merged = Util.deepMerge(merged, repo)
        commitShellConfig(merged, true)
    }

    function scheduleStartupDashboards() {
        startupDashboardTimer.restart()
    }

    function pluginUrl(metaOrPath, key) {
        if (typeof metaOrPath === "string")
            return shellDir + "/" + metaOrPath
        if (!metaOrPath)
            return ""
        var rel = metaOrPath[key || "path"]
        if (!rel)
            return ""
        if (metaOrPath.dir)
            return Util.fileUrl(metaOrPath.dir + "/" + rel)
        return shellDir + "/" + rel
    }

    function pluginDir(id) {
        var meta = pluginTable[String(id || "")]
        return meta && meta.dir ? String(meta.dir) : ""
    }

    function syncServices() {
        for (var id in pluginTable) {
            var meta = pluginTable[id]
            if (!PluginManifest.hasKind(meta, "service")) continue
            if (_services[id]) continue
            if (!pluginsDiscovered && meta.dir) continue
            if (isProvidedByPlugin(id)) continue
            ensureService(id, meta)
        }
    }

    function ensureService(id, meta) {
        var url = pluginUrl(meta, meta.servicePath ? "servicePath" : "path")
        var comp = Qt.createComponent(url, Component.PreferSynchronous)
        if (comp.status !== Component.Ready) {
            console.warn("service load failed", id, comp.errorString())
            return
        }
        var inst = comp.createObject(serviceHost, { shell: shell })
        if (!inst) return
        var next = ({})
        for (var k in _services) next[k] = _services[k]
        next[id] = inst
        _services = next
    }

    function serviceFor(id) {
        var key = String(id)
        if (key === "evo.player")
            key = "evo.panels.player.monitor"
        if (_services[key])
            return _services[key]
        // A plugin manifest may declare "provides": ["evo.sys.notifications"] to stand in for a built-in.
        for (var pid in _services) {
            var meta = pluginTable[pid]
            var provides = meta && meta.manifest && meta.manifest.provides
            if (Array.isArray(provides) && provides.indexOf(key) >= 0)
                return _services[pid]
        }
        return null
    }

    function isProvidedByPlugin(id) {
        for (var pid in discoveredPlugins) {
            if (pid === id)
                continue
            var meta = discoveredPlugins[pid]
            var provides = meta && meta.manifest && meta.manifest.provides
            if (Array.isArray(provides) && provides.indexOf(id) >= 0)
                return true
        }
        return false
    }

    function persistShellConfig(next) {
        var text = JSON.stringify(next, null, 2) + "\n"
        // Kept until FileView's text matches, so a read that finishes late
        // cannot put the bar back on the previous output.
        writtenShellText = text
        writtenShellConfig = next
        defaultConfigFile.setText(text)
    }

    // Mutate a copy of the effective config and write it back to shell.json.
    // The write is atomic, so the file watch usually fires while the save is
    // still running and FileView skips the reload. Apply the copy here or the
    // bar keeps the previous output and edge.
    function mutateShellConfig(mutator) {
        var copy = Util.cloneJson(shellConfig || builtinShellConfig)
        mutator(copy)
        if (!Util.isPlainObject(copy))
            copy = {}
        copy.version = 1
        persistShellConfig(copy)
        Qt.callLater(shell.applyWrittenShellConfig)
    }

    function applyWrittenShellConfig() {
        if (!writtenShellConfig)
            return
        commitShellConfig(writtenShellConfig, false)
    }

    // Replace the inline settings of the first bar layout entry with this id.
    function updateEntryInline(moduleName, settings) {
        var id = String(moduleName || "")
        mutateShellConfig(function(config) {
            var layout = config.bar && config.bar.layout ? config.bar.layout : null
            if (!layout)
                return
            var sections = ["left", "center", "right"]
            for (var s = 0; s < sections.length; s++) {
                var arr = layout[sections[s]] || []
                for (var i = 0; i < arr.length; i++) {
                    if (arr[i] && String(arr[i].id) === id) {
                        var next = { id: id }
                        for (var k in settings)
                            if (k !== "id") next[k] = settings[k]
                        arr[i] = next
                        return
                    }
                }
            }
        })
    }

    function applyDiscoveredPlugins(text) {
        var next = ({})
        try {
            var parsed = JSON.parse(String(text || "").trim() || "{}")
            if (Util.isPlainObject(parsed))
                next = parsed
        } catch (e) {
            console.warn("plugin discovery parse failed:", String(e))
        }
        discoveredRaw = next
        pluginsDiscovered = true
        registerPluginBarWidgets()
        syncServices()
        reloadBar()
        if (defaultConfigReady)
            scheduleStartupDashboards()
    }

    function registerPluginBarWidgets() {
        var ids = discoveredBarWidgetIds
        for (var i = 0; i < ids.length; i++) {
            var id = ids[i]
            var meta = pluginTable[id]
            if (!meta || sharedBarWidgetRegistry.has(id))
                continue
            var comp = Qt.createComponent(pluginUrl(meta, "barWidgetPath"), Component.PreferSynchronous)
            if (comp.status === Component.Error) {
                console.warn("bar widget load failed", id, comp.errorString())
                continue
            }
            var bw = meta.manifest && meta.manifest.barWidget ? meta.manifest.barWidget : {}
            sharedBarWidgetRegistry.register(id, comp, {
                displayName: bw.displayName || (meta.manifest && meta.manifest.name) || id,
                defaults: bw.defaults || {},
                pluginDir: meta.dir
            })
        }
    }

    Process {
        id: discoveryProc
        command: ["bash", shell.shellDir + "/bin/evo-modules", "list"]
        environment: ({ EVOSHELL_ROOT: shell.shellDir, EVOSHELL_CONFIG: shell.configDir })
        stdout: StdioCollector {
            onStreamFinished: shell.applyDiscoveredPlugins(text)
        }
        stderr: StdioCollector {
            onStreamFinished: if (String(text || "").trim()) console.warn(String(text).trim())
        }
    }

    BarWidgetRegistry { id: sharedBarWidgetRegistry }

    function playerDisplayArtReady(trackPath, artPath) {
        var loader = dashboardLoaderFor("evo.panels.player")
        if (!loader || !loader.item || typeof loader.item.applyDisplayArt !== "function")
            return
        loader.item.applyDisplayArt(trackPath, artPath)
    }

    function registerDashboardLoader(id, loader) {
        var pluginId = canonicalPluginId(id)
        var next = ({})
        for (var k in dashboardLoaders)
            next[k] = dashboardLoaders[k]
        next[pluginId] = loader
        dashboardLoaders = next
    }

    function canonicalPluginId(id) {
        var pluginId = String(id || "")
        // evoplayer still asks the shell to toggle evo.player.
        if (pluginId === "evo.player")
            return "evo.panels.player"
        return pluginId
    }

    function dashboardLoaderFor(id) {
        var pluginId = canonicalPluginId(id)
        if (dashboardLoaders[pluginId])
            return dashboardLoaders[pluginId]
        if (pluginId === "evo.panels.player") return playerLoader
        return null
    }

    function ensureDashboardLoader(pluginId) {
        var loader = dashboardLoaderFor(pluginId)
        if (!loader)
            return false
        var meta = pluginTable[pluginId]
        if (!meta)
            return false
        if (!loader.active || loader.source === "") {
            loader.source = shell.pluginUrl(meta)
            loader.active = true
        }
        return true
    }

    function pinKindForDashboard(id) {
        return PluginManifest.dashboardPinKind(canonicalPluginId(id), pluginOverlay)
    }

    function openDashboardOnly(pluginId) {
        return requestDashboardOpen(pluginId)
    }

    function revealDashboard(pluginId) {
        return requestDashboardOpen(pluginId)
    }

    function requestDashboardOpen(pluginId) {
        var meta = pluginTable[pluginId]
        if (!PluginManifest.hasKind(meta, "dashboard"))
            return false

        var next = ({})
        for (var k in pendingDashboardOpenIds)
            next[k] = pendingDashboardOpenIds[k]
        next[pluginId] = true
        pendingDashboardOpenIds = next

        if (!ensureDashboardLoader(pluginId))
            return false
        var dash = dashboardLoaderFor(pluginId)
        if (dash && dash.item)
            fulfillDashboardOpen(pluginId, dash.item)
        return true
    }

    function fulfillDashboardOpen(pluginId, item) {
        if (!pendingDashboardOpenIds[pluginId] || !item
                || typeof item.open !== "function")
            return

        var next = ({})
        for (var k in pendingDashboardOpenIds) {
            if (k !== pluginId)
                next[k] = pendingDashboardOpenIds[k]
        }
        pendingDashboardOpenIds = next
        item.open()
    }

    function startupDashboardIds() {
        var cfg = shellConfig && shellConfig.dashboards
        if (!Util.isPlainObject(cfg))
            return []
        var ids = cfg.openOnStart
        if (!Array.isArray(ids))
            return []
        return ids
    }

    function orderedStartupDashboardIds() {
        var ids = startupDashboardIds()
        var ordered = []
        var playerId = ""
        for (var i = 0; i < ids.length; i++) {
            var id = canonicalPluginId(ids[i])
            if (!id)
                continue
            if (id === "evo.panels.player")
                playerId = id
            else
                ordered.push(id)
        }
        if (playerId)
            ordered.push(playerId)
        return ordered
    }

    function openStartupDashboards() {
        var ids = orderedStartupDashboardIds()
        for (var i = 0; i < ids.length; i++) {
            var id = ids[i]
            if (id === "evo.panels.player") {
                Qt.callLater(function() {
                    var dash = dashboardLoaderFor("evo.panels.player")
                    if (dash && dash.item && dash.item.opened === true)
                        return
                    requestDashboardOpen("evo.panels.player")
                })
                continue
            }
            var dash = dashboardLoaderFor(id)
            if (dash && dash.item && dash.item.opened === true)
                continue
            requestDashboardOpen(id)
        }
    }

    function payloadView(payloadJson) {
        try {
            var payload = JSON.parse(payloadJson || "{}")
            return String(payload.view || "")
        } catch (e) {
            return ""
        }
    }

    function redirectLauncherTarget(id, payloadJson) {
        var pluginId = canonicalPluginId(id)
        var payload = payloadJson || ""
        var view = payloadView(payload)
        if (pluginId === "evo.sys.settings") {
            pluginId = "evo.sys.menu"
            if (!payload)
                payload = "{\"view\":\"looks\"}"
        } else if (pluginId === "evo.sys.themes") {
            pluginId = "evo.sys.menu"
            if (!payload)
                payload = "{\"view\":\"themes\"}"
        } else if (pluginId === "evo.sys.wallpaper") {
            pluginId = "evo.sys.menu"
            if (!payload)
                payload = "{\"view\":\"wallpapers\"}"
        } else if (pluginId === "evo.side.clipboard") {
            pluginId = "evo.sys.clipboard"
            if (!payload)
                payload = "{\"view\":\"clipboard\"}"
        } else if (pluginId === "evo.sys.menu" && (view === "clipboard" || view === "emoji")) {
            pluginId = "evo.sys.clipboard"
        }
        return { id: pluginId, payload: payload }
    }

    function summon(id, payloadJson) {
        var redirected = redirectLauncherTarget(id, payloadJson)
        var pluginId = redirected.id
        payloadJson = redirected.payload
        var dash = dashboardLoaderFor(pluginId)
        if (dash)
            return requestDashboardOpen(pluginId)
        var meta = pluginTable[pluginId]
        if (!meta) return false
        if (PluginManifest.hasKind(meta, "menu") || PluginManifest.hasKind(meta, "panel")) {
            var next = ({})
            for (var k in openPanelIds) next[k] = openPanelIds[k]
            next[pluginId] = true
            openPanelIds = next
            var pending = ({})
            for (var p in pendingPayloads) pending[p] = pendingPayloads[p].slice()
            var queue = pending[pluginId] || []
            queue.push(payloadJson || "")
            pending[pluginId] = queue
            pendingPayloads = pending
            deliverIfLoaded(pluginId)
            return true
        }
        if (bar && typeof bar.summonBarWidget === "function")
            return bar.summonBarWidget(pluginId) === true
        return false
    }

    function hide(id) {
        var pluginId = redirectLauncherTarget(id, "").id
        unpinHoverPanel(pluginId)
        var dash = dashboardLoaderFor(pluginId)
        if (dash && dash.item && typeof dash.item.close === "function") {
            dash.item.close()
            return true
        }
        if (hoverPanelId === pluginId) {
            hoverPanelId = ""
            popupAnchorItem = null
            popupAnchorWindow = null
        }
        if (bar && typeof bar.findPanelWidget === "function" && bar.findPanelWidget(pluginId)) {
            bar.hideBarWidget(pluginId)
            return true
        }
        if (!openPanelIds[pluginId] && !isPluginOpen(pluginId)) return true
        var next = ({})
        for (var k in openPanelIds) if (k !== pluginId) next[k] = openPanelIds[k]
        openPanelIds = next
        invokeIfLoaded(pluginId, "close", null)
        return true
    }

    function peekHoverPanel(id, item, barPanel, durationMs) {
        var pluginId = canonicalPluginId(id)
        hoverShowTimer.stop()
        hoverHideTimer.stop()
        pendingHoverId = ""
        pendingHoverItem = null
        pendingHoverWindow = null
        var previous = hoverPanelId
        if (previous && previous !== pluginId && !isHoverPanelPinned(previous))
            hide(previous)
        hoverPanelId = pluginId
        peekHoverId = pluginId
        popupAnchorItem = item
        popupAnchorWindow = barPanel
        if (!isPluginOpen(pluginId))
            summon(pluginId, "")
        peekHideTimer.interval = durationMs > 0 ? durationMs : 2200
        peekHideTimer.restart()
    }

    function clearPeekHover() {
        var id = peekHoverId
        if (!id)
            return
        peekHoverId = ""
        peekHideTimer.stop()
        if (hoverPanelId === id) {
            hide(id)
            hoverPanelId = ""
            popupAnchorItem = null
            popupAnchorWindow = null
        }
    }

    function openBarPanelFromClick(id, item, barPanel) {
        var pluginId = canonicalPluginId(id)
        if (!pluginId)
            return false
        hoverShowTimer.stop()
        hoverHideTimer.stop()
        peekHideTimer.stop()
        peekHoverId = ""
        pendingHoverId = ""
        pendingHoverItem = null
        pendingHoverWindow = null
        if (hoverPanelId === pluginId || isPluginOpen(pluginId)) {
            hide(pluginId)
            return true
        }
        if (bar && typeof bar.requestPopout === "function")
            bar.requestPopout(null)
        var previous = hoverPanelId
        if (previous && previous !== pluginId)
            hide(previous)
        hoverPanelId = pluginId
        popupAnchorItem = item
        popupAnchorWindow = barPanel
        pinHoverPanel(pluginId)
        summon(pluginId, "")
        return true
    }

    function hoverEnter(id, item, barPanel) {
        var pluginId = canonicalPluginId(id)
        peekHideTimer.stop()
        peekHoverId = ""
        hoverHideTimer.stop()
        pendingHoverId = pluginId
        pendingHoverItem = item
        pendingHoverWindow = barPanel
        if (hoverPanelId === pluginId) {
            popupAnchorItem = item
            popupAnchorWindow = barPanel
            return
        }
        hoverShowTimer.restart()
    }

    function hoverLeave(id) {
        var pluginId = canonicalPluginId(id)
        if (pluginId === pendingHoverId) {
            hoverShowTimer.stop()
            pendingHoverId = ""
            pendingHoverItem = null
            pendingHoverWindow = null
        }
        if (pluginId === hoverPanelId && !isHoverPanelPinned(pluginId))
            hoverHideTimer.restart()
    }

    function popupHoverEnter() {
        hoverHideTimer.stop()
        hoverShowTimer.stop()
        peekHideTimer.stop()
        peekHoverId = ""
    }

    function popupHoverLeave() {
        if (hoverPanelId && !isHoverPanelPinned(hoverPanelId))
            hoverHideTimer.restart()
    }

    function applyPendingHover() {
        var pluginId = pendingHoverId
        if (!pluginId)
            return
        var item = pendingHoverItem
        var win = pendingHoverWindow
        var previous = hoverPanelId
        pendingHoverId = ""
        pendingHoverItem = null
        pendingHoverWindow = null
        if (previous && previous !== pluginId && !isHoverPanelPinned(previous))
            hide(previous)
        hoverPanelId = pluginId
        popupAnchorItem = item
        popupAnchorWindow = win
        summon(pluginId, "")
    }

    function clearHoverPanel() {
        hoverShowTimer.stop()
        hoverHideTimer.stop()
        peekHideTimer.stop()
        peekHoverId = ""
        if (hoverPanelId && !isHoverPanelPinned(hoverPanelId))
            hide(hoverPanelId)
        hoverPanelId = ""
        pendingHoverId = ""
        pendingHoverItem = null
        pendingHoverWindow = null
        popupAnchorItem = null
        popupAnchorWindow = null
    }

    Timer {
        id: hoverShowTimer
        interval: 90
        repeat: false
        onTriggered: shell.applyPendingHover()
    }

    Timer {
        id: hoverHideTimer
        interval: 220
        repeat: false
        onTriggered: shell.clearHoverPanel()
    }

    Timer {
        id: peekHideTimer
        interval: 2200
        repeat: false
        onTriggered: shell.clearPeekHover()
    }

    function toggle(id, payloadJson) {
        var redirected = redirectLauncherTarget(id, payloadJson)
        var pluginId = redirected.id
        payloadJson = redirected.payload
        var dash = dashboardLoaderFor(pluginId)
        if (dash && dash.item) {
            if (dash.item.opened) {
                if (typeof dash.item.close === "function")
                    dash.item.close()
                return true
            }
            revealDashboard(pluginId)
            return true
        }
        if (isPluginOpen(pluginId)) {
            var loader = panelLoaders[pluginId]
            if (payloadJson && loader && loader.item && typeof loader.item.reopen === "function") {
                if (loader.item.reopen(payloadJson))
                    return true
            }
            return hide(pluginId)
        }
        return summon(pluginId, payloadJson)
    }

    function isPluginOpen(id) {
        var pluginId = canonicalPluginId(id)
        var dash = dashboardLoaderFor(pluginId)
        if (dash && dash.item && dash.item.opened !== undefined)
            return dash.item.opened === true
        var loader = panelLoaders[pluginId]
        if (loader && loader.item && loader.item.opened !== undefined) return loader.item.opened === true
        if (bar && typeof bar.isBarWidgetOpen === "function" && bar.findPanelWidget(pluginId))
            return bar.isBarWidgetOpen(pluginId) === true
        return openPanelIds[pluginId] === true
    }

    function invokeIfLoaded(id, method, arg) {
        var loader = panelLoaders[String(id)]
        if (!loader || !loader.item || typeof loader.item[method] !== "function") return false
        try { loader.item[method](arg) } catch (e) { console.warn("invoke failed", id, method, e) }
        return true
    }

    function deliverIfLoaded(id) {
        var loader = panelLoaders[id]
        if (!loader || !loader.item) return
        var queue = pendingPayloads[id]
        if (!Array.isArray(queue) || queue.length === 0) return
        if (typeof loader.item.open !== "function") return
        for (var i = 0; i < queue.length; i++) loader.item.open(queue[i])
        var cleared = ({})
        for (var p in pendingPayloads) if (p !== id) cleared[p] = pendingPayloads[p]
        pendingPayloads = cleared
    }

    function registerPanelLoader(id, loader) {
        var next = ({})
        for (var k in panelLoaders) next[k] = panelLoaders[k]
        next[id] = loader
        panelLoaders = next
        deliverIfLoaded(id)
    }

    function reloadBar() {
        if (!pluginsDiscovered)
            return
        var key = JSON.stringify({
            id: activeBarId,
            output: barConfig && barConfig.output ? String(barConfig.output) : "",
            position: barConfig && barConfig.position ? String(barConfig.position) : ""
        })
        if (barLoader.item && "barConfig" in barLoader.item && key === _barLoaderKey) {
            barLoader.item.barConfig = shell.barConfig
            return
        }
        if (_barReloadPending && key === _barLoaderKey)
            return
        _barLoaderKey = key
        _barReloadPending = true
        if (barLoader.active || barLoader.source !== "") {
            barLoader.active = false
            barLoader.source = ""
        }
        barReloadTimer.restart()
    }

    function applyBarReload() {
        _barReloadPending = false
        var meta = shell.pluginTable[shell.activeBarId]
        barLoader.source = shell.pluginUrl(meta, meta && meta.barPath ? "barPath" : "path")
        barLoader.active = true
    }

    Timer {
        id: barReloadTimer
        interval: 0
        repeat: false
        onTriggered: shell.applyBarReload()
    }

    Timer {
        id: startupDashboardTimer
        interval: 300
        repeat: false
        onTriggered: shell.openStartupDashboards()
    }

    Item { id: serviceHost; visible: false }

    Loader {
        id: barLoader
        active: false
        onLoaded: {
            if (!item) return
            shell._barReloadPending = false
            if ("shell" in item) item.shell = shell
            if ("barWidgetRegistry" in item) item.barWidgetRegistry = shell.barWidgetRegistry
            if ("barConfig" in item) item.barConfig = shell.barConfig
        }
        onActiveChanged: {
            if (!active)
                shell._barReloadPending = false
        }
        onStatusChanged: {
            if (status === Loader.Error) {
                shell._barReloadPending = false
                console.warn("bar load error:", String(barLoader.errorString))
            }
        }
    }

    Instantiator {
        id: extensionDashboardInstantiator
        model: shell.extensionDashboardIds

        delegate: Loader {
            required property string modelData
            readonly property string dashId: modelData
            active: false
            visible: false
            onLoaded: {
                if (item && "shell" in item) item.shell = shell
                shell.fulfillDashboardOpen(dashId, item)
            }
            onStatusChanged: {
                if (status === Loader.Error)
                    console.warn("dashboard load error:", dashId, String(errorString))
            }
            Component.onCompleted: {
                var meta = shell.pluginTable[dashId]
                if (meta)
                    source = shell.pluginUrl(meta)
                shell.registerDashboardLoader(dashId, this)
            }
        }
    }

    Loader {
        id: playerLoader
        active: false
        visible: false
        onLoaded: {
            if (item && "shell" in item) item.shell = shell
            shell.registerDashboardLoader("evo.panels.player", playerLoader)
            shell.fulfillDashboardOpen("evo.panels.player", item)
        }
        onStatusChanged: {
            if (status === Loader.Error) console.warn("player load error:", String(playerLoader.errorString))
        }
    }

    Component.onCompleted: {
        discoveryProc.running = true
        Quickshell.execDetached(["bash", evoshellBin + "/evo-hyprland", "apply-wallpaper"])
        applyPluginOverlay()
        var playerMeta = pluginTable["evo.panels.player"]
        if (playerMeta)
            playerLoader.source = shell.pluginUrl(playerMeta)
        applyShellConfig()
    }

    Instantiator {
        model: shell.panelPluginIdsList

        delegate: Loader {
            required property string modelData
            active: (shell.pluginTable[modelData] && shell.pluginTable[modelData].keepLoaded) || shell.openPanelIds[modelData] === true
            source: shell.pluginUrl(shell.pluginTable[modelData])
            onLoaded: {
                if (item && "shell" in item) item.shell = shell
                shell.registerPanelLoader(modelData, this)
                if (item && "pluginId" in item) item.pluginId = modelData
            }
            onActiveChanged: if (!active) shell.registerPanelLoader(modelData, this)
        }
    }

    function toggleSystemMenu() {
        return toggle("evo.sys.menu", "{}")
    }

    GlobalShortcut {
        appid: "evoshell"
        name: "systemMenu"
        description: "System menu"
        onPressed: shell.toggleSystemMenu()
    }

    IpcHandler {
        target: "shell"

        function ping(): string { return "ok" }

        function summon(id: string, payloadJson: string): string {
            return shell.summon(id, payloadJson) ? "ok" : "unknown"
        }

        function hide(id: string): string {
            shell.hide(id)
            return "ok"
        }

        function toggle(id: string, payloadJson: string): string {
            shell.toggle(id, payloadJson || "")
            return "ok"
        }

        function toggleSystemMenu(): string {
            shell.toggleSystemMenu()
            return "ok"
        }

        function openDashboard(id: string): string {
            return shell.openDashboardOnly(id) ? "ok" : "unknown"
        }

        function call(id: string, method: string, arg: string): string {
            var svc = shell.serviceFor(id)
            if (!svc || typeof svc[method] !== "function") return "unknown"
            try { return String(svc[method](arg)) } catch (e) { return "error:" + e }
        }

        function reloadConfig(): string {
            Quickshell.execDetached(Util.evoCommand(shell.home, ["system", "restart"]))
            return "ok"
        }

        function listPlugins(): string {
            return JSON.stringify(shell.pluginTable)
        }

        function discoveredPlugins(): string {
            return JSON.stringify(shell.discoveredRaw)
        }

    }

    Connections {
        target: Quickshell

        function onReloadCompleted() {
            Quickshell.inhibitReloadPopup()
        }

        function onReloadFailed() {
            Quickshell.inhibitReloadPopup()
        }
    }
}
