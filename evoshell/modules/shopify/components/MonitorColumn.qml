import QtQuick
import QtQuick.Controls
import Quickshell
import qs.commons
import "../Model.js" as Model

// Apps and Scraping stat boxes, matching the monitor homepage.
Item {
  id: root

  property var snapshot: ({})
  property bool loading: false
  property string usageRaw: ""
  property bool usageLoading: false
  property color surfaceColor: Theme.mantle
  property color lineColor: Theme.foregroundDivider
  property color mutedColor: Theme.muted
  property color textColor: Theme.foreground
  property color upColor: Theme.ansiFallback("green")
  property color downColor: Theme.urgent
  property color infoColor: Theme.accent
  property string fontFamily: "monospace"

  readonly property var view: Model.monitorSections(snapshot)
  readonly property int gap: Theme.space(8)
  readonly property int sectionGap: Theme.space(12)
  readonly property int contentHeight: stack.implicitHeight
  // Matches the store Daily revenue panel, measured from the first store.
  property int chartHeight: 0
  // Wide layout: the AI chart takes the leftover column height. Narrow layout keeps a fixed chart.
  property bool fitUsageChart: false

  function openSection(id) {
    Quickshell.execDetached(["xdg-open", Model.monitorUrl(id)])
  }

  function cardWidth(columns) {
    return Math.max(1, Math.floor((width - gap * (columns - 1)) / columns))
  }

  readonly property int appsBlockHeight: {
    if (!appsBlock.visible)
      return 0
    var h = appsHeader.height + gap + Theme.space(78)
    if (appsChartPanel.visible)
      h += gap + appsChartPanel.height
    return h
  }

  readonly property int scrapingBlockHeight: {
    if (!scrapingBlock.visible)
      return 0
    return scrapingHeader.height + gap + Theme.space(78)
  }

  // Chart box height that leaves a few pixels under the column, so it does not scroll.
  readonly property int usageChartBoxHeight: {
    if (!fitUsageChart || !usageCol.chartVisible)
      return 0
    var parts = usageCol.blockAboveChart
    var blocks = 1
    if (monitorStatus.visible) {
      parts += monitorStatus.height
      blocks++
    }
    if (appsBlock.visible) {
      parts += appsBlockHeight
      blocks++
    }
    if (scrapingBlock.visible) {
      parts += scrapingBlockHeight
      blocks++
    }
    var gaps = sectionGap * Math.max(0, blocks - 1)
    var room = scroll.height - parts - gaps - Theme.space(4)
    return Math.max(Theme.space(44), Math.floor(room))
  }

  Flickable {
    id: scroll
    anchors.fill: parent
    clip: true
    contentWidth: width
    contentHeight: stack.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.VerticalFlick
    interactive: contentHeight > height

    ScrollBar.vertical: ScrollBar {
      policy: scroll.contentHeight > scroll.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
    }

    Column {
    id: stack
    width: scroll.width
    spacing: root.sectionGap

    Text {
      id: monitorStatus
      visible: !root.view.ok
      width: parent.width
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: root.loading ? "Loading…" : (root.view.error || "Monitor unavailable")
      color: root.loading ? root.mutedColor : root.downColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
    }

    Column {
      id: appsBlock
      visible: root.view.ok
      width: parent.width
      spacing: root.gap

      Row {
        id: appsHeader
        width: parent.width
        height: Math.max(appsIcon.implicitHeight, appsTitle.implicitHeight)
        spacing: Theme.space(8)

        Text {
          id: appsIcon
          textFormat: Text.PlainText
          text: "󰀻"
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.display
          anchors.verticalCenter: parent.verticalCenter
        }

        Text {
          id: appsTitle
          textFormat: Text.PlainText
          text: "Apps"
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.heading
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }

        Rectangle {
          visible: root.view.appsPill !== ""
          radius: height / 2
          color: Theme.mixColors(root.surfaceColor, root.textColor, 0.08)
          width: appsPillText.implicitWidth + Theme.space(16)
          height: appsPillText.implicitHeight + Theme.space(4)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            id: appsPillText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.view.appsPill
            color: root.textColor
            font.family: root.fontFamily
            font.pixelSize: Theme.font.caption
            font.bold: true
          }
        }

        Text {
          textFormat: Text.PlainText
          text: root.view.appsRange
          color: root.mutedColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      Row {
        width: parent.width
        spacing: root.gap

        Repeater {
          model: root.view.apps

          StatCard {
            required property var modelData
            width: root.cardWidth(4)
            height: Theme.space(78)
            card: modelData
            alignSpark: false
            sparkTrack: 0
            surfaceColor: root.surfaceColor
            textColor: root.textColor
            mutedColor: root.mutedColor
            upColor: root.upColor
            downColor: root.downColor
            flatColor: root.lineColor
            priorColor: root.lineColor
            fontFamily: root.fontFamily
            onChosen: function(id) { root.openSection(id) }
          }
        }
      }

      Rectangle {
        id: appsChartPanel
        width: parent.width
        height: root.chartHeight
        visible: root.chartHeight > 0
        radius: Theme.space(8)
        color: root.surfaceColor
        border.width: 1
        border.color: root.lineColor

        readonly property int pad: Theme.space(16)

        Text {
          id: appsChartTitle
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.margins: appsChartPanel.pad
          textFormat: Text.PlainText
          text: "Daily"
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.body
          font.bold: true
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: appsChartPanel.pad
          anchors.verticalCenter: appsChartTitle.verticalCenter
          spacing: Theme.space(14)

          Repeater {
            model: [
              { color: root.upColor, text: "Installs", mark: "bar" },
              { color: root.downColor, text: "Uninstalls", mark: "bar" },
              { color: root.infoColor, text: "Errors", mark: "line" }
            ]

            Row {
              required property var modelData
              spacing: Theme.space(6)

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.space(8)
                height: modelData.mark === "line" ? Theme.space(3) : width
                radius: modelData.mark === "line" ? 1 : 2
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

        Text {
          anchors.centerIn: appsPlot
          visible: !root.view.days || root.view.days.length === 0
          textFormat: Text.PlainText
          text: root.loading ? "Loading…" : "no data"
          color: root.mutedColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.body
        }

        AppsChart {
          id: appsPlot
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: appsChartTitle.bottom
          anchors.bottom: parent.bottom
          anchors.leftMargin: appsChartPanel.pad
          anchors.rightMargin: appsChartPanel.pad
          anchors.topMargin: Theme.space(10)
          anchors.bottomMargin: Theme.space(10)
          visible: root.view.days && root.view.days.length > 0
          days: root.view.days
          fontFamily: root.fontFamily
          installColor: root.upColor
          uninstallColor: root.downColor
          errorColor: root.infoColor
          textColor: root.textColor
          mutedColor: root.mutedColor
          gridColor: root.lineColor
          surfaceColor: Theme.background
        }
      }
    }

    Column {
      id: scrapingBlock
      visible: root.view.ok
      width: parent.width
      spacing: root.gap

      Row {
        id: scrapingHeader
        width: parent.width
        spacing: Theme.space(8)

        Text {
          textFormat: Text.PlainText
          text: "󱇪"
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.display
          anchors.verticalCenter: parent.verticalCenter
        }

        Text {
          textFormat: Text.PlainText
          text: "Scraping"
          color: root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.heading
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }

        Rectangle {
          visible: root.view.scrapingPill !== ""
          radius: height / 2
          color: Theme.mixColors(root.surfaceColor, root.textColor, 0.08)
          width: scrapingPillText.implicitWidth + Theme.space(16)
          height: scrapingPillText.implicitHeight + Theme.space(4)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            id: scrapingPillText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.view.scrapingPill
            color: root.textColor
            font.family: root.fontFamily
            font.pixelSize: Theme.font.caption
            font.bold: true
          }
        }

        Text {
          textFormat: Text.PlainText
          text: root.view.scrapingRange
          color: root.mutedColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      Row {
        width: parent.width
        spacing: root.gap

        Repeater {
          model: root.view.scraping

          StatCard {
            required property var modelData
            width: root.cardWidth(Math.max(1, root.view.scraping.length))
            height: Theme.space(78)
            card: modelData
            alignSpark: false
            sparkTrack: 0
            surfaceColor: root.surfaceColor
            textColor: root.textColor
            mutedColor: root.mutedColor
            upColor: root.upColor
            downColor: root.downColor
            flatColor: root.lineColor
            priorColor: root.lineColor
            fontFamily: root.fontFamily
            onChosen: function(id) { root.openSection(id) }
          }
        }
      }
    }

    UsageColumn {
      id: usageCol
      width: parent.width
      usageRaw: root.usageRaw
      loading: root.usageLoading
      fontFamily: root.fontFamily
      surfaceColor: root.surfaceColor
      lineColor: root.lineColor
      textColor: root.textColor
      chartBoxHeight: root.usageChartBoxHeight
    }
    }
  }
}
