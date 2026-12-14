import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Api.js" as Api
import "Model.js" as Model
import "components"

Panel {
  id: root
  moduleName: "evo.cloudflare"
  ipcTarget: "evo.cloudflare"
  manageIpc: !!root.hostWidget && root.hostWidget.ownsIpc

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: Theme.foreground
  readonly property color urgent: bar ? bar.urgent : Theme.urgent
  readonly property color accent: Theme.accent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property color themeGreen: Theme.green
  readonly property color themeYellow: Theme.yellow
  readonly property color themeOrange: Theme.orange
  readonly property color themeMagenta: Theme.magenta
  readonly property color themeBlue: Theme.blue
  readonly property color themeCyan: Theme.cyan
  readonly property color surface: Theme.popups.background
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family

  readonly property var cf: hostWidget && hostWidget.cf ? hostWidget.cf : null

  readonly property string accountLegendLabel: {
    if (!cf)
      return ""
    void cf.accountName
    void cf.accountId
    if (cf.accountName !== "")
      return cf.accountName
    return ""
  }

  property double nowMs: Date.now()

  readonly property var rows: {
    if (!cf)
      return []
    void cf.lastRefreshMs
    void cf.loggedIn
    void cf.accountId
    void cf.refreshing
    void cf.analyticsRefreshing
    void cf.workers.length
    void cf.pages.length
    void cf.buckets.length
    void cf.databases.length
    void cf.namespaces.length
    void cf.queues.length
    void cf.zones.length
    void cf.analytics.loaded
    void cf.analytics.workerRequests
    void cf.analytics.requestHours
    void cf.analytics.workerErrors
    void cf.analytics.r2Bytes
    void cf.analytics.d1RowsRead
    return buildRows()
  }

  readonly property var groupedSections: {
    var sourceRows = root.rows
    void sourceRows.length
    return groupedSectionsFromRows(sourceRows)
  }

  readonly property var usageSection: sectionByTitle("USAGE")
  readonly property int usageStatCount: {
    var rows = usageSection.rows || []
    var count = 0
    for (var i = 0; i < rows.length; i++) {
      if (rows[i] && rows[i].id !== "worker-requests" && rows[i].id !== "worker-errors") count++
    }
    return count
  }
  readonly property var workersGroup: {
    var rows = resourcesSection.rows || []
    for (var i = 0; i < rows.length; i++) {
      if (rows[i] && rows[i].target === "worker") return rows[i]
    }
    return null
  }
  readonly property int upperStatCount: usageStatCount + (workersGroup ? 1 : 0)
  readonly property var resourcesSection: sectionByTitle("RESOURCES")
  readonly property var attentionSection: sectionByTitle("NEEDS ATTENTION")

  readonly property bool hasDisplaySections:
    root.usageSection.rows.length > 0
    || root.resourcesSection.rows.length > 0
    || root.attentionSection.rows.length > 0
    || root.zoneRows.length > 0

  readonly property bool iconActive: cf && cf.loggedIn && !cf.warning
  readonly property string barTooltip: {
    if (!cf) return "Cloudflare"
    if (cf.accountName !== "") return Model.plain(cf.accountName)
    if (cf.lastError !== "") return Model.plain(cf.lastError)
    return cf.loggedIn ? "Cloudflare" : "Cloudflare — not logged in"
  }

  function sectionByTitle(title) {
    var sections = root.groupedSections
    void sections.length
    for (var i = 0; i < sections.length; i++) {
      if (String(sections[i].title || "").toUpperCase() === title)
        return sections[i]
    }
    return { title: title, rows: [] }
  }

  function buildRows() {
    if (!cf)
      return []
    return Model.buildRows(cf.resourceState(), cf.analytics, {
      deployRows: cf.deployRows,
      overviewDeployRows: cf.overviewDeployRows,
      limits: cf.limits,
      filter: "",
      route: "",
      tokenRows: Api.tokenShortcuts(cf.accountId)
    })
  }

  function groupedSectionsFromRows(sourceRows) {
    var rows = sourceRows || []
    var out = []
    var currentKey = null
    var current = null
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i]
      var key = String(row.section !== undefined ? row.section : "")
      if (key !== currentKey) {
        currentKey = key
        var sectionTitle = String(row.sectionTitle || row.section || "")
        if (!sectionTitle && row.kind === "group" && row.target === "token")
          sectionTitle = "CREATE A TOKEN"
        current = { title: sectionTitle, key: key, rows: [] }
        out.push(current)
      }
      if (current)
        current.rows.push(row)
    }
    return out.filter(function(section) {
      return String(section.title || "") !== "CREATE A TOKEN"
    })
  }

  // Replaces the overview when set. Every resource of `kind` when `name` is
  // empty, otherwise that one resource. `from` is the list an item was opened
  // from, so Esc can step back to it.
  property var detail: null
  // Last non-null detail, kept so the view keeps its content while it closes.
  property var shownDetail: ({ kind: "", name: "", from: "" })
  readonly property bool detailOpen: detail !== null
  property bool zonesExpanded: false
  onDetailChanged: {
    if (detail) shownDetail = detail
    else if (zonesExpanded) Qt.callLater(root.ensureZoneListData)
  }

  readonly property int mainWidth: panel.fittedContentWidth(Theme.space(380))
  readonly property int detailInnerWidth: keyCatcher.width > 0 ? keyCatcher.width : root.mainWidth

  readonly property var detailListRows: {
    void root.rows
    var d = root.shownDetail
    if (!cf || !d.kind || d.name) return []
    return Model.typeRows(d.kind, cf.resourceState(), cf.analytics)
  }

  readonly property var detailItem: {
    void root.rows
    var d = root.shownDetail
    if (!cf || !d.kind || !d.name) return null
    return Model.resourceFor(d.kind, d.name, cf.resourceState(), cf.analytics)
  }

  readonly property var detailFieldRows: {
    if (!cf || !root.detailItem) return []
    return Model.detailFields(root.detailItem, cf.resourceState(), cf.analytics, root.nowMs)
  }

  readonly property var detailListPills: {
    if (!cf) return []
    var rows = root.detailListRows
    var out = []
    for (var i = 0; i < rows.length; i++)
      out.push(Model.listPills(rows[i], cf.analytics, cf.health, root.nowMs))
    return out
  }
  readonly property var listColumnWidths: columnWidths(root.detailListPills)

  readonly property var zoneRows: {
    if (!cf) return []
    void cf.analytics
    void cf.zones.length
    void cf.lastRefreshMs
    return Model.typeRows("zone", cf.resourceState(), cf.analytics)
  }
  readonly property var zonePills: {
    if (!cf) return []
    void root.nowMs
    var rows = root.zoneRows
    var out = []
    for (var i = 0; i < rows.length; i++)
      out.push(Model.listPills(rows[i], cf.analytics, cf.health, root.nowMs))
    return out
  }
  readonly property var zoneColumnWidths: columnWidths(root.zonePills)

  readonly property var zoneInfoEntry: {
    if (!cf || !root.detailItem || root.detailItem.kind !== "zone") return null
    return cf.zoneInfo[root.detailItem.id] || null
  }

  readonly property var securityRows: root.detailItem && root.detailItem.kind === "zone"
    ? Model.securityChecks(root.detailItem.raw, root.zoneInfoEntry) : []
  readonly property int securityPillWidth: {
    var rows = []
    for (var i = 0; i < root.securityRows.length; i++) rows.push([root.securityRows[i].pill])
    var widths = columnWidths(rows)
    return widths.length ? widths[0] : 0
  }

  readonly property int securityLabelWidth: {
    var widest = 0
    for (var i = 0; i < root.securityRows.length; i++)
      widest = Math.max(widest, Math.ceil(pillMetrics.advanceWidth(root.securityRows[i].label)))
    var cell = (root.detailInnerWidth - Theme.spacing.lg) / 2
    return Math.max(0, Math.min(widest, cell - root.securityPillWidth - Theme.spacing.md))
  }

  readonly property var detailHosts: {
    var item = root.detailItem
    if (!item) return []
    if (item.kind === "zone") return Model.webHosts(item.raw, root.zoneInfoEntry ? root.zoneInfoEntry.dns : [])
    if (item.kind === "pages") return Model.pagesHosts(item.raw)
    if (item.kind === "worker" && item.liveHost) return [{ host: String(item.liveHost).toLowerCase(), proxied: true }]
    return []
  }

  readonly property var hostPills: {
    if (!cf) return []
    var out = []
    for (var i = 0; i < root.detailHosts.length; i++) {
      var h = root.detailHosts[i]
      var entry = cf.health[h.host]
      var settled = entry && entry.state !== "checking"
      out.push([
        Model.pill(h.proxied ? "" : "dns only", ""),
        Model.pill(settled && entry.ms > 0 ? entry.ms + " ms" : "", ""),
        entry ? Model.healthPill(entry) : Model.pill("check", "info")
      ])
    }
    return out
  }
  readonly property var hostColumnWidths: columnWidths(root.hostPills)

  property FontMetrics pillMetrics: FontMetrics {
    font.family: root.fontFamily
    font.pixelSize: Theme.font.caption
    font.bold: true
  }
  readonly property int pillPadding: Theme.space(7)

  // Widest pill per column across every row, so the columns line up.
  function columnWidths(pillRows) {
    var widths = []
    for (var r = 0; r < pillRows.length; r++) {
      var row = pillRows[r] || []
      for (var c = 0; c < row.length; c++) {
        var text = row[c] ? row[c].text : ""
        var w = text ? Math.ceil(pillMetrics.advanceWidth(text)) + pillPadding * 2 : 0
        widths[c] = Math.max(widths[c] || 0, w)
      }
    }
    return widths
  }

  function toneColor(tone) {
    switch (tone) {
    case "good": return themeGreen
    case "warn": return themeYellow
    case "bad": return urgent
    case "info": return accent
    }
    return foreground
  }

  onDetailListRowsChanged: Qt.callLater(root.ensureDetailData)
  onDetailItemChanged: Qt.callLater(root.ensureDetailData)
  onDetailHostsChanged: Qt.callLater(root.ensureDetailData)
  onZoneRowsChanged: Qt.callLater(root.ensureZoneListData)

  // Probes and zone lookups only run for what the pane is showing. DNS-only
  // hosts are often mail or verification records, so they wait for a click.
  function ensureDetailData() {
    if (!cf || !root.opened || !root.detail) return
    var hosts = []
    var i
    if (!root.detail.name) {
      var rows = root.detailListRows
      for (i = 0; i < rows.length; i++) if (rows[i].liveHost) hosts.push(rows[i].liveHost)
      cf.checkHosts(hosts, false)
      return
    }
    var item = root.detailItem
    if (!item) return
    if (item.kind === "zone") cf.loadZoneInfo(item.id, false)
    for (i = 0; i < root.detailHosts.length; i++)
      if (root.detailHosts[i].proxied) hosts.push(root.detailHosts[i].host)
    cf.checkHosts(hosts, false)
  }

  // Status pills are only needed while the zones table is open.
  function ensureZoneListData() {
    if (!cf || !root.opened || root.detail || !root.zonesExpanded) return
    var hosts = []
    var rows = root.zoneRows
    for (var i = 0; i < rows.length; i++)
      if (rows[i].liveHost) hosts.push(rows[i].liveHost)
    cf.checkHosts(hosts, false)
  }

  function toggleZones() {
    zonesExpanded = !zonesExpanded
    if (zonesExpanded) ensureZoneListData()
  }

  function rowKind(row) {
    if (!row) return ""
    if (row.kind === "usage") {
      switch (String(row.id || "")) {
      case "worker-requests":
      case "worker-errors": return "worker"
      case "r2-storage": return "r2"
      case "d1-reads": return "d1"
      }
      return ""
    }
    if (row.kind === "group") return row.target === "token" ? "" : String(row.target || "")
    if (row.kind === "deploy") return String(row.target || "")
    if (row.kind === "empty" || row.kind === "note") return ""
    return String(row.kind || "")
  }

  function kindSelected(kind) {
    return !!root.detail && !root.detail.name && root.detail.kind === kind
  }

  function entrySelected(row) {
    return !!root.detail && !!root.detail.name
      && root.detail.kind === rowKind(row) && root.detail.name === String(row.name || "")
  }

  function showKind(kind) {
    if (!kind) return
    root.detail = kindSelected(kind) ? null : { kind: kind, name: "", from: "" }
  }

  function showItem(row, from) {
    var kind = rowKind(row)
    if (!kind) return
    if (!from && entrySelected(row)) {
      root.detail = null
      return
    }
    root.detail = { kind: kind, name: String(row.name || ""), from: from || "" }
  }

  function selectRow(row) {
    if (!row || !cf) return
    if (row.kind === "usage" || row.kind === "group") showKind(rowKind(row))
    else showItem(row, "")
  }

  function stepBack() {
    if (!root.detail) return
    root.detail = root.detail.name && root.detail.from
      ? { kind: root.detail.from, name: "", from: "" }
      : null
  }

  function rowGlyph(row) { return Model.rowGlyph(row) }
  function rowTitle(row) { return Model.rowTitle(row) }
  function statValue(row) { return Model.statValue(row, cf ? cf.analytics : null) }
  function statLabel(row) { return Model.statLabel(row, cf ? cf.analytics : null) }
  function rowClickable(row) { return Model.rowClickable(row) }
  function deployMetaLine(row) { return Model.deployMetaLine(row, root.nowMs) }
  function activityStatusLabel(row) { return Model.activityStatusLabel(row) }
  function activityTimeLabel(row) { return Model.activityTimeLabel(row, root.nowMs) }

  function statTone(row) {
    if (!row)
      return accent
    var id = String(row.id || "")
    var target = String(row.target || "")
    if (id === "r2-storage" || target === "r2") return themeYellow
    if (id === "d1-reads" || target === "d1") return themeGreen
    if (target === "worker") return themeMagenta
    if (target === "pages") return themeBlue
    if (target === "kv") return themeOrange
    if (target === "queue") return themeCyan
    return accent
  }

  function statValueColor(row) {
    if (!row)
      return accent
    if (row.alarming || (row.kind === "usage" && row.metered && row.percent >= 0.9))
      return urgent
    return statTone(row)
  }

  function activityStatusColor(row) {
    if (!row)
      return foreground
    if (row.failed || row.alarming)
      return urgent
    return accent
  }

  function refresh() {
    if (!cf) return
    cf.refresh()
    if (!cf.analytics.loaded)
      cf.refreshAnalytics()
  }

  function openFromHotkey() {
    root.controller.show()
    refresh()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  Component.onCompleted: refresh()

  onOpenedChanged: {
    if (opened) {
      detail = null
      zonesExpanded = false
      nowMs = Date.now()
      refresh()
      tickTimer.start()
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    } else {
      tickTimer.stop()
    }
  }

  Timer {
    id: tickTimer
    interval: 30000
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }



  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: root.mainWidth
    contentHeight: panel.fittedContentHeight(
      root.detailOpen ? detailPane.contentImplicitHeight : column.implicitHeight,
      Theme.space(820))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: {
        if (root.detailOpen) root.stepBack()
        else root.close()
      }
      onTabRequested: function(direction) {
        if (root.bar && typeof root.bar.switchPanelFrom === "function")
          root.bar.switchPanelFrom(root.barIdentity, direction)
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        visible: !root.detailOpen
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          spacing: Theme.space(12)

          PanelHero {
            width: parent.width
            title: root.accountLegendLabel || "Cloudflare"
            meta: cf && cf.actionStatus !== "" ? cf.actionStatus : (cf && cf.busy ? "Refreshing…" : "")
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.iconActive ? 1 : 0.7

            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: "󰊠"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Theme.font.display
                opacity: 0.92
              }
            }

            trailingControl: Component {
              Rectangle {
                implicitWidth: zoneCount.implicitWidth + Theme.spacing.lg * 2
                implicitHeight: zoneCount.implicitHeight + Theme.spacing.sm * 2
                radius: implicitHeight / 2
                color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)

                Text {
                  id: zoneCount
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: cf ? String(cf.zones.length) : "0"
                  color: root.accent
                  font.family: root.fontFamily
                  font.pixelSize: Theme.font.displayLarge
                  font.bold: true
                }
              }
            }
          }

          RequestsChart {
            id: requestsChart
            visible: cf && cf.analytics && cf.analytics.loaded
            width: parent.width
            hours: cf && cf.analytics && cf.analytics.requestHours ? cf.analytics.requestHours : []
            totalText: cf && cf.analytics ? Model.formatCount(cf.analytics.workerRequests) : "—"
            errorText: cf && cf.analytics ? Model.formatCount(cf.analytics.workerErrors) : "—"
            errorCount: cf && cf.analytics ? (Number(cf.analytics.workerErrors) || 0) : 0
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            clickable: true
            selected: root.kindSelected("worker")
            onClicked: root.showKind("worker")
          }

          Flow {
            id: usageFlow
            width: parent.width
            spacing: Theme.space(8)
            visible: root.upperStatCount > 0

            Repeater {
              model: root.usageSection.rows

              StatTile {
                required property var modelData
                visible: modelData.id !== "worker-requests" && modelData.id !== "worker-errors"
                width: {
                  var n = Math.max(1, root.upperStatCount)
                  return (usageFlow.width - usageFlow.spacing * (n - 1)) / n
                }
                value: root.statValue(modelData)
                label: root.statLabel(modelData)
                valueColor: root.statValueColor(modelData)
                clickable: root.rowClickable(modelData)
                selected: root.kindSelected(root.rowKind(modelData))
                onClicked: root.selectRow(modelData)
              }
            }

            StatTile {
              visible: root.workersGroup !== null
              width: {
                var n = Math.max(1, root.upperStatCount)
                return (usageFlow.width - usageFlow.spacing * (n - 1)) / n
              }
              value: root.statValue(root.workersGroup)
              label: root.statLabel(root.workersGroup)
              valueColor: root.statValueColor(root.workersGroup)
              clickable: root.rowClickable(root.workersGroup)
              selected: root.kindSelected("worker")
              onClicked: root.selectRow(root.workersGroup)
            }
          }

          Flow {
            id: resourceFlow
            width: parent.width
            spacing: Theme.space(8)
            visible: root.resourcesSection.rows.length > 0

            Repeater {
              model: root.resourcesSection.rows

              StatTile {
                required property var modelData
                visible: modelData.target !== "zone" && modelData.target !== "worker"
                width: (resourceFlow.width - resourceFlow.spacing * 3) / 4
                value: root.statValue(modelData)
                label: root.statLabel(modelData)
                valueColor: root.statValueColor(modelData)
                clickable: root.rowClickable(modelData)
                selected: root.kindSelected(root.rowKind(modelData))
                onClicked: root.selectRow(modelData)
              }
            }
          }

          PanelSectionHeader {
            visible: root.attentionSection.rows.length > 0
            width: parent.width
            text: "NEEDS ATTENTION"
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Column {
            width: parent.width
            spacing: 0
            visible: root.attentionSection.rows.length > 0

            Repeater {
              model: root.attentionSection.rows

              ActivityEntry {
                required property var modelData
                required property int index
                width: column.width
                row: modelData
                host: root
                showDivider: index < root.attentionSection.rows.length - 1
              }
            }
          }

          Column {
            id: zonesBlock
            visible: root.zoneRows.length > 0
            width: parent.width
            spacing: Theme.space(8)

            MouseArea {
              id: zonesToggle
              width: parent.width
              implicitHeight: zonesHeader.implicitHeight
              height: zonesHeader.implicitHeight
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.toggleZones()

              Rectangle {
                anchors.fill: parent
                radius: Theme.cornerRadius
                visible: zonesToggle.containsMouse
                color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05)
              }

              RowLayout {
                id: zonesHeader
                width: parent.width
                spacing: Theme.spacing.md

                Item {
                  Layout.preferredWidth: 34
                  Layout.preferredHeight: 34

                  Rectangle {
                    anchors.fill: parent
                    radius: Theme.cornerRadius
                    color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)
                  }

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: Model.glyphFor("zone")
                    color: root.accent
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.title
                    font.bold: true
                  }
                }

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: 0

                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: "Zones"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.title
                    font.bold: true
                    elide: Text.ElideRight
                  }

                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.zoneRows.length + " total"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.caption
                    font.bold: true
                    elide: Text.ElideRight
                  }
                }

                Text {
                  Layout.alignment: Qt.AlignVCenter
                  textFormat: Text.PlainText
                  text: root.zonesExpanded ? "\uf078" : "\uf054"
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Theme.font.caption
                }
              }
            }

            Column {
              id: zonesColumn
              visible: root.zonesExpanded
              width: parent.width
              spacing: 0

              Repeater {
                model: root.zoneRows

                ResourceEntry {
                  required property var modelData
                  required property int index
                  width: zonesColumn.width
                  panelRoot: root
                  row: modelData
                  pills: root.zonePills[index] ? root.zonePills[index] : []
                  pillWidths: root.zoneColumnWidths
                  openedFrom: ""
                  showDivider: index < root.zoneRows.length - 1
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            visible: !!(cf && cf.lastError)
            text: (cf && cf.lastError) ? cf.lastError : ""
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            visible: !root.hasDisplaySections && (!cf || cf.lastError === "")
            text: !cf ? "Loading…" : (cf.busy ? "Loading…" : (cf.loggedIn ? "No data" : "Not logged in"))
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            horizontalAlignment: Text.AlignHCenter
          }
        }
      }

      DetailPane {
        id: detailPane
        panelRoot: root
        anchors.fill: parent
        visible: root.detailOpen
      }
    }
  }
}
