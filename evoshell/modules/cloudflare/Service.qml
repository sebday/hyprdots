import QtQuick
import Quickshell
import Quickshell.Io
import qs.commons
import "Api.js" as Api
import "Model.js" as Model

Item {
  id: root
  visible: false

  property var shell: null
  property var manifest: null
  property var settingsOverride: null

  readonly property string statusScript: Util.localPath(Qt.resolvedUrl("bin/cloudflare-status"))
  readonly property string tokenScript: Util.localPath(Qt.resolvedUrl("bin/load-token"))
  readonly property string passTokenPath: "apps/cloudflare/read-all"
  property string token: ""
  property bool hasData: false
  readonly property bool loggedIn: hasData
  property bool configLoaded: true

  property string accountId: ""
  property string accountName: ""

  property var workers: []
  property var pages: []
  property var buckets: []
  property var databases: []
  property var namespaces: []
  property var queues: []
  property var zones: []

  property string accountSubdomain: ""
  property var workerDomains: ({})
  property var workerDotDev: ({})

  property var analytics: emptyAnalytics()
  property var zoneInfo: ({})
  property var health: ({})

  property bool refreshing: false
  property bool analyticsRefreshing: false
  property double lastRefreshMs: 0
  property string lastError: ""
  property string actionStatus: ""
  property var projectDirs: ({})
  property var _pendingPurgeZone: null

  readonly property int refreshIntervalSec: intSetting("refreshIntervalSec", 60, 30, 3600)
  readonly property int analyticsIntervalSec: intSetting("analyticsIntervalSec", 900, 60, 7200)
  readonly property int deployRows: intSetting("deployRows", 8, 3, 30)
  readonly property int overviewDeployRows: intSetting("overviewDeployRows", 3, 1, 10)
  readonly property int errorRatePercent: intSetting("errorRatePercent", 1, 1, 100)
  readonly property string projectsRootOverride: String(setting("projectsRoot", "") || "").trim()
  readonly property var projectScanRoots: {
    if (projectsRootOverride !== "")
      return [projectsRootOverride]
    var home = Quickshell.env("HOME") || ""
    return Api.defaultLinuxProjectRoots(home, "")
  }
  readonly property var limits: ({
    workerRequestsPerDay: intSetting("workerRequestsPerDay", 0, 0, 1000000000),
    r2StorageGb: intSetting("r2StorageGb", 0, 0, 100000),
    d1RowsReadPerDay: intSetting("d1RowsReadPerDay", 0, 0, 100000000000)
  })

  readonly property bool busy: refreshing || analyticsRefreshing
  readonly property int failedDeploys: Model.failedDeployCount(
    Model.buildDeploys(workers, pages, deployRows, null))
  readonly property bool warning: !loggedIn || failedDeploys > 0 || analytics.workersOverErrorRate > 0

  function widgetSettings() {
    var defaults = (manifest && manifest.barWidget && manifest.barWidget.defaults)
      ? manifest.barWidget.defaults : {}
    var merged = {}
    for (var key in defaults) merged[key] = defaults[key]
    if (settingsOverride && typeof settingsOverride === "object") {
      for (var overrideKey in settingsOverride) {
        if (overrideKey !== "id") merged[overrideKey] = settingsOverride[overrideKey]
      }
      return merged
    }
    if (!shell || !shell.barConfig || !shell.barConfig.layout)
      return merged
    var layout = shell.barConfig.layout
    var sections = [layout.center, layout.left, layout.right]
    for (var s = 0; s < sections.length; s++) {
      var list = sections[s]
      if (!Array.isArray(list))
        continue
      for (var i = 0; i < list.length; i++) {
        var item = list[i]
        if (item && String(item.id) === "evo.cloudflare") {
          for (var k in item) {
            if (k !== "id") merged[k] = item[k]
          }
          return merged
        }
      }
    }
    return merged
  }

  function setting(name, fallback) {
    var settings = widgetSettings()
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  function intSetting(name, fallback, min, max) {
    var n = parseInt(String(setting(name, fallback)), 10)
    if (!isFinite(n)) n = fallback
    return Math.max(min, Math.min(max, n))
  }

  function emptyAnalytics() {
    return {
      loaded: false,
      workerRequests: 0, workerErrors: 0,
      r2Bytes: 0, r2Objects: 0,
      d1RowsRead: 0, d1RowsWritten: 0,
      aiNeurons: null, aiFreeNeurons: 10000,
      spendUsd: null, workersLimitUsd: null, durableLimitUsd: null,
      zoneRequests: 0, zoneBytes: 0, zoneThreats: 0,
      workersOverErrorRate: 0,
      requestHours: [],
      perWorker: ({}), perBucket: ({}), perDatabase: ({}), perZone: ({})
    }
  }

  function resourceState() {
    return {
      workers: workers, pages: pages, buckets: buckets, databases: databases,
      namespaces: namespaces, queues: queues, zones: zones,
      errorRateThreshold: errorRatePercent,
      accountSubdomain: accountSubdomain, workerDomains: workerDomains,
      workerDotDev: workerDotDev
    }
  }

  function applyZonesView(view, fromCache) {
    var mapped = Model.mapZonesView(view, root.errorRatePercent)
    if (!mapped.ok) {
      if (!fromCache) root.lastError = mapped.error
      return
    }
    root.workers = mapped.workers
    root.pages = mapped.pages
    root.buckets = mapped.buckets
    root.databases = mapped.databases
    root.namespaces = mapped.namespaces
    root.queues = mapped.queues
    root.zones = mapped.zones
    root.workerDomains = mapped.workerDomains
    root.zoneInfo = mapped.zoneInfo
    root.health = mapped.health
    root.analytics = mapped.analytics
    root.hasData = true
    root.lastRefreshMs = mapped.checkedMs
    root.lastError = mapped.error
  }

  JsonPollRunner {
    id: cachePoll
    active: false
    autoStart: false
    timeoutSec: 5
    maxStdoutBytes: 524288
    onPolled: function(json) {
      if (!root.hasData) root.applyZonesView(json, true)
    }
  }

  JsonPollRunner {
    id: statusPoll
    active: false
    autoStart: false
    timeoutSec: 40
    maxStdoutBytes: 524288
    onExited: function(exitCode, stdoutText, stderrText) {
      root.refreshing = false
      if (statusPoll.timedOut) {
        root.lastError = "request timed out"
        return
      }
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        root.lastError = String(stderrText || "").trim() || "Could not reach monitor Cloudflare API"
        return
      }
      var parsed = null
      try { parsed = JSON.parse(raw) } catch (e) {}
      if (!parsed || typeof parsed !== "object") {
        root.lastError = "Invalid response from monitor Cloudflare API"
        return
      }
      root.applyZonesView(parsed, false)
    }
  }

  Component.onCompleted: {
    if (root.statusScript)
      cachePoll.run(["bash", root.statusScript, "cache"])
    root.refresh(false)
  }

  function refresh(fresh) {
    if (!root.statusScript || statusPoll.running) return
    root.refreshing = true
    var cmd = fresh === true
      ? ["bash", root.statusScript, "--fresh"]
      : ["bash", root.statusScript]
    statusPoll.run(cmd)
  }

  // Account analytics arrive inside GET /api/cloudflare; kept for caller compatibility.
  function refreshAnalytics() {
    if (!root.analytics.loaded && !root.refreshing)
      root.refresh(false)
  }

  // Monitor already collects zone security/DNS and probes proxied hosts.
  // Explicit user clicks (force === true) request a fresh monitor refresh.
  function loadZoneInfo(zoneId, force) {
    if (force === true) root.refresh(true)
  }

  function checkHosts(hosts, force) {
    if (force === true) root.refresh(true)
  }

  function isAuthFailure(env) {
    if (!env) return false
    if (env.code === 10000) return true
    var message = String(env.error || "").toLowerCase()
    return message.indexOf("invalid access token") >= 0
      || message.indexOf("invalid token") >= 0
      || message.indexOf("authentication") >= 0
      || message.indexOf("unauthor") >= 0
      || message.indexOf("expired") >= 0
  }

  // Lazy token loader used only for explicit user-triggered cache purges.
  CommandRunner {
    id: passTokenLoad
    command: ["bash", root.tokenScript]
    onFinished: function(exitCode, stdoutText) {
      root.token = String(stdoutText || "").trim()
      var zone = root._pendingPurgeZone
      root._pendingPurgeZone = null
      if (!zone) return
      if (root.token === "") {
        root.flashStatus("Set a Cloudflare API token: pass insert " + root.passTokenPath)
        return
      }
      root.executePurgeZone(zone)
    }
  }

  component Request: Process {
    id: req

    property string stdoutBuf: ""
    property string stderrBuf: ""
    property string url: ""
    property string body: ""
    property var handler: null
    property string configText: ""

    stdinEnabled: true
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        req.stdoutBuf += chunk
        if (req.stdoutBuf.length > 262144) {
          req.signal(15)
          req.stdoutBuf = ""
        }
      }
    }
    stderr: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        req.stderrBuf += chunk
        if (req.stderrBuf.length > 4096) {
          req.signal(15)
          req.stderrBuf = ""
        }
      }
    }

    function send(targetUrl, postBody, onDone) {
      if (req.running) return false
      req.url = targetUrl
      req.body = postBody || ""
      req.handler = onDone
      req.configText = Api.curlConfig(root.token, targetUrl)
      req.command = postBody ? Api.curlPost(postBody) : Api.curlGet()
      req.stdinEnabled = true
      req.running = true
      return true
    }

    onStarted: {
      stdoutBuf = ""; stderrBuf = ""
      write(configText)
      configText = ""
      stdinEnabled = false
    }

    onExited: function(exitCode) {
      var text = String(req.stdoutBuf || "")
      var errorText = String(req.stderrBuf || "").trim()
      if (req.handler) req.handler(exitCode, text, errorText)
      req.handler = null
    }
  }

  Request { id: purgeReq }

  CommandRunner {
    id: projectScan
    onFinished: function(exitCode, stdoutText) {
      if (exitCode === 0) root.projectDirs = Api.parseProjectScan(stdoutText)
    }
  }

  function scanProjects() {
    if (projectScan.running) return
    var roots = root.projectScanRoots
    if (!roots || roots.length === 0) return
    var cmd = ["bash", "-c", Api.projectScanScript, "_"]
    for (var i = 0; i < roots.length; i++)
      cmd.push(String(roots[i]))
    projectScan.run(cmd)
  }

  function projectDirFor(name) {
    var dir = root.projectDirs[String(name || "")]
    return dir ? String(dir) : ""
  }

  function notify(title, body) {
    var notif = root.shell && typeof root.shell.serviceFor === "function"
      ? root.shell.serviceFor("evo.sys.notifications") : null
    if (notif && typeof notif.showBrief === "function") {
      notif.showBrief(Model.plain(title, 80), Model.plain(body || "", 180))
      return
    }
    Quickshell.execDetached(["notify-send", Model.plain(title, 80), Model.plain(body || "", 180)])
  }

  function validWorkerName(name) {
    return /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(String(name || ""))
  }

  function runInTerminal(argv, workingDirectory) {
    var cmd = ["ghostty"]
    if (workingDirectory) {
      var dir = String(workingDirectory)
      if (dir.charAt(0) !== "/") return
      var parts = dir.split("/")
      for (var i = 0; i < parts.length; i++) {
        if (parts[i] === "." || parts[i] === "..") return
      }
      cmd.push("--working-directory=" + dir)
    }
    cmd.push("-e", "bash", "-lc", "\"$@\"; printf '\\n[exit %s] press Enter to close' \"$?\"; read -r _", "_")
    for (var j = 0; j < argv.length; j++) cmd.push(argv[j])
    Quickshell.execDetached(cmd)
  }

  function copyToClipboard(value, label) {
    var text = String(value || "")
    if (text === "") return
    clipboard.payload = text
    clipboard.stdinEnabled = true
    clipboard.running = true
    root.flashStatus("Copied " + (label || "value"))
  }

  Process {
    id: clipboard
    property string payload: ""
    command: ["wl-copy"]
    stdinEnabled: true
    onStarted: {
      write(payload)
      payload = ""
      stdinEnabled = false
    }
  }

  function flashStatus(text) {
    root.actionStatus = Model.plain(text, 180)
    statusTimer.restart()
  }

  Timer {
    id: statusTimer
    interval: 2600
    onTriggered: root.actionStatus = ""
  }

  function tailWorker(name) {
    if (!validWorkerName(name)) return
    runInTerminal(["wrangler", "tail", String(name)])
    root.flashStatus("Tailing " + Model.plain(name, 80))
  }

  function deployProject(name) {
    if (!validWorkerName(name)) return
    var dir = projectDirFor(name)
    if (dir === "") {
      notify("Cloudflare", "No local wrangler project found for " + Model.plain(name, 80))
      return
    }
    runInTerminal(["wrangler", "deploy"], dir)
    root.flashStatus("Deploying " + Model.plain(name, 80))
  }

  function rollbackProject(name) {
    if (!validWorkerName(name)) return
    var dir = projectDirFor(name)
    if (dir === "") {
      notify("Cloudflare", "No local wrangler project found for " + Model.plain(name, 80))
      return
    }
    runInTerminal(["wrangler", "rollback"], dir)
    root.flashStatus("Rolling back " + Model.plain(name, 80))
  }

  function purgeZone(zone) {
    if (!zone || (!zone.id && !zone.name)) return
    if (purgeReq.running || passTokenLoad.running) return
    if (root.token === "") {
      root._pendingPurgeZone = zone
      passTokenLoad.run()
      return
    }
    root.executePurgeZone(zone)
  }

  function executePurgeZone(zone) {
    var zoneName = String(zone.name || zone.id || "")
    var zoneId = String(zone.id || "")
    if (/^[0-9a-f]{32}$/i.test(zoneId)) {
      root.sendPurge(zoneId, zoneName)
      return
    }
    root.flashStatus("Purging " + zoneName + "…")
    purgeReq.send(Api.zoneByNameUrl(zoneName), "", function(exitCode, text, errorText) {
      if (exitCode !== 0) {
        root.flashStatus("Purge failed: " + (errorText || "curl exited " + exitCode))
        return
      }
      var env = Api.parseEnvelope(text)
      var list = env.ok && Array.isArray(env.result) ? env.result : []
      var resolved = list.length > 0 ? String(list[0].id || "") : ""
      if (!/^[0-9a-f]{32}$/i.test(resolved)) {
        root.flashStatus("Purge failed: " + (env.ok ? "zone not found" : env.error))
        return
      }
      Qt.callLater(function() { root.sendPurge(resolved, zoneName) })
    })
  }

  function sendPurge(zoneId, zoneName) {
    root.flashStatus("Purging " + zoneName + "…")
    purgeReq.send(Api.purgeUrl(zoneId), JSON.stringify({ purge_everything: true }), function(exitCode, text, errorText) {
      if (exitCode !== 0) {
        root.flashStatus("Purge failed: " + (errorText || "curl exited " + exitCode))
        return
      }
      var env = Api.parseEnvelope(text)
      if (env.ok) {
        root.flashStatus("Purged " + zoneName)
        notify("Cloudflare", "Cache purged for " + zoneName)
        return
      }
      if (root.isAuthFailure(env)) {
        root.flashStatus("Purge refused — the API token lacks Cache Purge permission.")
        root.notify("Cloudflare", "Cache purge needs an API token with the Cache Purge permission.")
      } else {
        root.flashStatus("Purge failed: " + env.error)
      }
    })
  }

  Timer {
    id: resourceTimer
    interval: root.refreshIntervalSec * 1000
    repeat: true
    running: true
    onTriggered: root.refresh(false)
  }

  Timer {
    id: projectTimer
    interval: 600000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.scanProjects()
  }
}
