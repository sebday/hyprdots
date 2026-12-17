import QtQuick
import QtQuick.Controls
import Quickshell
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.grok"
  ipcTarget: "evo.grok"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property bool openedFromHotkey: false
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: Theme.foreground
  readonly property color urgent: bar ? bar.urgent : Theme.urgent
  readonly property color accent: Theme.accent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property color surface: Theme.popups.background
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family
  readonly property var palette: Model.heatmapColors(accent)

  readonly property string statusScript: Util.localPath(Qt.resolvedUrl("bin/cursor-usage"))
  readonly property int refreshIntervalSec: Math.max(30, parseInt(setting("refreshIntervalSec", 300), 10) || 300)
  readonly property int statTileHeight: Theme.font.heading + Theme.space(56)
  readonly property int grokDaysLeft: Model.grokDaysLeft(detail, data)
  readonly property int grokPeriodDays: Model.grokPeriodDays(detail, data)
  readonly property int usageStatTileCount: (showTokens ? 1 : 0) + (grokDaysLeft >= 0 ? 1 : 0) + 1

  property bool loading: true
  property var data: Model.parsePayload("")

  property real shownCursorPercent: 0

  NumberAnimation {
    id: cursorPercentAnim
    target: root
    property: "shownCursorPercent"
    easing.type: Easing.OutCubic
  }

  readonly property var detail: data.detail || Model.emptyDetail()
  readonly property bool hasData: data.ok === true
  readonly property bool isError: !loading && !hasData && data.error !== ""
  readonly property bool showTokens: hasData && Model.showTokens(detail)
  readonly property var geminiWeeks: Model.geminiWeeks(detail)
  readonly property int geminiDaysLeft: Model.geminiDaysLeft(detail)
  readonly property var geminiDailyBars: Model.geminiDailyBars(detail, themeOrange, cursorColor)
  readonly property var dailyBars: Model.dailyBars(detail, themeOrange, cursorColor)
  readonly property color cycleColor: Model.cycleColor(detail, palette)
  readonly property color cursorColor: detail.cursorColor || palette[2]
  readonly property color themeGreen: hostWidget ? hostWidget.themeGreen : Theme.ansiFallback("green")
  readonly property color themeBlue: hostWidget ? hostWidget.themeBlue : Theme.ansiFallback("blue")
  readonly property color themeOrange: hostWidget ? hostWidget.themeOrange : Theme.ansiFallback("orange")
  readonly property color themeRed: hostWidget ? hostWidget.themeRed : Theme.ansiFallback("red")
  readonly property real includedLeft: Math.max(0, Math.min(100, 100 - (Number(shownCursorPercent) || 0)))
  readonly property int cycleDaysUsed: parseInt(data.cycleDaysUsed, 10) || 0
  readonly property int cycleDaysTotal: parseInt(data.cycleDaysTotal, 10) || 0
  readonly property bool iconActive: Model.iconActive(data)
  readonly property bool iconError: isError
  readonly property bool iconBusy: loading
  readonly property bool iconMuted: false
  readonly property string barTooltip: Model.barTooltip(data, loading)
  readonly property string barValue: Model.barValue(data)
  readonly property string heroMeta: {
    if (loading) return "Refreshing…"
    if (isError) return data.error || "Unavailable"
    if (detail.stale) {
      var plan = Model.planLabel(detail.membership)
      return plan ? plan + " · last saved" : "last saved"
    }
    if (detail.membership) return Model.planLabel(detail.membership)
    if (hasData) return (data.cursorPercent || 0) + "% included"
    return ""
  }

  function applyPayload(raw) {
    loading = false
    data = Model.parsePayload(raw)
    syncAnimatedStats(false)
  }

  function syncAnimatedStats(fromZero) {
    if (!hasData) {
      cursorPercentAnim.stop()
      shownCursorPercent = 0
      return
    }

    animateStat(cursorPercentAnim, "shownCursorPercent", data.cursorPercent || 0, fromZero)
  }

  function animateStat(anim, propertyName, target, fromZero) {
    var next = Number(target) || 0
    var current = root[propertyName] || 0
    if (!fromZero && Math.round(current) === Math.round(next)) {
      root[propertyName] = next
      return
    }

    anim.stop()
    anim.from = fromZero ? 0 : current
    anim.to = next
    anim.duration = Math.min(900, Math.max(420, next * 10))
    anim.start()
  }

  function refresh(force) {
    if (!statusScript || statusProc.running) return
    if (!hasData) loading = true
    statusProc.run(force === true ? ["bash", statusScript, "--force"] : ["bash", statusScript])
  }

  function openDashboard() {
    Quickshell.execDetached(["brave", "--new-window", "https://grok.com/dashboard/billing"])
    root.close()
  }

  function openBilling() {
    Quickshell.execDetached(["brave", "--new-window", "https://grok.com/dashboard/billing"])
    root.close()
  }

  function open() {
    openedFromHotkey = false
    setCenterHoverRevealSuppressed(false)
    root.controller.show()
    root.refresh()
  }

  function openFromHotkey() {
    openedFromHotkey = true
    root.controller.show()
    root.refresh()
    Qt.callLater(function() {
      if (root.opened) setCenterHoverRevealSuppressed(true)
    })
  }

  function close() {
    setCenterHoverRevealSuppressed(false)
    root.controller.hide()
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

  function setCenterHoverRevealSuppressed(value) {
    if (root.bar && "centerHoverRevealSuppressed" in root.bar)
      root.bar.centerHoverRevealSuppressed = value
  }

  Component.onCompleted: refresh()

  onOpenedChanged: if (opened) {
    shownCursorPercent = 0
    if (hasData) syncAnimatedStats(true)
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  JsonPollRunner {
    id: statusProc
    active: false
    autoStart: false
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        root.loading = false
        if (!root.hasData) root.applyPayload('{"class":"error","message":"No data"}')
        return
      }
      root.applyPayload(raw)
      root.loading = false
    }
  }

  PollTimer {
    open: root.opened
    closedMs: root.refreshIntervalSec * 1000
    onPoll: root.refresh()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Theme.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Theme.space(640))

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
        // AsNeeded stays hit-testable on the right edge even when the groove
        // is hidden.
        ScrollBar.vertical: ScrollBar {
          id: panelScroll
          policy: panelFlick.contentHeight > panelFlick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        }

        Column {
          id: column
          width: panelFlick.width
          spacing: Theme.space(12)

          MouseArea {
            width: parent.width
            implicitHeight: hero.implicitHeight
            height: hero.implicitHeight
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openBilling()

            PanelHero {
              id: hero
              width: parent.width
              title: "Grok"
              meta: root.heroMeta
              foreground: root.foreground
              fontFamily: root.fontFamily
              iconOpacity: root.loading ? 0.7 : (root.iconError ? 1 : (root.iconActive ? 1 : 0.7))

              iconComponent: Component {
                Text {
                  textFormat: Text.PlainText
                  text: "󱚣"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Theme.font.display
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            visible: root.isError
            text: root.data.error || ""
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            wrapMode: Text.WordWrap
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            visible: root.isError
            text: "Open Grok billing →"
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Theme.font.bodySmall
            font.bold: true

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.openDashboard()
            }
          }

          Row {
            visible: !root.isError
            width: parent.width
            spacing: Theme.space(16)

            PanelStatTile {
              visible: root.grokDaysLeft >= 0
              width: root.usageStatTileCount > 0
                ? (parent.width - parent.spacing * (root.usageStatTileCount - 1)) / root.usageStatTileCount
                : parent.width
              loading: root.loading
              value: root.loading ? "…" : String(root.grokDaysLeft)
              cycleSuffix: ""
              label: "days left"
              valueColor: root.cycleColor
              foreground: root.foreground
              dim: root.dim
              fontFamily: root.fontFamily
              showCycleChart: true
              cycleDaysTotal: root.grokPeriodDays
              cycleDaysUsed: root.grokDaysLeft
            }

            PanelStatTile {
              visible: root.showTokens
              width: root.usageStatTileCount > 0
                ? (parent.width - parent.spacing * (root.usageStatTileCount - 1)) / root.usageStatTileCount
                : parent.width
              loading: root.loading
              value: Model.formatTokensStat(root.detail.tokensTotal || 0)
              label: "tokens"
              foreground: root.foreground
              dim: root.dim
              fontFamily: root.fontFamily
            }

            PanelStatTile {
              width: root.usageStatTileCount > 0
                ? (parent.width - parent.spacing * (root.usageStatTileCount - 1)) / root.usageStatTileCount
                : parent.width
              loading: root.loading
              value: Math.round(root.includedLeft) + "%"
              label: "grok"
              valueColor: root.foreground
              progressColor: Model.remainingStageColor(root.includedLeft, root.themeGreen, root.themeBlue, root.themeOrange, root.themeRed)
              foreground: root.foreground
              dim: root.dim
              fontFamily: root.fontFamily
              showCycleChart: true
              cycleDaysTotal: 100
              cycleDaysUsed: root.includedLeft
            }

          }

          DayUsageChart {
            bars: root.dailyBars
          }

          PanelHero {
            width: parent.width
            visible: !root.isError && ((root.geminiDaysLeft >= 0) || root.geminiWeeks.length > 0)
            title: "Gemini"
            meta: "Pro"
            foreground: root.foreground
            fontFamily: root.fontFamily

            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: "󰪁"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Theme.font.display
              }
            }
          }

          Item {
            id: weekHost
            width: parent.width
            implicitHeight: weekRow.implicitHeight
            height: weekRow.implicitHeight
            visible: !root.isError && weekHost.tileCount > 0
            readonly property int tileCount: (root.geminiDaysLeft >= 0 ? 1 : 0) + root.geminiWeeks.length
            readonly property real tileWidth: tileCount > 0
              ? (width - weekRow.spacing * Math.max(0, tileCount - 1)) / tileCount
              : width

            Row {
              id: weekRow
              width: parent.width
              spacing: Theme.space(16)

              PanelStatTile {
                visible: root.geminiDaysLeft >= 0
                width: weekHost.tileWidth
                loading: root.loading
                value: String(root.geminiDaysLeft)
                label: "days left"
                valueColor: root.cycleColor
                progressColor: Model.remainingStageColor(
                  root.geminiDaysLeft / 7 * 100,
                  root.themeGreen, root.themeBlue, root.themeOrange, root.themeRed)
                foreground: root.foreground
                dim: root.dim
                fontFamily: root.fontFamily
                showCycleChart: true
                cycleDaysTotal: 7
                cycleDaysUsed: root.geminiDaysLeft
              }
            }

            Repeater {
              model: root.geminiWeeks

              QuotaTile {
                required property var modelData
                parent: weekRow
                quota: modelData
                width: weekHost.tileWidth
              }
            }
          }

          DayUsageChart {
            bars: root.geminiDailyBars
          }
        }
      }
    }
  }

  component DayUsageChart: FieldsetBox {
    id: dayChart

    property var bars: []
    property int hoveredIndex: -1

    width: parent ? parent.width : implicitWidth
    visible: !root.isError && dayChart.bars.length > 1
    legend: "30 days"
    legendColor: root.dim
    borderColor: Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.9)
    fontFamily: root.fontFamily
    paddingX: Theme.space(14)
    paddingTop: Theme.space(10)
    paddingBottom: Theme.space(12)
    contentHeight: Theme.space(48)

    SparklineChart {
      id: spark
      anchors.fill: parent
      chartHeight: Theme.space(48)
      barSpacing: Math.max(1, Theme.space(2))
      fillWidth: true
      showEmptyLabel: false
      bars: dayChart.bars
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
      z: 2
      onContainsMouseChanged: syncHover()
      onPositionChanged: syncHover()

      function syncHover() {
        var n = dayChart.bars.length
        var stride = spark.effectiveBarWidth + spark.scaledBarSpacing
        if (!containsMouse || n <= 0 || stride <= 0) {
          dayChart.hoveredIndex = -1
          return
        }
        var index = Math.floor(mouseX / stride)
        if (index < 0)
          index = 0
        if (index >= n)
          index = n - 1
        dayChart.hoveredIndex = index
      }
    }

    PanelToolTip {
      readonly property var bar: dayChart.hoveredIndex >= 0
        ? (dayChart.bars[dayChart.hoveredIndex] || null)
        : null
      visible: bar !== null
      delay: 0
      margins: 0
      text: Model.chartDayTip(bar)
      fontFamily: root.fontFamily

      x: {
        if (!bar)
          return 0
        var slot = spark.effectiveBarWidth
        var cellX = dayChart.hoveredIndex * (slot + spark.scaledBarSpacing)
        var raw = cellX + (slot - implicitWidth) / 2
        var limit = Math.max(0, spark.width - implicitWidth)
        return Math.round(Math.max(0, Math.min(raw, limit)))
      }
      y: Math.round(-implicitHeight - Theme.space(4))
    }
  }

  component QuotaTile: Item {
    id: quotaTile

    property var quota: null

    implicitHeight: root.statTileHeight

    PanelStatTile {
      anchors.fill: parent
      loading: root.loading
      value: quotaTile.quota ? Math.round(quotaTile.quota.remaining) + "%" : ""
      label: quotaTile.quota ? quotaTile.quota.label : ""
      valueColor: root.foreground
      progressColor: Model.remainingStageColor(
        quotaTile.quota ? quotaTile.quota.remaining : 0,
        root.themeGreen, root.themeBlue, root.themeOrange, root.themeRed)
      foreground: root.foreground
      dim: root.dim
      fontFamily: root.fontFamily
      showCycleChart: true
      cycleDaysTotal: 100
      cycleDaysUsed: quotaTile.quota ? quotaTile.quota.remaining : 0
    }

    HoverHandler { id: quotaHover }

    PanelToolTip {
      visible: quotaHover.hovered && quotaTile.quota && quotaTile.quota.resetLabel !== ""
      text: quotaTile.quota ? quotaTile.quota.resetLabel : ""
      fontFamily: root.fontFamily
    }
  }

  component PanelStatTile: Item {
    id: tileRoot

    property string value: ""
    property string label: ""
    property color valueColor: foreground
    property color foreground: Theme.foreground
    property color dim: Qt.darker(foreground, 1.4)
    property string fontFamily: Theme.font.family
    property bool loading: false
    property bool showCycleChart: false
    property string cycleSuffix: ""
    property int cycleDaysTotal: 0
    property real cycleDaysUsed: 0
    property color progressColor: valueColor

    readonly property string displayValue: loading ? "…" : value
    readonly property string legendText: label !== "" ? label : cycleSuffix
    readonly property color frameColor: Qt.rgba(dim.r, dim.g, dim.b, 0.9)
    readonly property real cycleFill: cycleDaysTotal > 0
      ? Math.max(0, Math.min(1, cycleDaysUsed / cycleDaysTotal))
      : 0

    implicitWidth: Theme.space(108)
    implicitHeight: root.statTileHeight

    Rectangle {
      id: frame
      anchors.fill: parent
      anchors.topMargin: legendChip.visible ? legendChip.height / 2 : 0
      color: "transparent"
      radius: Theme.space(8)
      border.width: tileRoot.showCycleChart ? 0 : 1
      border.color: tileRoot.frameColor
      antialiasing: true
    }

    Canvas {
      id: progressBorder
      anchors.fill: frame
      visible: tileRoot.showCycleChart
      antialiasing: true

      onPaint: {
        var ctx = getContext("2d")
        if (ctx.reset) ctx.reset()
        ctx.clearRect(0, 0, width, height)
        var lw = 2
        var radius = Math.min(Theme.space(8), Math.max(0, (Math.min(width, height) - lw) / 2))
        var left = lw / 2
        var top = lw / 2
        var w = Math.max(0, width - lw)
        var h = Math.max(0, height - lw)
        if (w < 4 || h < 4) return

        var right = left + w
        var bottom = top + h
        var topHalf = Math.max(0, w / 2 - radius)
        var side = Math.max(0, h - 2 * radius)
        var across = Math.max(0, w - 2 * radius)
        var sweep = Math.PI / 2

        ctx.lineWidth = lw
        ctx.lineJoin = "round"
        ctx.lineCap = "butt"

        ctx.beginPath()
        ctx.moveTo(left + w / 2, top)
        ctx.lineTo(right - radius, top)
        ctx.arc(right - radius, top + radius, radius, -sweep, 0)
        ctx.lineTo(right, bottom - radius)
        ctx.arc(right - radius, bottom - radius, radius, 0, sweep)
        ctx.lineTo(left + radius, bottom)
        ctx.arc(left + radius, bottom - radius, radius, sweep, Math.PI)
        ctx.lineTo(left, top + radius)
        ctx.arc(left + radius, top + radius, radius, Math.PI, Math.PI + sweep)
        ctx.lineTo(left + w / 2, top)
        ctx.strokeStyle = tileRoot.frameColor
        ctx.stroke()

        var fill = Math.max(0, Math.min(1, tileRoot.cycleFill))
        if (fill <= 0) return

        var remain = (topHalf * 2 + side * 2 + across + sweep * radius * 4) * fill
        ctx.strokeStyle = tileRoot.progressColor
        ctx.lineCap = "round"

        function paintLine(x1, y1, x2, y2, len) {
          if (remain <= 0 || len <= 0) return
          var portion = Math.min(1, remain / len)
          remain -= len * portion
          ctx.beginPath()
          ctx.moveTo(x1, y1)
          ctx.lineTo(x1 + (x2 - x1) * portion, y1 + (y2 - y1) * portion)
          ctx.stroke()
        }

        function paintArc(cx, cy, a0, delta) {
          var len = Math.abs(delta) * radius
          if (remain <= 0 || len <= 0) return
          var portion = Math.min(1, remain / len)
          remain -= len * portion
          ctx.beginPath()
          ctx.arc(cx, cy, radius, a0, a0 + delta * portion, delta < 0)
          ctx.stroke()
        }

        paintLine(left + w / 2, top, left + radius, top, topHalf)
        paintArc(left + radius, top + radius, -sweep, -sweep)
        paintLine(left, top + radius, left, bottom - radius, side)
        paintArc(left + radius, bottom - radius, Math.PI, -sweep)
        paintLine(left + radius, bottom, right - radius, bottom, across)
        paintArc(right - radius, bottom - radius, sweep, -sweep)
        paintLine(right, bottom - radius, right, top + radius, side)
        paintArc(right - radius, top + radius, 0, -sweep)
        paintLine(right - radius, top, left + w / 2, top, topHalf)
      }

      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onVisibleChanged: if (visible) requestPaint()
      Connections {
        target: tileRoot
        function onCycleFillChanged() { progressBorder.requestPaint() }
        function onValueColorChanged() { progressBorder.requestPaint() }
        function onProgressColorChanged() { progressBorder.requestPaint() }
        function onFrameColorChanged() { progressBorder.requestPaint() }
      }
      Component.onCompleted: requestPaint()
    }

    Item {
      id: legendChip
      x: Theme.space(14)
      y: 0
      width: legendTextItem.implicitWidth + Theme.space(8)
      height: Math.max(1, legendTextItem.implicitHeight)
      visible: tileRoot.legendText !== ""

      Rectangle {
        anchors.fill: parent
        color: Theme.popups.background
      }

      Text {
        id: legendTextItem
        x: Theme.space(4)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: tileRoot.legendText
        color: tileRoot.dim
        font.family: tileRoot.fontFamily
        font.pixelSize: Theme.font.caption
        font.bold: true
      }
    }

    Item {
      anchors.fill: frame
      anchors.leftMargin: Theme.space(14)
      anchors.rightMargin: Theme.space(14)
      anchors.topMargin: Theme.space(8)
      anchors.bottomMargin: Theme.space(8)

      Text {
        anchors.centerIn: parent
        width: parent.width
        textFormat: Text.PlainText
        text: tileRoot.displayValue
        color: tileRoot.valueColor
        font.family: tileRoot.fontFamily
        font.pixelSize: Theme.font.display
        font.bold: true
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Theme.font.title
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideNone
      }
    }
  }
}
