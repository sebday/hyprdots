import QtQuick
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "../../cloudflare/Model.js" as Cf

// Cloudflare overview under the AI chart. The bar icon and its panel are not
// mounted. This reads the cache the Cloudflare service writes.
Column {
  id: root

  property string fontFamily: Theme.font.family
  property color textColor: Theme.foreground
  property color mutedColor: Theme.muted
  property color surfaceColor: Theme.mantle

  spacing: Theme.space(8)

  readonly property string cachePath: Util.cachePath(Quickshell.env("HOME") || "", "cloudflare/status.json")
  property var mapped: ({ ok: false })
  readonly property string accountId: {
    var account = mapped && mapped.account ? mapped.account : null
    var id = account && account.id ? String(account.id).trim() : ""
    return id
  }

  function dashboardUrl(path) {
    var suffix = String(path || "")
    if (accountId)
      return "https://dash.cloudflare.com/" + accountId + suffix
    return "https://dash.cloudflare.com/"
  }
  readonly property bool ready: mapped && mapped.ok === true && mapped.analytics && mapped.analytics.loaded
  readonly property string requestsPill: root.ready
    ? Cf.formatExact(root.mapped.analytics.zoneRequests) + " requests"
    : ""
  readonly property var neuronCard: {
    var analytics = root.mapped && root.mapped.analytics ? root.mapped.analytics : null
    var ready = root.ready && analytics && analytics.aiNeurons !== null
    var over = ready && analytics.aiNeurons >= analytics.aiFreeNeurons
    return {
      id: "neurons",
      section: "cloudflare",
      label: "Neurons",
      value: ready ? Cf.formatCount(analytics.aiNeurons) : "—",
      unit: "",
      delta: "",
      compare: ready ? "of " + Cf.formatCount(analytics.aiFreeNeurons) + " free" : "",
      spark: [],
      priorSpark: [],
      tone: over ? "down" : "flat",
      valueColor: over ? Theme.urgent : Theme.cyan,
      selected: false,
      clickable: true
    }
  }
  readonly property color dim: mutedColor
  readonly property var limits: ({
    workerRequestsPerDay: 0,
    r2StorageGb: 0,
    d1RowsReadPerDay: 0
  })

  function applyCache() {
    var text = String(cacheFile.text() || "").trim()
    if (!text) {
      root.mapped = { ok: false }
      return
    }
    try {
      root.mapped = Cf.mapZonesView(JSON.parse(text), 1)
    } catch (e) {
      root.mapped = { ok: false, error: "Could not read Cloudflare data" }
    }
  }

  function cfState() {
    var m = root.mapped
    if (!m || m.ok !== true)
      return null
    return {
      workers: m.workers || [],
      pages: m.pages || [],
      buckets: m.buckets || [],
      databases: m.databases || [],
      namespaces: m.namespaces || [],
      queues: m.queues || [],
      zones: m.zones || [],
      errorRateThreshold: 1,
      accountSubdomain: "",
      workerDomains: m.workerDomains || {},
      workerDotDev: {}
    }
  }

  readonly property var upperTiles: {
    var m = root.mapped
    if (!m || m.ok !== true || !m.analytics || !m.analytics.loaded)
      return []
    var usage = Cf.buildUsage(m.analytics, root.limits)
    var out = [
      { kind: "usage", id: "period-spend", target: "spend" }
    ]
    var i
    for (i = 0; i < usage.length; i++) {
      var row = usage[i]
      if (!row || row.id === "worker-requests" || row.id === "worker-errors")
        continue
      out.push(row)
    }
    return out
  }

  readonly property var lowerTiles: {
    var m = root.mapped
    if (!m || m.ok !== true || !m.analytics || !m.analytics.loaded)
      return []
    var state = root.cfState()
    if (!state)
      return []
    var kinds = ["worker", "pages", "r2", "d1", "kv", "queue"]
    var out = []
    var i
    for (i = 0; i < kinds.length; i++) {
      var row = Cf.groupRow(kinds[i], state, m.analytics)
      if (row && row.count > 0)
        out.push(row)
    }
    return out
  }

  function rowKind(row) {
    if (!row)
      return ""
    if (row.kind === "usage") {
      if (row.id === "r2-storage")
        return "r2"
      if (row.id === "d1-reads")
        return "d1"
      if (row.id === "ai-neurons")
        return "ai"
      if (row.id === "period-spend")
        return "spend"
      return ""
    }
    if (row.kind === "group")
      return String(row.target || "")
    return ""
  }

  function openKind(kind) {
    var section = ""
    switch (String(kind || "")) {
    case "worker": section = "workers"; break
    case "pages": section = "pages"; break
    case "r2": section = "r2"; break
    case "d1": section = "d1"; break
    case "kv": section = "kv"; break
    case "queue": section = "queues"; break
    case "zone": section = "zones"; break
    case "ai":
      Quickshell.execDetached(["/usr/bin/brave", "--app=" + dashboardUrl("/ai/workers-ai")])
      return
    case "spend":
      Quickshell.execDetached(["/usr/bin/brave", "--app=" + dashboardUrl("/billing")])
      return
    }
    if (!section)
      return
    Quickshell.execDetached(["/usr/bin/brave", "--app=https://monitor.day.technology/cloudflare#" + section])
  }

  function tone(row) {
    if (!row)
      return Theme.accent
    var id = String(row.id || "")
    var target = String(row.target || "")
    if (id === "r2-storage" || target === "r2")
      return Theme.yellow
    if (id === "d1-reads" || target === "d1")
      return Theme.green
    if (id === "ai-neurons" || target === "ai")
      return Theme.cyan
    if (id === "period-spend" || target === "spend")
      return Theme.yellow
    if (target === "worker")
      return Theme.magenta
    if (target === "pages")
      return Theme.blue
    if (target === "kv")
      return Theme.orange
    if (target === "queue")
      return Theme.cyan
    return Theme.accent
  }

  function valueColor(row) {
    if (!row)
      return Theme.accent
    if (row.alarming || (row.kind === "usage" && row.metered && row.percent >= 0.9))
      return Theme.urgent
    var analytics = root.mapped && root.mapped.analytics ? root.mapped.analytics : null
    if (analytics && row.id === "ai-neurons" && analytics.aiNeurons !== null && analytics.aiNeurons >= analytics.aiFreeNeurons)
      return Theme.urgent
    if (analytics && row.id === "period-spend" && analytics.spendUsd !== null && analytics.spendUsd >= 10)
      return Theme.urgent
    return tone(row)
  }

  function tileValue(row) {
    if (row && (row.id === "ai-neurons" || row.id === "period-spend"))
      return root.costValue(row)
    return Cf.statValue(row, root.mapped.analytics)
  }

  function tileLabel(row) {
    if (row && (row.id === "ai-neurons" || row.id === "period-spend"))
      return root.costLabel(row)
    return Cf.statLabel(row, root.mapped.analytics)
  }

  function costValue(row) {
    var analytics = root.mapped && root.mapped.analytics ? root.mapped.analytics : null
    if (!analytics || !row)
      return "—"
    if (row.id === "ai-neurons")
      return analytics.aiNeurons === null ? "—" : Cf.formatCount(analytics.aiNeurons)
    if (row.id === "period-spend")
      return analytics.spendUsd === null ? "—" : Cf.formatUsd(analytics.spendUsd)
    return "—"
  }

  function costLabel(row) {
    if (!row)
      return ""
    if (row.id === "ai-neurons")
      return "Neurons"
    if (row.id === "period-spend")
      return "Period spend"
    return ""
  }

  function tileWidth(flowWidth, spacing, count) {
    var n = Math.max(1, count)
    return Math.max(1, (flowWidth - spacing * (n - 1)) / n)
  }

  FileView {
    id: cacheFile
    path: root.cachePath
    watchChanges: true
    printErrors: false
    onLoaded: root.applyCache()
    onLoadFailed: root.mapped = { ok: false }
    onFileChanged: reload()
  }

  MouseArea {
    width: parent.width
    height: cfHeader.implicitHeight
    cursorShape: Qt.PointingHandCursor
    onClicked: Quickshell.execDetached(["/usr/bin/brave", "--app=https://monitor.day.technology/cloudflare"])

    Row {
      id: cfHeader
      width: parent.width
      height: cfTitle.implicitHeight
      spacing: Theme.space(8)

      Text {
        id: cfTitle
        textFormat: Text.PlainText
        text: "Cloudflare"
        color: root.textColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.heading
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }

      Rectangle {
        visible: root.requestsPill !== ""
        radius: height / 2
        color: Theme.mixColors(root.surfaceColor, root.textColor, 0.08)
        width: requestsPillText.implicitWidth + Theme.space(16)
        height: requestsPillText.implicitHeight + Theme.space(4)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          id: requestsPillText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.requestsPill
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
          font.bold: true
        }
      }

      Text {
        visible: root.requestsPill !== ""
        textFormat: Text.PlainText
        text: "last 7 days"
        color: root.mutedColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        anchors.verticalCenter: parent.verticalCenter
      }
    }
  }

  Text {
    visible: !root.ready
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: root.mapped && root.mapped.error ? root.mapped.error : "Loading…"
    color: root.mapped && root.mapped.error ? Theme.urgent : root.dim
    font.family: root.fontFamily
    font.pixelSize: Theme.font.body
  }

  Flow {
    id: upperFlow
    width: parent.width
    spacing: Theme.space(8)
    visible: root.upperTiles.length > 0

    Repeater {
      model: root.upperTiles

      StatTile {
        required property var modelData
        width: root.tileWidth(upperFlow.width, upperFlow.spacing, root.upperTiles.length)
        value: root.tileValue(modelData)
        label: root.tileLabel(modelData)
        valueColor: root.valueColor(modelData)
        labelColor: root.mutedColor
        borderColor: Theme.foregroundDivider
        tileFill: root.surfaceColor
        chipBackground: Theme.background
        fontFamily: root.fontFamily
        clickable: root.rowKind(modelData) !== ""
        onClicked: root.openKind(root.rowKind(modelData))
      }
    }
  }

  Flow {
    id: lowerFlow
    width: parent.width
    spacing: Theme.space(8)
    visible: root.lowerTiles.length > 0

    Repeater {
      model: root.lowerTiles

      StatTile {
        required property var modelData
        width: root.tileWidth(lowerFlow.width, lowerFlow.spacing, root.lowerTiles.length)
        value: Cf.statValue(modelData, root.mapped.analytics)
        label: Cf.statLabel(modelData, root.mapped.analytics)
        valueColor: root.valueColor(modelData)
        labelColor: root.mutedColor
        borderColor: Theme.foregroundDivider
        tileFill: root.surfaceColor
        chipBackground: Theme.background
        fontFamily: root.fontFamily
        clickable: true
        onClicked: root.openKind(root.rowKind(modelData))
      }
    }
  }
}
