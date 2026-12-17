import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model
import "components"

// Standalone panel. The shell mounts this while it is open and calls open/close.
// evo-theme swaps ~/.themes/current by rename, so a watch on colors.toml dies
// with the old directory. The chrome follows Theme and the store colours are
// re-read by panel-config whenever Theme changes.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property bool closingFromHost: false

  property var stores: []
  property var payloads: ({})
  property int storeIdx: 0
  property string metric: "revenue"
  property bool loading: false
  property bool refreshing: false
  property string errorText: ""
  property int pollIntervalMinutes: 5
  property bool pollStarted: false
  property bool pendingRefresh: false
  property bool pendingConfig: false
  property int snapToken: 0
  property int configToken: 0
  property int monitorToken: 0
  property var monitor: ({})
  property bool monitorLoading: false
  property bool pendingMonitor: false
  property int usageToken: 0
  property string usageRaw: ""
  property bool usageLoading: false
  property bool pendingUsage: false
  property var palette: ({})
  // Empty shows every open store. A name click shows only that store.
  property string focusKey: ""

  readonly property string fontFamily: Theme.font.resolvedFamily || Theme.font.family
  readonly property color colBg: Theme.background
  readonly property color colText: Theme.foreground
  readonly property color colMuted: Theme.muted
  readonly property color colWarn: Theme.urgent
  readonly property color colGood: Model.pickColor(palette.bright_green, Theme.ansiFallback("green"))
  readonly property color colInfo: Model.pickColor(palette.blue, Theme.accent)
  readonly property color colCurrent: Theme.mixColors(Theme.urgent, Qt.color(String(Model.pickColor(palette.yellow, Theme.foreground))), 0.5)
  readonly property color fallbackAccent: Theme.accent

  readonly property string shopifyConfigJson: {
    var cfg = root.shell && root.shell.shellConfig ? root.shell.shellConfig.shopify : null
    return JSON.stringify({ shopify: cfg && typeof cfg === "object" ? cfg : {} })
  }
  onShopifyConfigJsonChanged: {
    root.loadConfig()
    if (root.opened) root.runSnapshot("refresh")
  }

  readonly property var columns: {
    var list = root.stores || []
    if (!list.length) return []
    if (list.length === 1) return [{ store: list[0], index: 0 }]
    var i = root.storeIdx % list.length
    if (i < 0) i = 0
    return [
      { store: list[i], index: i },
      { store: list[(i + 1) % list.length], index: (i + 1) % list.length }
    ]
  }

  function fromUrl(rel) {
    var u = Qt.resolvedUrl(rel).toString()
    if (u.indexOf("file://") !== 0) return ""
    return decodeURIComponent(u.slice("file://".length))
  }

  readonly property string statusScript: fromUrl("bin/shopify-status")
  readonly property string monitorScript: fromUrl("bin/monitor-status")
  readonly property string usageScript: fromUrl("../grok/bin/cursor-usage")
  readonly property string panelRun: fromUrl("bin/panel-run")
  readonly property string panelConfig: fromUrl("bin/panel-config")

  function childEnv() {
    var env = {
      HOME: Quickshell.env("HOME") || "",
      USER: Quickshell.env("USER") || "",
      LOGNAME: Quickshell.env("USER") || "",
      PATH: "/usr/bin:/bin",
      LANG: "C.UTF-8"
    }
    var runtime = Quickshell.env("XDG_RUNTIME_DIR") || ""
    if (runtime !== "") env.XDG_RUNTIME_DIR = runtime
    var bus = Quickshell.env("DBUS_SESSION_BUS_ADDRESS") || ""
    if (bus !== "") env.DBUS_SESSION_BUS_ADDRESS = bus
    var passthrough = ["EVOSHELL_ROOT", "EVOSHELL_CONFIG", "EVOSHELL_STATE", "EVOSHELL_CACHE",
      "XDG_CACHE_HOME", "XDG_STATE_HOME", "PASSWORD_STORE_DIR", "GNUPGHOME"]
    for (var i = 0; i < passthrough.length; i++) {
      var value = Quickshell.env(passthrough[i]) || ""
      if (value !== "") env[passthrough[i]] = value
    }
    env.EVO_SHOPIFY_CONFIG = root.shopifyConfigJson
    env.EVO_THEME_DIR = Theme.currentThemePath
    return env
  }

  function leftPayload() {
    var cols = root.displayColumns
    if (!cols || !cols.length) return null
    return root.payloads[cols[0].store.key] || null
  }

  function ensureMetric() {
    var payload = root.leftPayload()
    if (!payload) return
    if (Model.metricClickable(payload, root.metric)) return
    var next = Model.nextMetric(payload, root.metric, 1)
    root.metric = Model.metricClickable(payload, next) ? next : "revenue"
  }

  function chooseMetric(id) {
    if (Model.metricById(id).id !== id) return
    root.metric = id
  }

  function activeRange() {
    var day = Model.isoToday()
    return { from: day, to: day }
  }

  function stepMetric(dir) {
    var payload = root.leftPayload()
    if (!payload) return
    root.metric = Model.nextMetric(payload, root.metric, dir)
  }

  function stepStore(dir) {
    var n = root.stores.length
    if (n < 1) return
    root.storeIdx = (root.storeIdx + dir + n) % n
    root.ensureMetric()
  }

  function focusStore(key) {
    root.focusKey = root.focusKey === key ? "" : key
    root.ensureMetric()
  }

  // One focused store fills the left column. No focus stacks the open pair.
  readonly property var displayColumns: {
    var cols = root.columns
    var key = root.focusKey
    if (!key || !cols)
      return cols
    var only = []
    for (var i = 0; i < cols.length; i++) {
      if (cols[i].store.key === key)
        only.push(cols[i])
    }
    return only.length ? only : cols
  }

  readonly property var parkedStore: {
    var key = root.focusKey
    var cols = root.columns
    if (!key || !cols)
      return null
    for (var i = 0; i < cols.length; i++) {
      if (cols[i].store.key !== key)
        return cols[i]
    }
    return null
  }

  function open(payloadJson) {
    var already = root.opened
    root.closingFromHost = false
    var screen = Util.screenForWorkspace(10) || Util.focusedScreen()
    if (screen)
      dashWindow.screen = screen
    root.opened = true
    Qt.callLater(function() {
      if (root.opened) keyCatcher.forceActiveFocus()
    })
    root.loadConfig()
    if (!already) {
      root.pollStarted = true
      root.loading = root.stores.length === 0
      root.runSnapshot("cache")
      root.runMonitor("cache")
      root.runUsage()
    }
  }

  function close() {
    root.closingFromHost = true
    root.opened = false
    root.pollStarted = false
    root.pendingRefresh = false
    root.pendingConfig = false
    root.pendingMonitor = false
    root.pendingUsage = false
    root.snapToken += 1
    root.configToken += 1
    root.monitorToken += 1
    root.usageToken += 1
    if (snapshotProc.running) {
      snapshotProc.signal(15)
      snapKillTimer.start()
    }
    if (configProc.running) {
      configProc.signal(15)
      configKillTimer.start()
    }
    if (monitorProc.running) {
      monitorProc.signal(15)
      monitorKillTimer.start()
    }
    if (usageProc.running) {
      usageProc.signal(15)
      usageKillTimer.start()
    }
    root.closingFromHost = false
  }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function") {
      var id = root.manifest && root.manifest.id ? root.manifest.id : "evo.shopify"
      root.shell.hide(id)
    } else {
      root.close()
    }
  }

  function refresh() {
    root.runSnapshot("refresh")
    root.runMonitor("refresh")
    root.runUsage()
  }

  function usageEnv() {
    var env = root.childEnv()
    var home = env.HOME || ""
    var prefix = home !== "" ? home + "/.local/bin:" + home + "/.local/share/mise/shims:" : ""
    env.PATH = prefix + "/usr/bin:/bin"
    return env
  }

  function runUsage() {
    if (!root.usageScript || !root.panelRun) return
    if (usageProc.running) {
      root.pendingUsage = true
      return
    }
    root.usageToken += 1
    usageProc.token = root.usageToken
    usageProc.overflow = false
    usageProc.stdoutBuf = ""
    usageProc.stderrBuf = ""
    usageProc.environment = root.usageEnv()
    usageProc.command = [
      "/usr/bin/python3", "-I", "-S", root.panelRun,
      "/usr/bin/bash", root.usageScript
    ]
    if (!root.usageRaw) root.usageLoading = true
    usageProc.running = true
  }

  function applyUsage(raw) {
    var json
    try { json = JSON.parse(String(raw || "")) } catch (e) { return null }
    var bad = !json || json.class === "error" || !json.detail
    if (!bad) root.usageRaw = String(raw)
    else if (!root.usageRaw) root.usageRaw = String(raw || "")
    root.usageLoading = false
    return json
  }

  function runMonitor(mode) {
    if (mode !== "cache" && mode !== "refresh") return
    if (!root.monitorScript || !root.panelRun) return
    if (monitorProc.running) {
      if (mode === "refresh") root.pendingMonitor = true
      return
    }
    root.monitorToken += 1
    monitorProc.token = root.monitorToken
    monitorProc.mode = mode
    monitorProc.overflow = false
    monitorProc.stdoutBuf = ""
    monitorProc.stderrBuf = ""
    monitorProc.environment = root.childEnv()
    monitorProc.command = [
      "/usr/bin/python3", "-I", "-S", root.panelRun,
      "/usr/bin/bash", root.monitorScript, mode
    ]
    if (!root.monitor || root.monitor.ok !== true) root.monitorLoading = true
    monitorProc.running = true
  }

  function applyMonitor(raw) {
    var json
    try { json = JSON.parse(String(raw || "")) } catch (e) { return null }
    if (json && json.ok === true) root.monitor = json
    else if (!root.monitor || root.monitor.ok !== true)
      root.monitor = json || { ok: false, error: "Could not read the monitor" }
    root.monitorLoading = false
    return json
  }

  function runSnapshot(mode) {
    if (mode !== "cache" && mode !== "refresh") return
    if (!root.statusScript || !root.panelRun) return
    if (snapshotProc.running) {
      if (mode === "refresh") root.pendingRefresh = true
      return
    }
    root.snapToken += 1
    snapshotProc.token = root.snapToken
    snapshotProc.mode = mode
    snapshotProc.overflow = false
    snapshotProc.stdoutBuf = ""
    snapshotProc.stderrBuf = ""
    snapshotProc.environment = root.childEnv()
    var range = root.activeRange()
    snapshotProc.rangeFrom = range.from || ""
    snapshotProc.rangeTo = range.to || ""
    var cmd = [
      "/usr/bin/python3", "-I", "-S", root.panelRun,
      "/usr/bin/bash", root.statusScript, mode
    ]
    if (snapshotProc.rangeFrom && snapshotProc.rangeTo) {
      cmd.push(snapshotProc.rangeFrom)
      cmd.push(snapshotProc.rangeTo)
    }
    snapshotProc.command = cmd
    root.refreshing = true
    snapshotProc.running = true
  }

  function applySnapshot(raw, mode) {
    var snap = Model.parseSnapshot(raw)
    if (snap.stores.length > 0) {
      root.stores = snap.stores
      root.payloads = snap.payloads
      root.errorText = ""
      root.loading = false
      if (root.storeIdx >= snap.stores.length) root.storeIdx = 0
      root.ensureMetric()
      return
    }
    if (mode === "cache") return
    root.loading = false
    if (root.stores.length === 0)
      root.errorText = "No stores. Set shopify.apiUrl in shell.json"
  }

  function loadConfig() {
    if (!root.panelRun || !root.panelConfig) return
    if (configProc.running) {
      root.pendingConfig = true
      return
    }
    root.configToken += 1
    configProc.token = root.configToken
    configProc.overflow = false
    configProc.stdoutBuf = ""
    configProc.stderrBuf = ""
    configProc.environment = root.childEnv()
    configProc.command = [
      "/usr/bin/python3", "-I", "-S", root.panelRun,
      "/usr/bin/bash", root.panelConfig
    ]
    configProc.running = true
  }

  function applyConfig(raw) {
    var json
    try { json = JSON.parse(String(raw || "")) } catch (e) { return }
    var mins = json.pollIntervalMinutes
    if (typeof mins === "number" && isFinite(mins) && mins >= 1 && mins <= 1440)
      root.pollIntervalMinutes = Math.round(mins)
    if (json.colors && typeof json.colors === "object")
      root.palette = Model.sanitizeColors(json.colors)
  }

  Component.onCompleted: root.loadConfig()
  Component.onDestruction: root.close()

  Process {
    id: snapshotProc
    clearEnvironment: true
    property string stdoutBuf: ""
    property string stderrBuf: ""
    property string mode: ""
    property string rangeFrom: ""
    property string rangeTo: ""
    property int token: 0
    property bool overflow: false

    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (snapshotProc.token !== root.snapToken || snapshotProc.overflow) return
        var next = snapshotProc.stdoutBuf + chunk
        if (next.length > 262144) {
          snapshotProc.overflow = true
          snapshotProc.stdoutBuf = ""
          snapshotProc.signal(15)
          snapKillTimer.start()
          return
        }
        snapshotProc.stdoutBuf = next
      }
    }
    stderr: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (snapshotProc.token !== root.snapToken) return
        var next = snapshotProc.stderrBuf + chunk
        if (next.length > 4096) {
          snapshotProc.stderrBuf = next.slice(0, 4096)
          return
        }
        snapshotProc.stderrBuf = next
      }
    }
    onExited: function(exitCode) {
      snapKillTimer.stop()
      root.refreshing = false
      if (snapshotProc.token !== root.snapToken || !root.opened) return
      var mode = snapshotProc.mode
      var current = root.activeRange()
      var stale = snapshotProc.rangeFrom !== ""
          && (snapshotProc.rangeFrom !== current.from || snapshotProc.rangeTo !== current.to)
      if (snapshotProc.overflow) {
        root.loading = false
        if (root.stores.length === 0) root.errorText = "Output exceeded the limit"
      } else if (exitCode !== 0) {
        root.loading = false
        if (root.stores.length === 0) {
          var err = Model.plain(snapshotProc.stderrBuf, 160)
          root.errorText = err || "Could not load stores"
        }
      } else if (!stale) {
        root.applySnapshot(snapshotProc.stdoutBuf, mode)
      }

      var follow = ""
      if (stale) follow = "refresh"
      else if (mode === "cache" && root.opened && !snapshotProc.overflow) follow = "refresh"
      else if (root.pendingRefresh) follow = "refresh"
      root.pendingRefresh = false
      if (follow) root.runSnapshot(follow)
    }
  }

  Process {
    id: monitorProc
    clearEnvironment: true
    property string stdoutBuf: ""
    property string stderrBuf: ""
    property string mode: ""
    property int token: 0
    property bool overflow: false

    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (monitorProc.token !== root.monitorToken || monitorProc.overflow) return
        var next = monitorProc.stdoutBuf + chunk
        if (next.length > 65536) {
          monitorProc.overflow = true
          monitorProc.stdoutBuf = ""
          monitorProc.signal(15)
          monitorKillTimer.start()
          return
        }
        monitorProc.stdoutBuf = next
      }
    }
    stderr: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (monitorProc.stderrBuf.length > 1024) return
        monitorProc.stderrBuf += chunk
      }
    }
    onExited: function(exitCode) {
      monitorKillTimer.stop()
      if (monitorProc.token !== root.monitorToken || !root.opened) return
      var json = null
      if (!monitorProc.overflow && exitCode === 0)
        json = root.applyMonitor(monitorProc.stdoutBuf)
      else
        root.monitorLoading = false
      if ((!json || json.ok !== true) && (!root.monitor || root.monitor.ok !== true))
        root.monitor = { ok: false, error: "Could not read the monitor" }
      var follow = ""
      if (monitorProc.mode === "cache" && json && json.cached === true) follow = "refresh"
      else if (root.pendingMonitor) follow = "refresh"
      root.pendingMonitor = false
      if (follow) root.runMonitor(follow)
    }
  }

  Process {
    id: usageProc
    clearEnvironment: true
    property string stdoutBuf: ""
    property string stderrBuf: ""
    property int token: 0
    property bool overflow: false

    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (usageProc.token !== root.usageToken || usageProc.overflow) return
        var next = usageProc.stdoutBuf + chunk
        if (next.length > 262144) {
          usageProc.overflow = true
          usageProc.stdoutBuf = ""
          usageProc.signal(15)
          usageKillTimer.start()
          return
        }
        usageProc.stdoutBuf = next
      }
    }
    stderr: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (usageProc.stderrBuf.length > 1024) return
        usageProc.stderrBuf += chunk
      }
    }
    onExited: function(exitCode) {
      usageKillTimer.stop()
      if (usageProc.token !== root.usageToken || !root.opened) return
      if (!usageProc.overflow && exitCode === 0)
        root.applyUsage(usageProc.stdoutBuf)
      else
        root.usageLoading = false
      var again = root.pendingUsage
      root.pendingUsage = false
      if (again) root.runUsage()
    }
  }

  Process {
    id: configProc
    clearEnvironment: true
    property string stdoutBuf: ""
    property string stderrBuf: ""
    property int token: 0
    property bool overflow: false

    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (configProc.token !== root.configToken || configProc.overflow) return
        var next = configProc.stdoutBuf + chunk
        if (next.length > 16384) {
          configProc.overflow = true
          configProc.stdoutBuf = ""
          configProc.signal(15)
          configKillTimer.start()
          return
        }
        configProc.stdoutBuf = next
      }
    }
    stderr: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (configProc.stderrBuf.length > 1024) return
        configProc.stderrBuf += chunk
      }
    }
    onExited: function(exitCode) {
      configKillTimer.stop()
      if (configProc.token !== root.configToken) return
      if (exitCode === 0 && !configProc.overflow)
        root.applyConfig(configProc.stdoutBuf)
      if (root.pendingConfig && root.opened) {
        root.pendingConfig = false
        root.loadConfig()
      } else {
        root.pendingConfig = false
      }
    }
  }

  Timer {
    id: snapKillTimer
    interval: 2000
    onTriggered: if (snapshotProc.running) snapshotProc.signal(9)
  }

  Timer {
    id: configKillTimer
    interval: 2000
    onTriggered: if (configProc.running) configProc.signal(9)
  }

  Timer {
    id: monitorKillTimer
    interval: 2000
    onTriggered: if (monitorProc.running) monitorProc.signal(9)
  }

  Timer {
    id: usageKillTimer
    interval: 2000
    onTriggered: if (usageProc.running) usageProc.signal(9)
  }

  Timer {
    id: pollTimer
    interval: Math.max(60000, root.pollIntervalMinutes * 60 * 1000)
    repeat: true
    running: root.opened && root.pollStarted
    onTriggered: {
      root.runSnapshot("refresh")
      root.runMonitor("refresh")
      root.runUsage()
    }
  }

  // Store border colours are not on the Color singleton. Re-read them when
  // the shell applies a theme, which is after colors.toml is in place.
  Connections {
    target: Theme
    function onBackgroundChanged() { root.loadConfig() }
    function onForegroundChanged() { root.loadConfig() }
    function onAccentChanged() { root.loadConfig() }
    function onMutedChanged() { root.loadConfig() }
  }

  FloatingWindow {
    id: dashWindow
    visible: root.opened
    title: "Dashboard"
    color: root.colBg
    implicitWidth: 1440
    implicitHeight: 900
    minimumSize: Qt.size(1180, 720)

    onVisibleChanged: {
      if (visible)
        Qt.callLater(function() { keyCatcher.forceActiveFocus() })
      else if (root.opened && !root.closingFromHost)
        root.dismiss()
    }

    // Window shortcut, so r reloads even when a card or the chart has focus.
    Shortcut {
      sequence: "r"
      enabled: dashWindow.visible
      context: Qt.WindowShortcut
      autoRepeat: false
      onActivated: root.refresh()
    }

    Item {
      id: keyCatcher
      // Same outer inset as the player panel.
      readonly property int panelPad: 16
      anchors.fill: parent
      anchors.margins: panelPad
      focus: true
      Keys.priority: Keys.BeforeItem

      MouseArea {
        anchors.fill: parent
        propagateComposedEvents: true
        onPressed: function(mouse) {
          keyCatcher.forceActiveFocus()
          mouse.accepted = false
        }
      }

      Keys.onEscapePressed: function(event) {
        root.dismiss()
        event.accepted = true
      }
      Keys.onPressed: function(event) {
        var t = event.text || ""
        if (t === "q" || t === "Q") {
          root.dismiss()
          event.accepted = true
          return
        }
        if (t === "r" || t === "R" || event.key === Qt.Key_R) {
          root.refresh()
          event.accepted = true
          return
        }
        if (t === "n" || t === "N") {
          root.stepStore(1)
          event.accepted = true
          return
        }
        if (t === "p" || t === "P") {
          root.stepStore(-1)
          event.accepted = true
          return
        }
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
          var back = event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier)
          root.stepMetric(back ? -1 : 1)
          event.accepted = true
        }
      }

        Flickable {
          id: page
          anchors.fill: parent
          clip: true
          contentWidth: width
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: split.stacked && contentHeight > height
          contentHeight: split.stacked ? Math.max(height, split.stackedBody) : height

          ScrollBar.vertical: ScrollBar {
            policy: page.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
          }

        Item {
          id: split
          width: page.width
          height: page.contentHeight
          readonly property int gap: Theme.space(16)
          // Side by side at the usual tiled width. Stack only when the window is about half of that.
          readonly property bool stacked: width < Theme.space(960)
          readonly property int paneWidth: stacked ? width : Math.max(1, Math.floor((width - gap) / 2))
          readonly property int storeCount: root.displayColumns ? root.displayColumns.length : 0
          readonly property int storeGap: Theme.space(12)
          readonly property int stackedStoreSlot: Theme.space(340)
          readonly property int stackedStoresHeight: storeCount > 0
            ? storeCount * stackedStoreSlot + storeGap * Math.max(0, storeCount - 1)
            : 0
          readonly property int stackedBody: stackedStoresHeight
            + (stackedStoresHeight > 0 ? gap : 0)
            + monitorCol.contentHeight
          onStackedChanged: page.contentY = 0

          Item {
            id: storesPane
            anchors.left: parent.left
            anchors.top: parent.top
            width: split.paneWidth
            height: split.stacked
              ? (root.columns.length === 0 ? parent.height : 0)
              : parent.height

            Text {
              anchors.centerIn: parent
              visible: root.columns.length === 0
              textFormat: Text.PlainText
              text: root.loading ? "Loading…" : (root.errorText || "No stores")
              color: root.loading ? root.colMuted : root.colWarn
              font.family: root.fontFamily
              font.pixelSize: Theme.font.subtitle
              horizontalAlignment: Text.AlignHCenter
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.top: parent.verticalCenter
              anchors.topMargin: Theme.space(28)
              visible: root.columns.length === 0 && !root.loading
              width: Math.min(parent.width - Theme.space(24), Theme.space(420))
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: "Set shopify.apiUrl in evoshell config and pass insert apps/daymarketing-data/api-token."
              color: root.colMuted
              font.family: root.fontFamily
              font.pixelSize: Theme.font.body
              horizontalAlignment: Text.AlignHCenter
            }
          }

          MonitorColumn {
            id: monitorCol
            anchors.left: split.stacked ? parent.left : storesPane.right
            anchors.leftMargin: split.stacked ? 0 : split.gap
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: split.stacked && root.columns.length > 0 ? split.stackedStoresHeight + split.gap : 0
            height: split.stacked ? Math.max(1, contentHeight) : Math.max(1, parent.height - anchors.topMargin)
            snapshot: root.monitor
            loading: root.monitorLoading
            usageRaw: root.usageRaw
            usageLoading: root.usageLoading
            surfaceColor: Theme.mantle
            lineColor: Theme.foregroundDivider
            mutedColor: root.colMuted
            textColor: root.colText
            upColor: root.colGood
            downColor: root.colWarn
            infoColor: root.colInfo
            fontFamily: root.fontFamily
            chartHeight: cols.storeChartHeight
            fitUsageChart: !split.stacked
          }

        Item {
          id: parkedHost
          z: 5
          anchors.left: parent.left
          anchors.top: parent.top
          width: split.paneWidth
          height: cols.sectionHeaderHeight
          visible: root.parkedStore !== null
          readonly property int reserve: visible ? parkedChip.width + Theme.space(12) : 0

          Item {
            id: parkedChip
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: parkedMark.width + Theme.space(8) + parkedTitle.implicitWidth
            height: parent.height

            Item {
              id: parkedMark
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: parkedIcon.visible ? parkedIcon.implicitWidth : parkedDot.width
              height: parkedIcon.visible ? parkedIcon.implicitHeight : parkedDot.height

              Text {
                id: parkedIcon
                visible: text !== ""
                textFormat: Text.PlainText
                text: root.parkedStore ? Model.storeIcon(root.parkedStore.store.key) : ""
                color: root.parkedStore
                  ? Model.storeColor(root.parkedStore.store.key, root.parkedStore.index, root.palette, root.fallbackAccent)
                  : root.fallbackAccent
                font.family: root.fontFamily
                font.pixelSize: Theme.font.display
              }

              Rectangle {
                id: parkedDot
                visible: !parkedIcon.visible
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.space(10)
                height: width
                radius: width / 2
                color: parkedIcon.color
              }
            }

            Text {
              id: parkedTitle
              anchors.left: parkedMark.right
              anchors.leftMargin: Theme.space(8)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.parkedStore ? root.parkedStore.store.title : ""
              color: parkedHover.hovered ? root.colText : root.colMuted
              font.family: root.fontFamily
              font.pixelSize: Theme.font.heading
              font.bold: true
            }

            HoverHandler { id: parkedHover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
              onTapped: {
                if (root.parkedStore)
                  root.focusStore(root.parkedStore.store.key)
              }
            }
          }
        }

        Item {
          id: cols
          anchors.left: parent.left
          anchors.top: parent.top
          width: split.paneWidth
          height: split.stacked ? split.stackedStoresHeight : parent.height
          visible: root.columns.length > 0

          property int sectionHeaderHeight: Theme.space(32)
          property int storeChartHeight: 0
          readonly property int count: root.displayColumns ? root.displayColumns.length : 0
          readonly property int gap: Theme.space(12)
          readonly property int slot: count > 0
            ? Math.max(1, Math.floor((height - gap * Math.max(0, count - 1)) / count))
            : height

          Repeater {
            model: root.displayColumns

            StoreColumn {
              required property var modelData
              required property int index

              x: 0
              y: index * (cols.slot + cols.gap)
              width: cols.width
              height: cols.slot
              title: modelData.store.title
              icon: Model.storeIcon(modelData.store.key)
              headerRight: index === 0 ? parkedHost.reserve : 0
              onHeaderHeightChanged: if (index === 0) cols.sectionHeaderHeight = headerHeight
              onChartHeightChanged: if (index === 0) cols.storeChartHeight = chartHeight
              payload: root.payloads[modelData.store.key] || null
              metric: root.metric
              storeColor: Model.storeColor(modelData.store.key, modelData.index, root.palette, root.fallbackAccent)
              surfaceColor: Theme.mantle
              lineColor: Theme.foregroundDivider
              mutedColor: root.colMuted
              textColor: root.colText
              upColor: root.colGood
              downColor: root.colWarn
              infoColor: root.colInfo
              currentColor: root.colCurrent
              fontFamily: root.fontFamily
              onMetricChosen: function(id) { root.chooseMetric(id) }
              onStoreChosen: root.focusStore(modelData.store.key)
            }
          }
        }
        }
      }
    }
  }
}
