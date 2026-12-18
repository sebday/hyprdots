import QtQuick
import Quickshell
import qs.commons
import "../Model.js" as Model

Item {
  id: root

  property string title: ""
  property string storeKey: ""
  property int headerRight: 0
  property var payload: null
  property string metric: "revenue"
  property color storeColor: Theme.accent
  property color surfaceColor: Theme.mantle
  property color lineColor: Theme.foregroundDivider
  property color mutedColor: Theme.muted
  property color textColor: Theme.foreground
  property color upColor: Theme.ansiFallback("green")
  property color downColor: Theme.urgent
  property color infoColor: Theme.accent
  property color currentColor: Theme.accent
  property string fontFamily: "monospace"

  signal metricChosen(string id)
  signal storeChosen()

  readonly property var safePayload: Model.asPayload(payload)
  readonly property bool payloadOk: safePayload.ok === true
  // The chart stays on revenue. The other boxes are figures only.
  readonly property string chartMetric: "revenue"
  // TGS figures and the revenue chart open the monitor dashboard.
  readonly property string monitorUrl: storeKey === "TGS"
    ? "https://monitor.day.technology/tgs/dashboard/"
    : ""
  readonly property var cells: {
    var rows = Model.kpiCells(safePayload, chartMetric)
    if (!root.monitorUrl) return rows
    var out = []
    for (var i = 0; i < rows.length; i++) {
      var cell = rows[i] || {}
      var copy = {}
      for (var k in cell) copy[k] = cell[k]
      copy.clickable = true
      out.push(copy)
    }
    return out
  }
  readonly property var rows: cells.length ? [cells] : []
  readonly property var chartBars: Model.barsFor(safePayload, chartMetric)
  readonly property var compareBars: Model.compareBarsFor(safePayload, chartMetric)
  readonly property var chartChange: Model.chartChange(safePayload, chartMetric)
  readonly property var ranges: Model.chartRanges(safePayload, chartMetric)

  readonly property int gap: Theme.space(8)
  readonly property string ordersPill: {
    var p = root.safePayload
    if (!p || p.ok !== true || !p.today) return ""
    return Model.countLabel(p.today.orders, "order", "orders")
  }
  readonly property int headerHeight: header.height
  readonly property int chartHeight: chartPanel.height
  readonly property int cardColumns: Math.max(1, cells.length)
  readonly property int cardWidth: Math.max(1, Math.floor((width - gap * (cardColumns - 1)) / cardColumns))
  // One width for every spark, so the columns line up across both rows.
  readonly property int sparkTrack: {
    var track = Math.round(cardWidth * 0.38)
    return Math.max(Theme.space(72), Math.min(Theme.space(160), track))
  }
  readonly property bool sparksBeside: cardWidth >= Theme.space(14) * 2 + Theme.space(16) + Theme.space(108) + sparkTrack
  // One short row. The chart underneath carries the series, so the line stays off these cards.
  readonly property int cardHeight: Theme.space(78)

  function openMonitor() {
    if (!root.monitorUrl) return
    Quickshell.execDetached(["/usr/bin/brave", "--app=" + root.monitorUrl])
  }

  function toneColor(tone) {
    if (tone === "up") return root.upColor
    if (tone === "down") return root.downColor
    return root.mutedColor
  }

  Item {
    id: header
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    // Same measured height as the Apps header: the heading, not a fixed row.
    height: storeTitle.implicitHeight

    Row {
      id: headerRow
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.rightMargin: root.headerRight
      anchors.verticalCenter: parent.verticalCenter
      spacing: Theme.space(8)

      Text {
        id: storeTitle
        anchors.verticalCenter: parent.verticalCenter
        width: {
          var trailing = 0
          if (ordersPill.visible) trailing += ordersPill.width + headerRow.spacing
          if (ordersRange.visible) trailing += ordersRange.implicitWidth + headerRow.spacing
          var room = headerRow.width - trailing
          return Math.min(implicitWidth, Math.max(0, room))
        }
        textFormat: Text.PlainText
        text: root.title
        elide: Text.ElideRight
        color: root.textColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.heading
        font.bold: true
      }

      Rectangle {
        id: ordersPill
        visible: root.ordersPill !== ""
        radius: height / 2
        color: Theme.mixColors(root.surfaceColor, root.textColor, 0.08)
        width: ordersPillText.implicitWidth + Theme.space(16)
        height: ordersPillText.implicitHeight + Theme.space(4)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          id: ordersPillText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.ordersPill
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
          font.bold: true
        }
      }

      Text {
        id: ordersRange
        visible: root.ordersPill !== ""
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "today"
        color: root.mutedColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
      }
    }

    Rectangle {
      z: -1
      anchors.fill: titleHit
      radius: Theme.space(6)
      color: titleHover.hovered ? Theme.mixColors(root.surfaceColor, root.textColor, 0.08) : "transparent"
    }

    // Only the name focuses the store. The parked store sits in the same row.
    Item {
      id: titleHit
      x: headerRow.x + storeTitle.x - Theme.space(6)
      y: headerRow.y + storeTitle.y - Theme.space(4)
      width: storeTitle.width + Theme.space(12)
      height: storeTitle.height + Theme.space(8)

      HoverHandler {
        id: titleHover
        cursorShape: Qt.PointingHandCursor
      }

      TapHandler { onTapped: root.storeChosen() }
    }
  }

  Text {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: header.bottom
    anchors.topMargin: root.gap
    visible: !root.payloadOk
    textFormat: Text.PlainText
    text: root.safePayload.error || "No data"
    wrapMode: Text.WordWrap
    color: root.downColor
    font.family: root.fontFamily
    font.pixelSize: Theme.font.body
  }

  Column {
    id: cardRows
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: header.bottom
    anchors.topMargin: root.gap
    spacing: root.gap
    visible: root.payloadOk

    Repeater {
      model: root.rows

      Row {
        id: cardRow
        required property var modelData

        width: cardRows.width
        height: root.cardHeight
        spacing: root.gap

        Repeater {
          model: cardRow.modelData

          StatCard {
            required property var modelData

            width: root.cardWidth
            height: cardRow.height
            card: modelData
            alignSpark: root.sparksBeside
            sparkTrack: root.sparkTrack
            surfaceColor: root.surfaceColor
            textColor: root.textColor
            mutedColor: root.mutedColor
            upColor: root.upColor
            downColor: root.downColor
            flatColor: root.infoColor
            priorColor: root.infoColor
            fontFamily: root.fontFamily
            onChosen: function(id) {
              if (root.monitorUrl) {
                root.openMonitor()
                return
              }
              if (id === root.chartMetric) root.metricChosen(id)
            }
          }
        }
      }
    }
  }

  Rectangle {
    id: chartPanel
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: cardRows.bottom
    anchors.topMargin: root.gap
    anchors.bottom: parent.bottom
    visible: root.payloadOk
    radius: Theme.fieldsetCornerRadius
    color: root.surfaceColor
    border.width: 1
    border.color: root.lineColor

    HoverHandler {
      enabled: root.monitorUrl !== ""
      cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
      enabled: root.monitorUrl !== ""
      onTapped: root.openMonitor()
    }

    readonly property int pad: Theme.space(16)

    Text {
      id: chartTitle
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.margins: chartPanel.pad
      textFormat: Text.PlainText
      text: Model.chartTitle(root.safePayload, root.chartMetric)
      color: root.textColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
      font.bold: true
    }

    Row {
      id: legend
      anchors.right: parent.right
      anchors.rightMargin: chartPanel.pad
      anchors.verticalCenter: chartTitle.verticalCenter
      spacing: Theme.space(14)

      Repeater {
        model: [
          { color: root.currentColor, text: root.ranges.current },
          { color: root.infoColor, text: root.ranges.previous }
        ]

        Row {
          required property var modelData
          visible: modelData.text !== ""
          spacing: Theme.space(6)

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.space(8)
            height: width
            radius: Theme.space(2)
            color: modelData.color
          }

          Text {
            textFormat: Text.PlainText
            text: modelData.text
            color: root.mutedColor
            font.family: root.fontFamily
            font.pixelSize: Theme.font.caption
          }
        }
      }
    }

    Row {
      id: chartKpi
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: chartTitle.bottom
      anchors.leftMargin: chartPanel.pad
      anchors.rightMargin: chartPanel.pad
      anchors.topMargin: Theme.space(6)
      spacing: Theme.space(8)

      Text {
        id: chartValue
        textFormat: Text.PlainText
        text: Model.chartFigure(root.safePayload, root.chartMetric)
        color: root.textColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.display
        font.bold: true
      }

      Text {
        anchors.baseline: chartValue.baseline
        textFormat: Text.PlainText
        text: Model.chartCompare(root.safePayload, root.chartMetric)
        color: root.mutedColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
      }

      Text {
        anchors.baseline: chartValue.baseline
        visible: text !== ""
        textFormat: Text.PlainText
        text: root.chartChange.text || ""
        color: root.toneColor(root.chartChange.tone)
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        font.bold: true
      }
    }

    Text {
      anchors.centerIn: chart
      visible: !root.chartBars || root.chartBars.length === 0
      textFormat: Text.PlainText
      text: "no data"
      color: root.mutedColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
    }

    ComboChart {
      id: chart
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: chartKpi.bottom
      anchors.bottom: parent.bottom
      anchors.leftMargin: chartPanel.pad
      anchors.rightMargin: chartPanel.pad
      anchors.topMargin: Theme.space(10)
      anchors.bottomMargin: Theme.space(10)
      visible: root.chartBars && root.chartBars.length > 0
      bars: root.chartBars
      compareBars: root.compareBars
      metric: root.chartMetric
      symbol: Model.currency(root.safePayload)
      fontFamily: root.fontFamily
      linkCursor: root.monitorUrl !== ""
      currentColor: root.currentColor
      priorColor: root.infoColor
      textColor: root.textColor
      mutedColor: root.mutedColor
      gridColor: root.lineColor
      surfaceColor: Theme.background
    }
  }
}
