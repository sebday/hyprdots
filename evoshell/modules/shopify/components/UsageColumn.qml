import QtQuick
import Quickshell
import qs.commons
import qs.ui
import "../../grok/Model.js" as Grok

// One AI row: Grok, Gemini, and Claude. The heading pill is the token total.
Column {
  id: root

  property string usageRaw: ""
  property bool loading: false
  property string fontFamily: Theme.font.family
  property color surfaceColor: Theme.mantle
  property color lineColor: Theme.foregroundDivider
  property color textColor: Theme.foreground
  // Outer height of the 30-day chart. 0 keeps the short fixed chart.
  property int chartBoxHeight: 0

  spacing: Theme.space(8)

  Timer {
    interval: 1000
    repeat: true
    running: root.ready && root.limitClock
    onTriggered: root.nowMs = Date.now()
  }

  readonly property var payload: Grok.parsePayload(usageRaw)
  readonly property var detail: payload.detail || Grok.emptyDetail()
  readonly property bool ready: payload.ok === true
  readonly property color foreground: Theme.foreground
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property color themeGreen: Theme.ansiFallback("green")
  readonly property color themeBlue: Theme.ansiFallback("blue")
  readonly property color themeOrange: Theme.ansiFallback("orange")
  readonly property color themeRed: Theme.ansiFallback("red")
  readonly property int daysLeft: Grok.grokDaysLeft(detail, payload)
  property double nowMs: Date.now()
  readonly property bool limitClock: {
    var rows = root.detail && root.detail.gemini ? root.detail.gemini : []
    var i
    for (i = 0; i < rows.length; i++) {
      var row = rows[i]
      if (!row || String(row.label || "") !== "5h") continue
      if (Number(row.remaining) > 0) continue
      if (String(row.resetAt || "") !== "") return true
    }
    return false
  }
  readonly property real includedLeft: Math.max(0, Math.min(100, 100 - (Number(payload.cursorPercent) || 0)))
  readonly property real tokensCombined: {
    var combined = Number(detail.tokensCombined)
    if (isFinite(combined) && combined > 0) return combined
    return Number(detail.tokensTotal) || 0
  }
  readonly property bool showTokens: tokensCombined > 0 || Grok.showTokens(detail)
  readonly property string tokensText: Grok.formatTokensStat(tokensCombined) + " tokens"
  readonly property var usageBars: Grok.dailyBars(
    { daily: detail.combinedDaily || detail.daily || [] },
    themeOrange,
    themeBlue
  )

  function capLabel(text) {
    var s = String(text || "")
    if (!s.length) return s
    return s.charAt(0).toUpperCase() + s.slice(1)
  }

  function daysLeftText(n) {
    if (!(n >= 0)) return ""
    return n === 1 ? "1 day" : n + " days"
  }

  function quotaRow(name, label) {
    var rows = root.detail && root.detail.gemini
    if (!rows || !rows.length) return null
    var i
    for (i = 0; i < rows.length; i++) {
      var row = rows[i]
      if (!row || String(row.label || "") !== label) continue
      if (String(row.group || "") !== name) continue
      return row
    }
    return null
  }

  function weekDaysLeft(name) {
    var row = root.quotaRow(name, "week")
    return row ? Grok.daysUntil(row.resetAt) : -1
  }

  // Spent 5-hour window. The weekly pill is replaced by this countdown.
  function limitPill(name) {
    var row = root.quotaRow(name, "5h")
    if (!row || Number(row.remaining) > 0) return ""
    return Grok.resetRemainLabel(row.resetAt, root.nowMs)
  }

  function inkOn(color) {
    var y = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b
    return y > 0.55 ? Theme.background : Theme.foreground
  }

  readonly property var aiTiles: {
    var tiles = []
    var grokTone = Grok.remainingStageColor(root.includedLeft, root.themeGreen, root.themeBlue, root.themeOrange, root.themeRed)
    tiles.push({
      label: "Grok",
      value: Math.round(root.includedLeft) + "%",
      pill: root.daysLeftText(root.daysLeft),
      pillUrgent: false,
      border: grokTone,
      valueColor: root.foreground
    })
    var weeks = Grok.geminiWeeks(root.detail)
    var i
    for (i = 0; i < weeks.length; i++) {
      var tone = Grok.remainingStageColor(weeks[i].remaining, root.themeGreen, root.themeBlue, root.themeOrange, root.themeRed)
      var limit = root.limitPill(weeks[i].label)
      tiles.push({
        label: root.capLabel(weeks[i].label),
        value: Math.round(weeks[i].remaining) + "%",
        pill: limit !== "" ? limit : root.daysLeftText(root.weekDaysLeft(weeks[i].label)),
        pillUrgent: limit !== "",
        border: tone,
        valueColor: root.foreground
      })
    }
    return tiles
  }

  function openBilling() {
    Quickshell.execDetached(["brave", "--new-window", "https://grok.com/dashboard/billing"])
  }

  readonly property bool chartVisible: ready && usageBars.length > 1
  // Header, tiles, and the gaps above the chart. The chart box sits under this.
  readonly property int blockAboveChart: {
    if (!chartVisible)
      return 0
    var h = aiHeader.height
    if (aiTiles.length > 0)
      h += spacing + Theme.space(78)
    return h + spacing
  }

  function tileWidth(count) {
    var n = Math.max(1, count)
    return Math.max(1, Math.floor((width - Theme.space(8) * (n - 1)) / n))
  }

  Text {
    visible: !root.ready
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: root.loading || root.usageRaw === "" ? "Loading usage…" : (root.payload.error || "Usage unavailable")
    color: root.loading || root.usageRaw === "" ? root.dim : root.themeRed
    font.family: root.fontFamily
    font.pixelSize: Theme.font.body
  }

  MouseArea {
    width: parent.width
    height: aiHeader.height
    visible: root.ready
    cursorShape: Qt.PointingHandCursor
    onClicked: root.openBilling()

    Row {
      id: aiHeader
      width: parent.width
      height: Math.max(aiIcon.implicitHeight, aiTitle.implicitHeight)
      spacing: Theme.space(8)

      Text {
        id: aiIcon
        textFormat: Text.PlainText
        text: "󰧑"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Theme.font.display
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: aiTitle
        textFormat: Text.PlainText
        text: "AI"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Theme.font.heading
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }

      Rectangle {
        visible: root.showTokens
        radius: height / 2
        color: Theme.mixColors(Theme.background, root.foreground, 0.08)
        width: tokensPillText.implicitWidth + Theme.space(16)
        height: tokensPillText.implicitHeight + Theme.space(4)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          id: tokensPillText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.tokensText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
          font.bold: true
        }
      }
    }
  }

  Row {
    width: parent.width
    visible: root.ready && root.aiTiles.length > 0
    spacing: Theme.space(8)

    Repeater {
      model: root.aiTiles

      FieldsetBox {
        required property var modelData
        width: root.tileWidth(root.aiTiles.length)
        height: Theme.space(78)
        legend: modelData.label
        legendColor: root.dim
        borderColor: modelData.border
        borderWidth: 2
        chipBackground: Theme.background
        fontFamily: root.fontFamily
        paddingTop: Theme.space(8)
        paddingBottom: Theme.space(10)
        contentHeight: Math.max(0, height - legendOffset - paddingTop - paddingBottom)

        Column {
          width: parent.width
          anchors.verticalCenter: parent.verticalCenter
          spacing: Theme.space(4)

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: modelData.value
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Theme.font.caption
            color: modelData.valueColor
            font.family: root.fontFamily
            font.pixelSize: Math.round(Theme.font.heading * 1.6)
            font.bold: true
          }

          Item {
            visible: modelData.pill !== ""
            width: parent.width
            height: resetRow.implicitHeight

            Row {
              id: resetRow
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Theme.space(4)

              Rectangle {
                radius: height / 2
                color: modelData.pillUrgent
                  ? root.themeRed
                  : Theme.mixColors(Theme.background, root.foreground, 0.08)
                width: daysPillText.implicitWidth + Theme.space(12)
                height: daysPillText.implicitHeight + Theme.space(4)
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  id: daysPillText
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.pill || ""
                  color: modelData.pillUrgent ? root.inkOn(root.themeRed) : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Theme.font.caption
                  font.bold: true
                }
              }

              Text {
                textFormat: Text.PlainText
                text: "left"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Theme.font.caption
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }
        }
      }
    }
  }

  Rectangle {
    id: usageChart
    width: parent.width
    visible: root.ready && root.usageBars.length > 1
    radius: Theme.space(8)
    color: root.surfaceColor
    border.width: 1
    border.color: root.lineColor
    readonly property int pad: Theme.space(16)
    height: root.chartBoxHeight > 0
      ? root.chartBoxHeight
      : Theme.space(8) + chartTitle.implicitHeight + Theme.space(6) + Theme.space(48) + Theme.space(8)

    property int hoveredIndex: -1

    Text {
      id: chartTitle
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.leftMargin: usageChart.pad
      anchors.topMargin: Theme.space(8)
      textFormat: Text.PlainText
      text: "30 days"
      color: root.textColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
      font.bold: true
    }

    Item {
      id: plot
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: chartTitle.bottom
      anchors.bottom: parent.bottom
      anchors.leftMargin: usageChart.pad
      anchors.rightMargin: usageChart.pad
      anchors.topMargin: Theme.space(6)
      anchors.bottomMargin: Theme.space(8)

      SparklineChart {
        id: spark
        anchors.fill: parent
        chartHeight: Math.max(1, Math.round(plot.height))
        barSpacing: Math.max(1, Theme.space(2))
        fillWidth: true
        showEmptyLabel: false
        bars: root.usageBars
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        z: 2
        onContainsMouseChanged: syncHover()
        onPositionChanged: syncHover()

        function syncHover() {
          var n = root.usageBars.length
          var stride = spark.effectiveBarWidth + spark.scaledBarSpacing
          if (!containsMouse || n <= 0 || stride <= 0) {
            usageChart.hoveredIndex = -1
            return
          }
          var index = Math.floor(mouseX / stride)
          if (index < 0)
            index = 0
          if (index >= n)
            index = n - 1
          usageChart.hoveredIndex = index
        }
      }

      PanelToolTip {
        readonly property var bar: usageChart.hoveredIndex >= 0
          ? (root.usageBars[usageChart.hoveredIndex] || null)
          : null
        visible: bar !== null
        delay: 0
        margins: 0
        text: Grok.chartDayTip(bar)
        fontFamily: root.fontFamily

        x: {
          if (!bar)
            return 0
          var slot = spark.effectiveBarWidth
          var cellX = usageChart.hoveredIndex * (slot + spark.scaledBarSpacing)
          var raw = cellX + (slot - implicitWidth) / 2
          var limit = Math.max(0, spark.width - implicitWidth)
          return Math.round(Math.max(0, Math.min(raw, limit)))
        }
        y: Math.round(-implicitHeight - Theme.space(4))
      }
    }
  }
}
