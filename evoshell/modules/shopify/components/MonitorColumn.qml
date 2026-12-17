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
  property string fontFamily: "monospace"

  readonly property var view: Model.monitorSections(snapshot)
  readonly property int gap: Theme.space(8)
  readonly property int sectionGap: Theme.space(22)
  readonly property int contentHeight: stack.implicitHeight

  function openSection(id) {
    Quickshell.execDetached(["xdg-open", Model.monitorUrl(id)])
  }

  function cardWidth(columns) {
    return Math.max(1, Math.floor((width - gap * (columns - 1)) / columns))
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
    }

    Column {
      visible: root.view.ok
      width: parent.width
      spacing: root.gap

      Row {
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
            width: root.cardWidth(5)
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
      width: parent.width
      usageRaw: root.usageRaw
      loading: root.usageLoading
      fontFamily: root.fontFamily
    }
    }
  }
}
