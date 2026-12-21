import QtQuick
import Quickshell.Io
import qs.commons
import "pluginManifest.js" as PluginManifest

Item {
    id: root
    visible: false

    required property var shell
    required property string home
    required property string shellDir
    required property string configDir
    property var disabledPlugins: []

    readonly property string pluginOverlayPath: configDir + "/modules/manifest.json"
    property var pluginOverlay: ({})
    // Raw `evo-modules list` output: { id: { dir, manifest } }.
    property var discoveredRaw: ({})
    property bool pluginsDiscovered: false
    property var _services: ({})
    property var _failedServices: ({})
    property var _failedBarWidgets: ({})
    property string _discoveryStdout: ""

    readonly property var discoveredPlugins: PluginManifest.discoveredTable(discoveredRaw, disabledPlugins)
    readonly property var pluginTable: PluginManifest.mergePlugins(PluginManifest.plugins, pluginOverlay, discoveredPlugins)
    readonly property var panelPluginIdsList: PluginManifest.mergePanelPluginIds(pluginOverlay, discoveredPlugins)
    readonly property var dashboardIdsList: PluginManifest.mergeDashboardIds(PluginManifest.dashboardIds, pluginOverlay, discoveredPlugins)
    readonly property var extensionSystemMenuPanels: PluginManifest.systemMenuPanelEntries(home, pluginOverlay, discoveredRaw)
    readonly property var discoveredBarWidgetIds: PluginManifest.discoveredBarWidgets(discoveredPlugins)
    readonly property var barWidgetRegistry: sharedBarWidgetRegistry

    signal overlayApplied()
    signal discoveryFinished()

    BarWidgetRegistry { id: sharedBarWidgetRegistry }
    Item { id: serviceHost; visible: false }

    FileView {
        id: pluginOverlayFile
        path: root.pluginOverlayPath
        watchChanges: true
        printErrors: false
        onLoaded: root.applyPluginOverlay()
        onLoadFailed: root.applyPluginOverlay()
        onFileChanged: reload()
    }

    Process {
        id: discoveryProc
        command: ["bash", root.shellDir + "/bin/evo-modules", "list"]
        environment: ({ EVOSHELL_ROOT: root.shellDir, EVOSHELL_CONFIG: root.configDir })
        stdout: StdioCollector {
            onStreamFinished: root._discoveryStdout = String(text || "")
        }
        stderr: StdioCollector {
            onStreamFinished: if (String(text || "").trim()) console.warn(String(text).trim())
        }
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                console.warn("plugin discovery failed:", exitCode)
                if (!root.pluginsDiscovered) {
                    root.pluginsDiscovered = true
                    root.discoveryFinished()
                }
                return
            }
            root.applyDiscoveredPlugins(root._discoveryStdout)
        }
    }

    function startDiscovery() {
        discoveryProc.running = true
    }

    function markFailed(map, id) {
        var next = ({})
        for (var k in map) next[k] = map[k]
        next[id] = true
        return next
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
        overlayApplied()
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

    function ensureService(id, meta) {
        if (_failedServices[id])
            return
        var url = pluginUrl(meta, meta.servicePath ? "servicePath" : "path")
        var comp = Qt.createComponent(url, Component.PreferSynchronous)
        if (comp.status !== Component.Ready) {
            console.warn("service load failed", id, comp.errorString())
            _failedServices = markFailed(_failedServices, id)
            return
        }
        var inst = comp.createObject(serviceHost, { shell: root.shell })
        if (!inst) {
            console.warn("service createObject failed", id, comp.errorString())
            _failedServices = markFailed(_failedServices, id)
            return
        }
        var next = ({})
        for (var k in _services) next[k] = _services[k]
        next[id] = inst
        _services = next
    }

    function syncServices() {
        var keep = ({})
        for (var id in pluginTable) {
            var meta = pluginTable[id]
            if (!PluginManifest.hasKind(meta, "service")) continue
            if (!pluginsDiscovered && meta.dir) continue
            if (isProvidedByPlugin(id)) continue
            keep[id] = true
            if (_services[id]) continue
            ensureService(id, meta)
        }
        if (!pluginsDiscovered)
            return
        var next = ({})
        for (var sid in _services) {
            if (keep[sid]) {
                next[sid] = _services[sid]
                continue
            }
            if (_services[sid]) {
                try {
                    _services[sid].destroy()
                } catch (e) {
                    console.warn("service unload failed", sid, String(e))
                }
            }
        }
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

    function registerPluginBarWidgets() {
        var ids = discoveredBarWidgetIds
        var wanted = ({})
        for (var i = 0; i < ids.length; i++) {
            var id = ids[i]
            wanted[id] = true
            var meta = pluginTable[id]
            if (!meta || sharedBarWidgetRegistry.has(id) || _failedBarWidgets[id])
                continue
            var comp = Qt.createComponent(pluginUrl(meta, "barWidgetPath"), Component.PreferSynchronous)
            if (comp.status !== Component.Ready) {
                console.warn("bar widget load failed", id, comp.errorString())
                _failedBarWidgets = markFailed(_failedBarWidgets, id)
                continue
            }
            var bw = meta.manifest && meta.manifest.barWidget ? meta.manifest.barWidget : {}
            sharedBarWidgetRegistry.register(id, comp, {
                displayName: bw.displayName || (meta.manifest && meta.manifest.name) || id,
                defaults: bw.defaults || {},
                pluginDir: meta.dir
            })
        }
        var existing = sharedBarWidgetRegistry.availableIds()
        for (var j = 0; j < existing.length; j++) {
            if (!wanted[existing[j]])
                sharedBarWidgetRegistry.unregister(existing[j])
        }
    }

    function applyDiscoveredPlugins(text) {
        var next = ({})
        try {
            var parsed = JSON.parse(String(text || "").trim() || "{}")
            if (Util.isPlainObject(parsed))
                next = parsed
        } catch (e) {
            console.warn("plugin discovery parse failed:", String(e))
            if (pluginsDiscovered)
                return
        }
        discoveredRaw = next
        pluginsDiscovered = true
        registerPluginBarWidgets()
        syncServices()
        discoveryFinished()
    }
}
