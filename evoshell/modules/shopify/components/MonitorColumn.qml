import QtQuick
import Quickshell
import qs.commons
import "../Model.js" as Model

// Right-hand column. Wide layout: Apps and Scraping side by side, AI underneath.
// Narrow layout stacks the three areas. The store column is unchanged.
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
  readonly property int framePad: Theme.space(12)
  readonly property int cardH: Theme.space(78)
  // Wide layout puts Apps and Scraping beside each other. The AI chart stays
  // stat-box height, and Cloudflare sits in the space under it.
  property bool fitUsageChart: false
  readonly property bool sideBySide: fitUsageChart && view.ok
  readonly property int appsCols: sideBySide ? 2 : 4
  readonly property var scrapeCards: {
    var cards = (root.view.scraping || []).slice()
    cards.splice(Math.min(1, cards.length), 0, cfGlance.neuronCard)
    return cards
  }
  readonly property int scrapeCols: sideBySide ? 2 : Math.max(1, scrapeCards.length)
  // Natural stacked height. The wide layout fills the pane instead of reading this back.
  readonly property int contentHeight: !view.ok
    ? monitorStatus.implicitHeight
    : appsFrame.implicitHeight + sectionGap + scrapeFrame.implicitHeight + sectionGap + aiFrame.implicitHeight
  // Side-by-side height. Apps and Scraping share the top band.
  readonly property int wideContentHeight: !view.ok
    ? monitorStatus.implicitHeight
    : topBand + sectionGap + aiFrame.implicitHeight

  function openSection(id) {
    if (id === "neurons") {
      cfGlance.openKind("ai")
      return
    }
    Quickshell.execDetached(["/usr/bin/brave", "--app=" + Model.monitorUrl(id)])
  }

  function span(areaWidth, columns) {
    var n = Math.max(1, columns)
    return Math.max(1, Math.floor((areaWidth - gap * (n - 1)) / n))
  }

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

  Item {
    id: board
    visible: root.view.ok
    anchors.fill: parent
    clip: true

      AreaBox {
        id: appsFrame
        x: 0
        y: 0
        topPad: 0
        width: root.sideBySide ? (parent.width - root.sectionGap) / 2 : parent.width
        height: root.sideBySide ? root.topBand : implicitHeight
        implicitHeight: appsCol.implicitHeight + root.framePad + topPad

        Column {
          id: appsCol
          width: parent.width
          spacing: root.gap

          SectionHead {
            title: "Apps"
            pill: root.view.appsPill
            range: root.view.appsRange
          }

          Grid {
            width: parent.width
            columns: root.appsCols
            rowSpacing: root.gap
            columnSpacing: root.gap

            Repeater {
              model: root.view.apps

              StatCard {
                required property var modelData
                width: root.span(appsCol.width, root.appsCols)
                height: root.cardH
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
      }

      AreaBox {
        id: scrapeFrame
        x: root.sideBySide ? appsFrame.width + root.sectionGap : 0
        y: root.sideBySide ? 0 : appsFrame.height + root.sectionGap
        topPad: 0
        width: appsFrame.width
        height: root.sideBySide ? root.topBand : implicitHeight
        implicitHeight: scrapeCol.implicitHeight + root.framePad + topPad

        Column {
          id: scrapeCol
          width: parent.width
          spacing: root.gap

          SectionHead {
            title: "Scraping"
            pill: root.view.scrapingPill
            range: root.view.scrapingRange
          }

          Grid {
            width: parent.width
            columns: root.scrapeCols
            rowSpacing: root.gap
            columnSpacing: root.gap

            Repeater {
              model: root.scrapeCards

              StatCard {
                required property var modelData
                width: root.span(scrapeCol.width, root.scrapeCols)
                height: root.cardH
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
      }

      AreaBox {
        id: aiFrame
        x: 0
        y: root.sideBySide ? root.topBand + root.sectionGap : scrapeFrame.y + scrapeFrame.height + root.sectionGap
        width: parent.width
        height: root.sideBySide
          ? Math.max(1, parent.height - y)
          : implicitHeight
        implicitHeight: aiCol.implicitHeight + root.framePad * 2

        Column {
          id: aiCol
          width: parent.width
          // Same clear space as between the Apps row and the AI heading:
          // the Apps frame's bottom pad, the section gap, and the AI frame's top pad.
          spacing: root.framePad * 2 + root.sectionGap

          UsageColumn {
            id: usageCol
            width: parent.width
            usageRaw: root.usageRaw
            loading: root.usageLoading
            fontFamily: root.fontFamily
            surfaceColor: root.surfaceColor
            lineColor: root.lineColor
            textColor: root.textColor
          }

          CloudflareGlance {
            id: cfGlance
            width: parent.width
            fontFamily: root.fontFamily
            textColor: root.textColor
            mutedColor: root.mutedColor
            surfaceColor: root.surfaceColor
          }
        }
      }
    }

  readonly property int topBand: Math.max(appsFrame.implicitHeight, scrapeFrame.implicitHeight)

  component AreaBox: Rectangle {
    id: area
    property int topPad: root.framePad
    color: "transparent"
    border.width: 0
    clip: true

    default property alias content: holder.children

    Item {
      id: holder
      anchors.fill: parent
      anchors.leftMargin: root.framePad
      anchors.rightMargin: root.framePad
      anchors.bottomMargin: root.framePad
      anchors.topMargin: area.topPad
    }
  }

  component SectionHead: Row {
    id: head
    property string title: ""
    property string pill: ""
    property string range: ""

    width: parent.width
    height: titleText.implicitHeight
    spacing: Theme.space(8)

    Text {
      id: titleText
      textFormat: Text.PlainText
      text: head.title
      color: root.textColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.heading
      font.bold: true
      anchors.verticalCenter: parent.verticalCenter
    }

    Rectangle {
      visible: head.pill !== ""
      radius: height / 2
      color: Theme.mixColors(root.surfaceColor, root.textColor, 0.08)
      width: pillText.implicitWidth + Theme.space(16)
      height: pillText.implicitHeight + Theme.space(4)
      anchors.verticalCenter: parent.verticalCenter

      Text {
        id: pillText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: head.pill
        color: root.textColor
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        font.bold: true
      }
    }

    Text {
      textFormat: Text.PlainText
      text: head.range
      color: root.mutedColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.caption
      anchors.verticalCenter: parent.verticalCenter
    }
  }
}
