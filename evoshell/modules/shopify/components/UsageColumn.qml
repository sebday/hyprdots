import QtQuick
import Quickshell
import qs.commons
import qs.ui
import "../../grok/Model.js" as Grok

// One AI row: Grok and Gemini quota tiles, the same figures as evo.grok.
Column {
  id: root

  property string usageRaw: ""
  property bool loading: false
  property string fontFamily: Theme.font.family

  spacing: Theme.space(8)

  readonly property var payload: Grok.parsePayload(usageRaw)
  readonly property var detail: payload.detail || Grok.emptyDetail()
  readonly property bool ready: payload.ok === true
  readonly property var palette: Grok.heatmapColors(Theme.accent)
  readonly property color foreground: Theme.foreground
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property color cycleColor: Grok.cycleColor(detail, palette)
  readonly property color dayColor: detail.cursorColor || palette[2]
  readonly property color themeGreen: Theme.ansiFallback("green")
  readonly property color themeBlue: Theme.ansiFallback("blue")
  readonly property color themeOrange: Theme.ansiFallback("orange")
  readonly property color themeRed: Theme.ansiFallback("red")
  readonly property int daysLeft: Grok.grokDaysLeft(detail, payload)
  readonly property int geminiDays: Grok.geminiDaysLeft(detail)
  readonly property real includedLeft: Math.max(0, Math.min(100, 100 - (Number(payload.cursorPercent) || 0)))

  readonly property var aiTiles: {
    var tiles = []
    if (root.daysLeft >= 0) {
      tiles.push({
        label: "grok days",
        value: String(root.daysLeft),
        border: root.cycleColor,
        valueColor: root.cycleColor
      })
    }
    if (Grok.showTokens(root.detail)) {
      tiles.push({
        label: "tokens",
        value: Grok.formatTokensStat(root.detail.tokensTotal || 0),
        border: root.dayColor,
        valueColor: root.foreground
      })
    }
    var grokTone = Grok.remainingStageColor(root.includedLeft, root.themeGreen, root.themeBlue, root.themeOrange, root.themeRed)
    tiles.push({
      label: "grok",
      value: Math.round(root.includedLeft) + "%",
      border: grokTone,
      valueColor: root.foreground
    })
    if (root.geminiDays >= 0) {
      tiles.push({
        label: "gemini days",
        value: String(root.geminiDays),
        border: root.cycleColor,
        valueColor: root.cycleColor
      })
    }
    var weeks = Grok.geminiWeeks(root.detail)
    var i
    for (i = 0; i < weeks.length; i++) {
      var tone = Grok.remainingStageColor(weeks[i].remaining, root.themeGreen, root.themeBlue, root.themeOrange, root.themeRed)
      tiles.push({
        label: weeks[i].label,
        value: Math.round(weeks[i].remaining) + "%",
        border: tone,
        valueColor: root.foreground
      })
    }
    return tiles
  }

  function openBilling() {
    Quickshell.execDetached(["brave", "--new-window", "https://grok.com/dashboard/billing"])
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
    height: aiHeader.implicitHeight
    visible: root.ready
    cursorShape: Qt.PointingHandCursor
    onClicked: root.openBilling()

    Row {
      id: aiHeader
      width: parent.width
      spacing: Theme.space(8)

      Text {
        textFormat: Text.PlainText
        text: "󰧑"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Theme.font.display
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        textFormat: Text.PlainText
        text: "AI"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Theme.font.heading
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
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

        Text {
          width: parent.width
          anchors.verticalCenter: parent.verticalCenter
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
      }
    }
  }
}
