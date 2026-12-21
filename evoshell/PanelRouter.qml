import QtQuick
import QtQml.Models
import qs.commons
import "pluginManifest.js" as PluginManifest

Item {
    id: root
    visible: false

    required property var shell
    required property var registry
    required property var config

    readonly property var exclusiveOverlayIds: [
        "evo.dock",
        "evo.power",
        "evo.sys.menu",
        "evo.sys.clipboard",
        "evo.sys.runner"
    ]

    property var openPanelIds: ({})
    property var panelLoaders: ({})
    property var dashboardLoaders: ({})
    property var pendingPayloads: ({})
    property var pendingDashboardOpenIds: ({})

    ListModel { id: dashboardModel }
    ListModel { id: panelModel }

    function syncIdModel(model, ids) {
        var list = Array.isArray(ids) ? ids : []
        var wanted = ({})
        var i
        for (i = 0; i < list.length; i++)
            wanted[String(list[i])] = true
        for (i = model.count - 1; i >= 0; i--) {
            if (!wanted[model.get(i).pluginId])
                model.remove(i)
        }
        var existing = ({})
        for (i = 0; i < model.count; i++)
            existing[model.get(i).pluginId] = true
        for (i = 0; i < list.length; i++) {
            var id = String(list[i])
            if (!existing[id])
                model.append({ pluginId: id })
        }
    }

    Connections {
        target: root.registry
        function onDashboardIdsListChanged() { root.syncIdModel(dashboardModel, root.registry.dashboardIdsList) }
        function onPanelPluginIdsListChanged() { root.syncIdModel(panelModel, root.registry.panelPluginIdsList) }
    }

    Component.onCompleted: {
        syncIdModel(dashboardModel, registry.dashboardIdsList)
        syncIdModel(panelModel, registry.panelPluginIdsList)
    }

    Timer {
        id: startupDashboardTimer
        interval: 300
        repeat: false
        onTriggered: root.openStartupDashboards()
    }

    Instantiator {
        id: dashboardInstantiator
        model: dashboardModel

        delegate: Loader {
            required property string pluginId
            readonly property string dashId: pluginId
            active: false
            visible: false
            onLoaded: {
                if (item && "shell" in item) item.shell = root.shell
                root.fulfillDashboardOpen(dashId, item)
            }
            onStatusChanged: {
                if (status === Loader.Error)
                    console.warn("dashboard load error:", dashId, String(errorString))
            }
            Component.onCompleted: {
                var meta = root.registry.pluginTable[dashId]
                if (meta)
                    source = root.registry.pluginUrl(meta)
                root.registerDashboardLoader(dashId, this)
            }
        }
    }

    Instantiator {
        id: panelInstantiator
        model: panelModel

        delegate: Loader {
            required property string pluginId
            active: (root.registry.pluginTable[pluginId] && root.registry.pluginTable[pluginId].keepLoaded)
                || root.openPanelIds[pluginId] === true
            source: root.registry.pluginUrl(root.registry.pluginTable[pluginId])
            onLoaded: {
                if (item && "shell" in item) item.shell = root.shell
                root.registerPanelLoader(pluginId, this)
                if (item && "pluginId" in item) item.pluginId = pluginId
            }
            onActiveChanged: if (!active) root.registerPanelLoader(pluginId, this)
        }
    }

    function canonicalPluginId(id) {
        var pluginId = String(id || "")
        // evoplayer still asks the shell to toggle evo.player.
        if (pluginId === "evo.player")
            return "evo.panels.player"
        return pluginId
    }

    function registerDashboardLoader(id, loader) {
        var pluginId = canonicalPluginId(id)
        var next = ({})
        for (var k in dashboardLoaders)
            next[k] = dashboardLoaders[k]
        next[pluginId] = loader
        dashboardLoaders = next
    }

    function dashboardLoaderFor(id) {
        var pluginId = canonicalPluginId(id)
        return dashboardLoaders[pluginId] || null
    }

    function ensureDashboardLoader(pluginId) {
        var loader = dashboardLoaderFor(pluginId)
        if (!loader)
            return false
        var meta = registry.pluginTable[pluginId]
        if (!meta)
            return false
        if (!loader.active || loader.source === "") {
            loader.source = registry.pluginUrl(meta)
            loader.active = true
        }
        return true
    }

    function openDashboardOnly(pluginId) {
        return requestDashboardOpen(canonicalPluginId(pluginId))
    }

    function requestDashboardOpen(pluginId) {
        var meta = registry.pluginTable[pluginId]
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

    function scheduleStartupDashboards() {
        startupDashboardTimer.restart()
    }

    function orderedStartupDashboardIds() {
        var cfg = config.shellConfig && config.shellConfig.dashboards
        if (!Util.isPlainObject(cfg) || !Array.isArray(cfg.openOnStart))
            return []
        var ids = cfg.openOnStart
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

    function barWidgetFor(pluginId) {
        var bar = root.shell && root.shell.bar ? root.shell.bar : null
        if (!bar || typeof bar.moduleWidgets !== "function")
            return null
        var items = bar.moduleWidgets(pluginId)
        if (!items || items.length === 0)
            return null
        return items[0]
    }

    function openBarWidget(pluginId) {
        var item = barWidgetFor(pluginId)
        if (!item)
            return false
        if (typeof item.open === "function") {
            item.open()
            return true
        }
        if (typeof item.togglePanel === "function") {
            if (item.opened !== true)
                item.togglePanel()
            return true
        }
        return false
    }

    function toggleBarWidget(pluginId) {
        var item = barWidgetFor(pluginId)
        if (!item)
            return false
        if (typeof item.togglePanel === "function") {
            item.togglePanel()
            return true
        }
        if (typeof item.toggle === "function") {
            item.toggle()
            return true
        }
        return false
    }

    function summon(id, payloadJson) {
        var redirected = redirectLauncherTarget(id, payloadJson)
        var pluginId = redirected.id
        payloadJson = redirected.payload
        var dash = dashboardLoaderFor(pluginId)
        if (dash)
            return requestDashboardOpen(pluginId)
        if (openBarWidget(pluginId))
            return true
        var meta = registry.pluginTable[pluginId]
        if (!meta) return false
        if (PluginManifest.hasKind(meta, "menu") || PluginManifest.hasKind(meta, "panel") || PluginManifest.hasKind(meta, "overlay")) {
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
        return false
    }

    function hide(id) {
        var pluginId = redirectLauncherTarget(id, "").id
        var dash = dashboardLoaderFor(pluginId)
        if (dash && dash.item && typeof dash.item.close === "function") {
            dash.item.close()
            return true
        }
        var barItem = barWidgetFor(pluginId)
        if (barItem) {
            if (typeof barItem.close === "function")
                barItem.close()
            else if (barItem.opened === true && typeof barItem.togglePanel === "function")
                barItem.togglePanel()
            return true
        }
        if (!openPanelIds[pluginId] && !isPluginOpen(pluginId)) return true
        var next = ({})
        for (var k in openPanelIds) if (k !== pluginId) next[k] = openPanelIds[k]
        openPanelIds = next
        invokeIfLoaded(pluginId, "close", null)
        return true
    }

    function hideExclusiveOverlays(exceptId) {
        var keep = String(exceptId || "")
        for (var i = 0; i < exclusiveOverlayIds.length; i++) {
            var id = exclusiveOverlayIds[i]
            if (id !== keep)
                hide(id)
        }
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
            requestDashboardOpen(pluginId)
            return true
        }
        if (toggleBarWidget(pluginId))
            return true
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
        var barItem = barWidgetFor(pluginId)
        if (barItem && barItem.opened === true)
            return true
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
}
