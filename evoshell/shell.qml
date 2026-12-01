//@ pragma IconTheme evo-current

import QtQuick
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
    readonly property string defaultConfigPath: shellDir + "/shell.json"
    readonly property string evoshellBin: Quickshell.env("EVOSHELL_BIN") || (home + "/.local/lib/evoshell/bin")
    readonly property string stateDir: Util.stateDir(home)
    readonly property string cacheDir: Util.cacheDir(home)

    // Public facade backed by ShellConfig, PluginRegistry, and PanelRouter.
    readonly property var shellConfig: configStore.shellConfig
    readonly property var barConfig: configStore.barConfig
    readonly property var bar: barLoader.item
    readonly property var barWidgetRegistry: registry.barWidgetRegistry
    readonly property var pluginTable: registry.pluginTable
    readonly property var discoveredRaw: registry.discoveredRaw
    readonly property var extensionSystemMenuPanels: registry.extensionSystemMenuPanels

    readonly property string defaultBarId: "evo.bar"
    readonly property string activeBarId: {
        var id = barConfig && barConfig.id ? String(barConfig.id) : ""
        var meta = id ? pluginTable[id] : null
        if (meta && (meta.barPath || (meta.path && PluginManifest.hasKind(meta, "bar"))))
            return id
        return defaultBarId
    }

    property string _barLoaderKey: ""
    property bool _barReloadPending: false

    ShellConfig {
        id: configStore
        defaultConfigPath: shell.defaultConfigPath
        onConfigCommitted: function(scheduleDashboards) {
            registry.syncServices()
            shell.reloadBar()
            if (scheduleDashboards)
                router.scheduleStartupDashboards()
        }
    }

    PluginRegistry {
        id: registry
        shell: shell
        home: shell.home
        shellDir: shell.shellDir
        configDir: shell.configDir
        disabledPlugins: configStore.shellConfig && Array.isArray(configStore.shellConfig.disabledPlugins)
            ? configStore.shellConfig.disabledPlugins : []
        onOverlayApplied: {
            if (configStore.defaultConfigReady)
                router.scheduleStartupDashboards()
        }
        onDiscoveryFinished: {
            shell.reloadBar()
            if (configStore.defaultConfigReady)
                router.scheduleStartupDashboards()
        }
    }

    PanelRouter {
        id: router
        shell: shell
        registry: registry
        config: configStore
    }

    function serviceFor(id) { return registry.serviceFor(id) }
    function mutateShellConfig(mutator) { configStore.mutateShellConfig(mutator) }
    function updateEntryInline(moduleName, settings) { configStore.updateEntryInline(moduleName, settings) }
    function summon(id, payloadJson) { return router.summon(id, payloadJson) }
    function hide(id) { return router.hide(id) }
    function hideExclusiveOverlays(exceptId) { router.hideExclusiveOverlays(exceptId) }
    function toggle(id, payloadJson) { return router.toggle(id, payloadJson) }
    function isPluginOpen(id) { return router.isPluginOpen(id) }
    function openDashboardOnly(id) { return router.openDashboardOnly(id) }
    function toggleSystemMenu() { return router.toggle("evo.sys.menu", "{}") }

    function reloadBar() {
        if (!registry.pluginsDiscovered)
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
        var meta = pluginTable[activeBarId]
        barLoader.source = registry.pluginUrl(meta, meta && meta.barPath ? "barPath" : "path")
        barLoader.active = true
    }

    Timer {
        id: barReloadTimer
        interval: 0
        repeat: false
        onTriggered: shell.applyBarReload()
    }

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
        onActiveChanged: if (!active) shell._barReloadPending = false
        onStatusChanged: {
            if (status === Loader.Error) {
                shell._barReloadPending = false
                console.warn("bar load error:", String(barLoader.errorString))
            }
        }
    }

    Component.onCompleted: {
        registry.startDiscovery()
        Quickshell.execDetached(["bash", evoshellBin + "/evo-hyprland", "apply-wallpaper"])
        registry.applyPluginOverlay()
        configStore.applyShellConfig()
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
        function summon(id: string, payloadJson: string): string { return shell.summon(id, payloadJson) ? "ok" : "unknown" }
        function hide(id: string): string { shell.hide(id); return "ok" }
        function toggle(id: string, payloadJson: string): string { shell.toggle(id, payloadJson || ""); return "ok" }
        function toggleSystemMenu(): string { shell.toggleSystemMenu(); return "ok" }
        function openDashboard(id: string): string { return shell.openDashboardOnly(id) ? "ok" : "unknown" }
        function call(id: string, method: string, arg: string): string {
            var svc = shell.serviceFor(id)
            if (!svc || typeof svc[method] !== "function") return "unknown"
            try { return String(svc[method](arg)) } catch (e) { return "error:" + e }
        }
        function reloadConfig(): string {
            Quickshell.execDetached(Util.evoCommand(shell.home, ["system", "restart"]))
            return "ok"
        }
        function listPlugins(): string { return JSON.stringify(shell.pluginTable) }
        function discoveredPlugins(): string { return JSON.stringify(shell.discoveredRaw) }
    }

    Connections {
        target: Quickshell
        function onReloadCompleted() { Quickshell.inhibitReloadPopup() }
        function onReloadFailed() { Quickshell.inhibitReloadPopup() }
    }
}
