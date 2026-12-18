import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "../../cloudflare/Model.js" as Cf

// Cloudflare overview under the AI chart: the same tiles as the bar panel,
// without the 24h request chart. Reads the cache the bar widget already writes.
Column {
  id: root

  property string fontFamily: Theme.font.family
  property color textColor: Theme.foreground
  property color mutedColor: Theme.muted

  spacing: Theme.space(8)

  readonly property string cachePath: Util.cachePath(Quickshell.env("HOME") || "", "cloudflare/status.json")
  property var mapped: ({ ok: false })
  readonly property bool ready: mapped && mapped.ok === true && mapped.analytics && mapped.analytics.loaded
  readonly property color dim: Qt.darker(textColor, 1.4)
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
    var state = root.cfState()
    var usage = Cf.buildUsage(m.analytics, root.limits)
    var out = []
    var i
    for (i = 0; i < usage.length; i++) {
      var row = usage[i]
      if (!row || row.id === "worker-requests" || row.id === "worker-errors")
        continue
      out.push(row)
    }
    var workers = state ? Cf.groupRow("worker", state, m.analytics) : null
    if (workers && workers.count > 0)
      out.push(workers)
    return out
  }

  readonly property var lowerTiles: {
    var m = root.mapped
    if (!m || m.ok !== true || !m.analytics || !m.analytics.loaded)
      return []
    var state = root.cfState()
    if (!state)
      return []
    var kinds = ["pages", "r2", "d1", "kv", "queue"]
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
    }
    if (!section)
      return
    Quickshell.execDetached(["xdg-open", "https://monitor.day.technology/cloudflare#" + section])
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
    return tone(row)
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

  PanelHero {
    width: parent.width
    title: "Cloudflare"
    foreground: root.textColor
    fontFamily: root.fontFamily

    iconComponent: Component {
      MouseArea {
        implicitWidth: logo.implicitWidth
        implicitHeight: logo.implicitHeight
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: Quickshell.execDetached(["xdg-open", "https://monitor.day.technology/cloudflare"])

        Text {
          id: logo
          textFormat: Text.PlainText
          text: "󰊠"
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.display
          opacity: 0.92
        }
      }
    }

    trailingControl: Component {
      MouseArea {
        implicitWidth: 34
        implicitHeight: 34
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.openKind("zone")

        ToolTip.visible: containsMouse
        ToolTip.text: "Zones"
        ToolTip.delay: 400

        Rectangle {
          anchors.fill: parent
          radius: Theme.cornerRadius
          color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
        }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: Cf.glyphFor("zone")
          color: Theme.accent
          font.family: root.fontFamily
          font.pixelSize: Theme.font.title
          font.bold: true
        }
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
        value: Cf.statValue(modelData, root.mapped.analytics)
        label: Cf.statLabel(modelData, root.mapped.analytics)
        valueColor: root.valueColor(modelData)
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
        fontFamily: root.fontFamily
        clickable: true
        onClicked: root.openKind(root.rowKind(modelData))
      }
    }
  }
}
