import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.secmon"
  ipcTarget: "evo.secmon"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: bar && bar.barForeground ? bar.barForeground : Theme.foreground
  readonly property color urgent: bar ? bar.urgent : Theme.urgent
  readonly property color accent: Theme.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family

  readonly property string statusScript: Util.localPath(Qt.resolvedUrl("bin/secmon-status"))
  readonly property string agentScript: Util.localPath(Qt.resolvedUrl("bin/secmon-baseline-agent"))
  readonly property string host: String(setting("host", "zotac"))
  readonly property int backgroundPollMs: Math.max(60, parseInt(setting("refreshIntervalSec", 300), 10) || 300) * 1000
  readonly property int openPollMs: 60000
  readonly property int maxRows: 12

  readonly property string glyphOk: String.fromCodePoint(0xF0565)
  readonly property string glyphAlert: String.fromCodePoint(0xF0ECC)
  readonly property string glyphUnknown: String.fromCodePoint(0xF0499)

  property bool loading: true
  property var data: Model.emptyData()

  readonly property bool hasData: !!(data && data.generatedAt)
  readonly property bool stale: Model.isStale(data)
  readonly property bool iconError: hasData && (Model.alarming(data) || Model.unhealthyTargets(data).length > 0)
  readonly property bool iconMuted: !hasData || stale
  readonly property string iconGlyph: !hasData || stale ? glyphUnknown : (Model.issueCount(data) > 0 && Model.rank(Model.worst(data)) >= Model.rank("medium") ? glyphAlert : glyphOk)
  readonly property string barTooltip: Model.barTooltip(data, loading)
  readonly property var displayFindings: Model.openFindings(data).slice(0, maxRows)
  readonly property string findingsFooter: Model.findingsFooter(data, displayFindings.length)
  readonly property int openCount: Model.openCount(data)
  readonly property int issueCount: Model.issueCount(data)
  readonly property var displayHosts: Model.hostTargets(data)
  readonly property var cfTarget: Model.cloudflareTarget(data)
  readonly property var auditStat: Model.auditTarget(data)
  readonly property int bottomRowCount: (cfTarget ? 1 : 0) + (data && data.network ? 1 : 0) + (auditStat ? 1 : 0)
  readonly property string glyphAgent: String.fromCodePoint(0xF06A9)
  readonly property string glyphHide: String.fromCodePoint(0xF0208)
  property string hideError: ""
  property var pendingHides: []
  property bool publishPending: false

  function severityColor(sev) {
    switch (String(sev || "")) {
    case "critical":
    case "high":
      return root.urgent
    case "medium":
      return Theme.mixColors(root.urgent, root.foreground, 0.45)
    case "low":
      return root.foreground
    default:
      return root.dim
    }
  }

  function applyPayload(raw) {
    data = Model.merge(data, Model.parsePayload(raw))
    loading = false
  }

  function refresh() {
    if (!statusScript || statusProc.running || root.publishPending) return
    statusProc.run(["bash", statusScript, "status", root.host])
  }

  // Opening the panel publishes current engine findings, then reloads the monitor snapshot.
  function publishThenRefresh() {
    if (!statusScript || !root.host) {
      root.publishPending = false
      root.refresh()
      return
    }
    if (publishProc.running) return
    root.publishPending = true
    root.loading = true
    if (!publishProc.run(["bash", statusScript, "publish", root.host])) {
      root.publishPending = false
      root.refresh()
    }
  }

  // A terminal agent reads the live open list and accepts only the facets that look intentional.
  // Class TUI.float is the Hyprland floating-window tag: float, center, 1600x900.
  function openBaselineAgent() {
    if (!agentScript || !root.host) return
    Quickshell.execDetached([
      "/usr/bin/ghostty",
      "--gtk-single-instance=false",
      "--class=TUI.float",
      "-e", "bash", agentScript, root.host
    ])
    root.close()
  }

  function hideFinding(finding) {
    var fp = String(finding && finding.fingerprint ? finding.fingerprint : "")
    var seen = String(finding && finding.firstSeen ? finding.firstSeen : "")
    if (!fp || !seen) return
    root.hideError = ""
    root.data = Model.withoutFinding(root.data, fp, seen)
    root.pendingHides = root.pendingHides.concat([{ fingerprint: fp, firstSeen: seen }])
    pumpHides()
  }

  function pumpHides() {
    if (hideProc.running || !root.pendingHides.length) return
    var next = root.pendingHides[0]
    root.pendingHides = root.pendingHides.slice(1)
    hideProc.command = ["bash", statusScript, "hide", root.host, next.fingerprint, next.firstSeen]
    hideProc.running = true
  }

  function openReport(target) {
    Quickshell.execDetached(["xdg-open", Model.targetAnchor(root.data.reportUrl, target)])
    root.close()
  }

  function openFromHotkey() {
    // Block the open-time poll until publish finishes, otherwise it reloads the previous snapshot.
    root.publishPending = true
    root.controller.show()
    root.publishThenRefresh()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  Component.onCompleted: {
    cacheProc.run(["bash", statusScript, "cache"])
    refresh()
  }

  onOpenedChanged: if (opened) Qt.callLater(function() { keyCatcher.forceActiveFocus() })

  JsonPollRunner {
    id: cacheProc
    active: false
    autoStart: false
    // A probe flood used to push the cached payload past the default 256KB
    // cap. The status script now keeps medium and above; this leaves room
    // for that list to grow without the panel sticking on a stale parse.
    maxStdoutBytes: 1048576
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (raw && !root.hasData) root.applyPayload(raw)
    }
  }

  JsonPollRunner {
    id: statusProc
    active: false
    autoStart: false
    maxStdoutBytes: 1048576
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (raw) root.applyPayload(raw)
      else root.loading = false
    }
  }

  JsonPollRunner {
    id: publishProc
    active: false
    autoStart: false
    timeoutSec: 70
    maxStdoutBytes: 65536
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      root.publishPending = false
      if (raw) {
        var parsed = Model.parsePayload(raw)
        if (!parsed.ok) root.data = Model.merge(root.data, parsed)
      } else {
        root.data = Model.merge(root.data, { ok: false, error: "Couldn't publish secmon findings" })
      }
      // Process.running can still be true in this handler, so reload on the next tick.
      Qt.callLater(root.refresh)
    }
  }

  Process {
    id: hideProc
    property string stdoutBuf: ""
    onStarted: stdoutBuf = ""
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) { hideProc.stdoutBuf += chunk }
    }
    onExited: {
      var res = Model.parsePayload(stdoutBuf)
      if (!res.ok) {
        root.hideError = res.error || "Couldn't hide that finding"
        root.pendingHides = []
        root.refresh()
        return
      }
      if (root.pendingHides.length) {
        root.pumpHides()
        return
      }
      root.refresh()
    }
  }

  PollTimer {
    open: root.opened
    closedMs: root.backgroundPollMs
    openMs: root.openPollMs
    onPoll: root.refresh()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Theme.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Theme.space(620))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: panelFlick
        anchors.fill: parent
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

          MouseArea {
            width: parent.width
            height: hero.implicitHeight
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openReport("")

            PanelHero {
              id: hero
              width: parent.width
              title: "Security"
              meta: Model.heroMeta(root.data, root.loading)
              foreground: root.foreground
              fontFamily: root.fontFamily
              iconOpacity: root.iconMuted ? 0.5 : 1

              iconComponent: Component {
                Text {
                  textFormat: Text.PlainText
                  text: root.iconGlyph
                  color: root.iconError ? root.urgent : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Theme.font.display
                  opacity: 0.92
                }
              }

              trailingControl: Component {
                Row {
                  spacing: Theme.space(8)

                  Item {
                    visible: root.hasData && root.issueCount > 0
                    width: visible ? agentButton.width : 0
                    height: countBadge.height

                    HeaderIconButton {
                      id: agentButton
                      anchors.verticalCenter: parent.verticalCenter
                      icon: root.glyphAgent
                      tooltip: "Review open issues with an agent and commit them to the baseline"
                      iconColor: root.dim
                      hoverColor: root.accent
                      onClicked: root.openBaselineAgent()
                    }
                  }

                  CountBadge {
                    id: countBadge
                    visible: root.hasData
                    value: root.openCount
                    fillColor: root.openCount > 0 ? root.severityColor(Model.worst(root.data)) : root.accent
                  }
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            visible: text !== ""
            text: root.hideError
              ? root.hideError
              : (root.data.error ? root.data.error + (root.hasData ? " · showing the last result" : "") : "")
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Theme.font.bodySmall
            wrapMode: Text.WordWrap
          }

          Column {
            visible: root.displayHosts.length > 0 || root.bottomRowCount > 0
            width: parent.width
            spacing: Theme.space(10)

            Row {
              visible: root.displayHosts.length > 0
              width: parent.width
              spacing: Theme.space(10)

              Repeater {
                model: root.displayHosts

                TargetTile {
                  required property var modelData
                  width: (column.width - Theme.space(10) * (root.displayHosts.length - 1)) / Math.max(1, root.displayHosts.length)
                  target: modelData
                }
              }
            }

            Row {
              visible: root.bottomRowCount > 0
              width: parent.width
              spacing: Theme.space(10)

              TargetTile {
                visible: !!root.cfTarget
                width: (column.width - Theme.space(10) * (root.bottomRowCount - 1)) / Math.max(1, root.bottomRowCount)
                target: root.cfTarget
              }

              NetworkTile {
                visible: !!(root.data && root.data.network)
                width: (column.width - Theme.space(10) * (root.bottomRowCount - 1)) / Math.max(1, root.bottomRowCount)
                network: root.data ? root.data.network : null
              }

              AuditTile {
                visible: !!root.auditStat
                width: (column.width - Theme.space(10) * (root.bottomRowCount - 1)) / Math.max(1, root.bottomRowCount)
                audit: root.auditStat
              }
            }
          }

          Fieldset {
            visible: root.hasData
            width: parent.width
            legend: root.displayFindings.length ? "open" : ""
            contentHeight: findingsColumn.implicitHeight

            Column {
              id: findingsColumn
              width: parent.width
              spacing: Theme.space(8)

              Text {
                textFormat: Text.PlainText
                visible: root.displayFindings.length === 0
                width: parent.width
                text: Model.issueCount(root.data) > 0
                  ? "Nothing above low severity."
                  : "Nothing open. Checks run every 15 minutes on " + root.host + "."
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Theme.font.body
                wrapMode: Text.WordWrap
              }

              Repeater {
                model: root.displayFindings

                FindingRow {
                  required property var modelData
                  width: findingsColumn.width
                  finding: modelData
                }
              }

              Text {
                textFormat: Text.PlainText
                visible: text !== ""
                width: parent.width
                text: root.findingsFooter
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Theme.font.caption
                font.bold: true
              }
            }
          }
        }
      }
    }
  }

  component Fieldset: FieldsetBox {
    legendColor: root.dim
    fontFamily: root.fontFamily
  }

  component HeaderIconButton: MouseArea {
    property string icon: ""
    property string tooltip: ""
    property color iconColor: root.dim
    property color hoverColor: root.accent

    width: iconText.implicitWidth + Theme.space(10)
    height: iconText.implicitHeight + Theme.space(6)
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor

    Text {
      id: iconText
      textFormat: Text.PlainText
      anchors.centerIn: parent
      text: parent.icon
      color: parent.containsMouse ? parent.hoverColor : parent.iconColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
    }

    PanelToolTip {
      visible: parent.containsMouse
      text: parent.tooltip
      fontFamily: root.fontFamily
    }
  }

  component CountBadge: Rectangle {
    property int value: 0
    property color fillColor: root.accent

    implicitWidth: countText.implicitWidth + Theme.spacing.lg * 2
    implicitHeight: countText.implicitHeight + Theme.spacing.sm * 2
    radius: implicitHeight / 2
    color: Qt.rgba(fillColor.r, fillColor.g, fillColor.b, 0.14)

    Text {
      id: countText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: String(parent.value)
      color: parent.fillColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.displayLarge
      font.bold: true
    }
  }

  component FindingRow: Item {
    id: findingRow
    property var finding: null
    readonly property color sevColor: root.severityColor(finding ? finding.severity : "")

    implicitHeight: Math.max(findingDetails.implicitHeight, hideButton.height)

    Rectangle {
      id: sevBar
      width: Theme.space(3)
      height: parent.height
      radius: width / 2
      color: findingRow.sevColor
    }

    Column {
      id: findingDetails
      anchors.left: sevBar.right
      anchors.leftMargin: Theme.spacing.sm
      anchors.right: hideButton.left
      anchors.rightMargin: Theme.spacing.sm
      spacing: Theme.spacing.labelGap

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: Model.plain(findingRow.finding && findingRow.finding.title, 200)
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Theme.font.body
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: String(findingRow.finding ? findingRow.finding.severity : "").toUpperCase() + " · " + Model.findingMeta(findingRow.finding)
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        elide: Text.ElideRight
      }
    }

    HeaderIconButton {
      id: hideButton
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      icon: root.glyphHide
      tooltip: "Hide this occurrence. It shows again if it comes back."
      onClicked: root.hideFinding(findingRow.finding)
    }
  }

  component TargetTile: Item {
    id: tile
    property var target: null
    readonly property bool down: Model.targetUnhealthy(target)
    readonly property int openCount: Number(target && target.open) || 0
    readonly property color valueColor: down ? root.urgent : (openCount > 0 ? root.severityColor(target.worst) : root.accent)

    implicitHeight: Theme.font.heading + Theme.space(56)

    Rectangle {
      id: tileFrame
      anchors.fill: parent
      anchors.topMargin: tileLegend.height / 2
      color: tileMouse.containsMouse ? Theme.withOpacity(root.foreground, 0.06) : "transparent"
      radius: Theme.space(8)
      border.width: 1
      border.color: Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.9)
      antialiasing: true
    }

    Item {
      id: tileLegend
      x: Theme.space(10)
      width: tileLegendText.implicitWidth + Theme.space(8)
      height: Math.max(1, tileLegendText.implicitHeight)

      Rectangle {
        anchors.fill: parent
        color: Theme.popups.background
      }

      Text {
        id: tileLegendText
        x: Theme.space(4)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Model.targetLabel(tile.target && tile.target.name)
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        font.bold: true
      }
    }

    Text {
      anchors.fill: tileFrame
      anchors.leftMargin: Theme.space(6)
      anchors.rightMargin: Theme.space(6)
      textFormat: Text.PlainText
      text: tile.down ? "!" : String(tile.openCount)
      color: tile.valueColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.display
      font.bold: true
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      elide: Text.ElideRight
      fontSizeMode: Text.HorizontalFit
      minimumPixelSize: Theme.font.body
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.openReport(tile.target && tile.target.report ? tile.target.report : (tile.target ? tile.target.name : ""))
    }

    PanelToolTip {
      visible: tileMouse.containsMouse
      text: tile.target && tile.target.hint
        ? String(tile.target.hint)
        : (tile.down
          ? "Can't collect: " + Model.plain(tile.target && tile.target.error, 160)
          : (tile.target && tile.target.lastSuccess ? "Last collected " + Model.formatAgo(tile.target.lastSuccess) : "Never collected"))
      fontFamily: root.fontFamily
    }
  }

  component NetworkTile: Item {
    id: netTile
    property var network: null
    readonly property var summary: network && network.summary ? network.summary : null
    readonly property int unknownCount: summary ? Number(summary.unknown) || 0 : 0
    readonly property bool degraded: !!summary && (!summary.hubOnline || !summary.routerOnline || !summary.hueOnline)
    readonly property color valueColor: unknownCount > 0 ? root.urgent : (degraded ? Theme.mixColors(root.urgent, root.foreground, 0.45) : root.accent)

    implicitHeight: Theme.font.heading + Theme.space(56)

    Rectangle {
      id: netFrame
      anchors.fill: parent
      anchors.topMargin: netLegend.height / 2
      color: netMouse.containsMouse ? Theme.withOpacity(root.foreground, 0.06) : "transparent"
      radius: Theme.space(8)
      border.width: 1
      border.color: netTile.unknownCount > 0
        ? Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.9)
        : Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.9)
      antialiasing: true
    }

    Item {
      id: netLegend
      x: Theme.space(10)
      width: netLegendText.implicitWidth + Theme.space(8)
      height: Math.max(1, netLegendText.implicitHeight)

      Rectangle {
        anchors.fill: parent
        color: Theme.popups.background
      }

      Text {
        id: netLegendText
        x: Theme.space(4)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "network"
        color: netTile.unknownCount > 0 ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        font.bold: true
      }
    }

    Column {
      anchors.centerIn: netFrame
      width: netFrame.width - Theme.space(12)
      spacing: Theme.space(1)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: netTile.summary ? String(netTile.summary.online) + "/" + String(netTile.summary.total) : "—"
        color: netTile.valueColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.display
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Theme.font.body
      }

      Text {
        width: parent.width
        visible: text !== ""
        textFormat: Text.PlainText
        text: netTile.unknownCount > 0
          ? netTile.unknownCount + " unknown"
          : (netTile.summary && netTile.summary.radioCount > 0
            ? netTile.summary.radioCount + " radios"
            : "online")
        color: netTile.unknownCount > 0 ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        font.bold: netTile.unknownCount > 0
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
      }
    }

    MouseArea {
      id: netMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.openReport("network")
    }

    PanelToolTip {
      visible: netMouse.containsMouse
      text: Model.networkTooltip(netTile.network)
      fontFamily: root.fontFamily
    }
  }

  component AuditTile: Item {
    id: auditTile
    property var audit: null
    readonly property bool failed: !!audit && !audit.ok
    readonly property int openCount: audit ? (Number(audit.open) || 0) : 0
    readonly property color valueColor: failed
      ? root.urgent
      : (openCount > 0 ? root.severityColor(audit.worst) : root.accent)

    implicitHeight: Theme.font.heading + Theme.space(56)

    Rectangle {
      id: auditFrame
      anchors.fill: parent
      anchors.topMargin: auditLegend.height / 2
      color: auditMouse.containsMouse ? Theme.withOpacity(root.foreground, 0.06) : "transparent"
      radius: Theme.space(8)
      border.width: 1
      border.color: auditTile.failed
        ? Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.9)
        : Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.9)
      antialiasing: true
    }

    Item {
      id: auditLegend
      x: Theme.space(10)
      width: auditLegendText.implicitWidth + Theme.space(8)
      height: Math.max(1, auditLegendText.implicitHeight)

      Rectangle {
        anchors.fill: parent
        color: Theme.popups.background
      }

      Text {
        id: auditLegendText
        x: Theme.space(4)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "audit"
        color: auditTile.failed ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        font.bold: true
      }
    }

    Column {
      anchors.centerIn: auditFrame
      width: auditFrame.width - Theme.space(12)
      spacing: Theme.space(1)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: auditTile.failed ? "!" : String(auditTile.openCount)
        color: auditTile.valueColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.display
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Theme.font.body
      }

      Text {
        width: parent.width
        visible: text !== ""
        textFormat: Text.PlainText
        text: auditTile.failed
          ? "failed"
          : (auditTile.audit && auditTile.audit.auditedAt
            ? Model.formatAgo(auditTile.audit.auditedAt)
            : "grok")
        color: auditTile.failed ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
      }
    }

    MouseArea {
      id: auditMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.openReport("audit")
    }

    PanelToolTip {
      visible: auditMouse.containsMouse
      text: Model.auditTooltip(auditTile.audit)
      fontFamily: root.fontFamily
    }
  }
}
