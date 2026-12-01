import QtQuick
import Quickshell.Io
import qs.commons

Item {
    id: root
    visible: false

    required property string defaultConfigPath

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

    property var shellConfig: builtinShellConfig
    property var _lastGoodShellConfig: builtinShellConfig
    property var barConfig: builtinShellConfig.bar
    // The last config written from the shell. A late file read must not
    // restore the previous bar output while this is set.
    property var writtenShellConfig: null
    property string writtenShellText: ""
    property bool defaultConfigReady: false

    signal configCommitted(bool scheduleDashboards)

    FileView {
        id: defaultConfigFile
        path: root.defaultConfigPath
        watchChanges: true
        printErrors: false
        onLoaded: {
            root.defaultConfigReady = true
            root.applyShellConfig()
        }
        onLoadFailed: {
            root.defaultConfigReady = true
            root.applyShellConfig()
        }
        onFileChanged: reload()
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
        configCommitted(!!scheduleDashboards && defaultConfigReady)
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
        Qt.callLater(root.applyWrittenShellConfig)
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
}
