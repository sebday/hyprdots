import QtQuick
import qs.commons
import qs.ui

// Dashboard stat card. The label sits in the top border, as on the quota tiles.
Item {
  id: root

  property var card: ({})
  property color surfaceColor: Theme.mantle
  property color textColor: Theme.foreground
  property color mutedColor: Theme.muted
  property color upColor: Theme.ansiFallback("green")
  property color downColor: Theme.urgent
  property color flatColor: Theme.accent
  property color priorColor: Theme.accent
  property string fontFamily: "monospace"

  signal chosen(string id)

  readonly property string tone: card.tone || "flat"
  readonly property color toneColor: tone === "up" ? upColor : (tone === "down" ? downColor : flatColor)
  readonly property color lineColor: Theme.foregroundDivider
  readonly property bool selected: card.selected === true
  readonly property bool clickable: card.clickable === true
  // The column sets one track for every card, so the lines share a width
  // and a left edge down the grid. Zero leaves the line under the text.
  property int sparkTrack: 0
  property bool alignSpark: false

  readonly property int padX: Theme.space(14)
  readonly property int sparkGap: Theme.space(16)
  readonly property int sparkMin: Theme.space(72)
  readonly property int sparkHeightBeside: Theme.space(44)
  readonly property bool sparkBeside: alignSpark
    && sparkTrack >= sparkMin
    && width >= padX * 2 + sparkGap + sparkTrack + Theme.space(88)
  readonly property bool hasSpark: (card.spark && card.spark.length > 0)
    || (card.priorSpark && card.priorSpark.length > 0)

  FieldsetBox {
    id: box
    anchors.fill: parent
    legend: root.card.label || ""
    legendColor: root.mutedColor
    borderColor: root.selected ? root.textColor : root.lineColor
    borderWidth: root.selected ? 2 : 1
    fillColor: root.selected
      ? Theme.mixColors(root.surfaceColor, root.textColor, 0.08)
      : (hover.hovered && root.clickable
        ? Theme.mixColors(root.surfaceColor, root.textColor, 0.04)
        : root.surfaceColor)
    chipBackground: Theme.background
    fontFamily: root.fontFamily
    paddingX: Theme.space(14) + Theme.space(4)
    paddingTop: Theme.space(6)
    paddingBottom: Theme.space(8)
    contentHeight: Math.max(0, root.height - legendOffset - paddingTop - paddingBottom)

    Column {
      id: textCol
      width: root.sparkBeside
        ? Math.max(0, parent.width - root.sparkGap - root.sparkTrack)
        : parent.width
      anchors.verticalCenter: parent.verticalCenter
      spacing: Theme.space(2)

      Row {
        id: valueRow
        width: textCol.width
        spacing: unitText.visible ? Theme.space(4) : 0

        Text {
          id: valueText
          visible: !unitText.visible
          width: valueRow.width
          textFormat: Text.PlainText
          text: root.card.value || "—"
          fontSizeMode: Text.HorizontalFit
          minimumPixelSize: Theme.font.caption
          color: root.card.valueColor || root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.display
          font.bold: true
        }

        Text {
          id: valueWithUnit
          visible: unitText.visible
          textFormat: Text.PlainText
          text: root.card.value || "—"
          color: root.card.valueColor || root.textColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.display
          font.bold: true
        }

        Text {
          id: unitText
          visible: text !== ""
          anchors.baseline: valueWithUnit.baseline
          textFormat: Text.PlainText
          text: root.card.unit || ""
          color: root.mutedColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
        }
      }

      Row {
        id: figures
        width: textCol.width
        spacing: Theme.space(6)
        clip: true

        Text {
          id: deltaText
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.card.delta || ""
          color: root.tone === "flat" ? root.mutedColor : root.toneColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
          font.bold: true
        }

        Text {
          id: compareText
          width: Math.max(0, figures.width - (deltaText.visible ? deltaText.implicitWidth + figures.spacing : 0))
          textFormat: Text.PlainText
          text: root.card.compare || ""
          elide: Text.ElideRight
          color: root.tone === "flat" ? root.mutedColor : root.toneColor
          font.family: root.fontFamily
          font.pixelSize: Theme.font.caption
        }
      }
    }

    Sparkline {
      // Height comes from the card, not from this item's own y, so the
      // fieldset body does not loop through its children.
      readonly property real room: root.sparkBeside
        ? Math.min(root.sparkHeightBeside, box.contentHeight)
        : Math.max(0, box.contentHeight - textCol.height - Theme.space(4))

      x: root.sparkBeside ? parent.width - width : 0
      y: root.sparkBeside
        ? Math.max(0, Math.round((box.contentHeight - room) / 2))
        : textCol.y + textCol.height + Theme.space(4)
      width: root.sparkBeside ? root.sparkTrack : parent.width
      height: room > Theme.space(24) ? room : 0
      visible: root.hasSpark && width > 8 && height > Theme.space(24)
      points: root.card.spark || []
      priorPoints: root.card.priorSpark || []
      strokeColor: root.toneColor
      priorColor: root.priorColor
    }
  }

  HoverHandler {
    id: hover
    cursorShape: root.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
  }

  TapHandler {
    enabled: root.clickable
    onTapped: root.chosen(root.card.id)
  }
}
