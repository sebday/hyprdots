.pragma library

// Path discovery cannot see: the player lives in the evoplayer repo.
var plugins = {
    "evo.panels.player": {
        kinds: ["dashboard"],
        path: "vendor/evoplayer/plugin/panel/Player.qml"
    },
    "evo.panels.player.monitor": {
        kinds: ["service"],
        path: "vendor/evoplayer/plugin/panel/Service.qml",
        keepLoaded: true
    }
}

var dashboardIds = ["evo.panels.player"]

function overlayObject(overlay) {
    if (!overlay || typeof overlay !== "object")
        return {}
    return overlay
}

// Kinds a plugin manifest.json may declare, mapped to its entryPoints key.
var manifestEntryPoints = {
    "service": "service",
    "menu": "menu",
    "panel": "panel",
    "overlay": "overlay",
    "dashboard": "dashboard",
    "bar": "bar",
    "bar-widget": "barWidget"
}

var popupKinds = ["menu", "panel", "overlay"]

// Convert one discovered manifest (from bin/evo-modules) into a module table entry.
// Paths stay relative to `dir`; pluginUrl() resolves them.
function tableEntryFromManifest(dir, manifest) {
    var m = manifest || {}
    var entry = m.entryPoints || {}
    var kinds = Array.isArray(m.kinds) ? m.kinds.slice() : []
    var meta = {
        kinds: kinds,
        dir: String(dir || ""),
        keepLoaded: m.keepLoaded === true,
        manifest: m
    }
    for (var i = 0; i < popupKinds.length; i++) {
        var key = manifestEntryPoints[popupKinds[i]]
        if (kinds.indexOf(popupKinds[i]) >= 0 && entry[key]) {
            meta.path = String(entry[key])
            break
        }
    }
    if (kinds.indexOf("dashboard") >= 0 && entry.dashboard)
        meta.path = String(entry.dashboard)
    if (kinds.indexOf("service") >= 0 && entry.service)
        meta.servicePath = String(entry.service)
    if (kinds.indexOf("bar") >= 0 && entry.bar)
        meta.barPath = String(entry.bar)
    if (kinds.indexOf("bar-widget") >= 0 && entry.barWidget)
        meta.barWidgetPath = String(entry.barWidget)
    return meta
}

function discoveredTable(discovered, disabled) {
    var out = {}
    if (!discovered || typeof discovered !== "object")
        return out
    var off = Array.isArray(disabled) ? disabled : []
    for (var id in discovered) {
        if (off.indexOf(id) >= 0)
            continue
        var d = discovered[id] || {}
        out[id] = tableEntryFromManifest(d.dir, d.manifest)
    }
    return out
}

function hasKind(meta, kind) {
    return !!(meta && Array.isArray(meta.kinds) && meta.kinds.indexOf(kind) >= 0)
}

function isPopupPlugin(meta) {
    if (!meta || !meta.path)
        return false
    for (var i = 0; i < popupKinds.length; i++) {
        if (hasKind(meta, popupKinds[i]))
            return true
    }
    return false
}

function mergePlugins(base, overlay, discovered) {
    var merged = {}
    var id
    for (id in base)
        merged[id] = base[id]
    var extra = overlayObject(overlay).plugins
    if (extra) {
        for (id in extra) {
            if (!(id in merged))
                merged[id] = extra[id]
        }
    }
    if (discovered) {
        for (id in discovered) {
            if (!(id in merged))
                merged[id] = discovered[id]
        }
    }
    return merged
}

function appendUnique(out, ids) {
    var seen = {}
    var i
    for (i = 0; i < out.length; i++)
        seen[out[i]] = true
    if (!Array.isArray(ids))
        return out
    for (i = 0; i < ids.length; i++) {
        var id = ids[i]
        if (!seen[id]) {
            seen[id] = true
            out.push(id)
        }
    }
    return out
}

function discoveredIdsWhere(discovered, predicate) {
    var out = []
    if (!discovered)
        return out
    for (var id in discovered) {
        if (predicate(discovered[id]))
            out.push(id)
    }
    out.sort()
    return out
}

function mergePanelPluginIds(overlay, discovered) {
    var out = appendUnique([], overlayObject(overlay).panelPluginIds)
    return appendUnique(out, discoveredIdsWhere(discovered, isPopupPlugin))
}

function mergeDashboardIds(base, overlay, discovered) {
    var out = appendUnique(base.slice(), overlayObject(overlay).dashboardIds)
    return appendUnique(out, discoveredIdsWhere(discovered, function(meta) {
        return hasKind(meta, "dashboard") && !!meta.path
    }))
}

function discoveredBarWidgets(discovered) {
    return discoveredIdsWhere(discovered, function(meta) {
        return !!meta.barWidgetPath
    })
}

function startupDashboardLabel(id, overlay) {
    var labels = overlayObject(overlay).startupDashboards
    if (labels && labels[id] && labels[id].label)
        return String(labels[id].label)
    var parts = String(id || "").split(".")
    var last = parts[parts.length - 1] || String(id || "")
    if (!last)
        return String(id || "")
    return last.charAt(0).toUpperCase() + last.slice(1)
}

function evoBin(home) {
    return String(home || "") + "/.local/bin/evo"
}

// Runner entries come from overlay systemMenuPanels plus each discovered manifest's "menu" block.
function systemMenuPanelEntries(home, overlay, discovered) {
    var panels = {}
    var src = overlayObject(overlay).systemMenuPanels
    var id
    if (src && typeof src === "object") {
        for (id in src)
            panels[id] = src[id]
    }
    if (discovered) {
        for (id in discovered) {
            var m = discovered[id] && discovered[id].manifest
            if (m && m.menu && typeof m.menu === "object" && !(id in panels))
                panels[id] = { name: m.menu.name || m.name, icon: m.menu.icon, keywords: m.menu.keywords }
        }
    }
    var out = []
    for (id in panels) {
        if (!Object.prototype.hasOwnProperty.call(panels, id))
            continue
        var entry = panels[id] || {}
        var name = entry.name ? String(entry.name) : startupDashboardLabel(id, overlay)
        var icon = entry.icon ? String(entry.icon) : "󰐒"
        var keywords = Array.isArray(entry.keywords) ? entry.keywords.slice() : []
        out.push({
            name: name,
            icon: icon,
            keywords: keywords,
            command: evoBin(home) + " ipc shell toggle " + id
        })
    }
    return out
}
