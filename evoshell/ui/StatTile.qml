import QtQuick
import qs.commons

// Bordered KPI stat tile with a top-left legend chip and centered value.
Item {
  id: root

  property string value: ""
  property string label: ""
  property color valueColor: Theme.accent
  property color labelColor: Qt.darker(Theme.foreground, 1.55)
  property color borderColor: Qt.rgba(labelColor.r, labelColor.g, labelColor.b, 0.9)
  property color tileFill: "transparent"
  property color chipBackground: Theme.popups.background
  property string fontFamily: Theme.font.family
  property real legendX: Theme.space(14)
  property bool selected: false
  property bool clickable: false
  property real animatedValue: -1
  property bool streakFormat: false
  property bool showDashWhenZero: false

  signal clicked()

  readonly property string displayValue: {
    if (animatedValue < 0)
      return value
    var n = Math.round(animatedValue)
    if (streakFormat)
      return n > 0 ? n + (n === 1 ? " day" : " days") : "—"
    if (showDashWhenZero && n <= 0)
      return "—"
    return String(n)
  }

  implicitWidth: Theme.space(108)
  implicitHeight: Theme.font.heading + Theme.space(56)

  FieldsetBox {
    id: box
    anchors.fill: parent
    legend: root.label
    legendX: root.legendX
    legendColor: root.labelColor
    borderColor: root.selected ? root.valueColor : root.borderColor
    borderWidth: root.selected ? 2 : 1
    fillColor: hover.containsMouse && root.clickable && root.tileFill.a > 0
      ? Theme.mixColors(root.tileFill, Theme.foreground, 0.04)
      : root.tileFill
    chipBackground: root.chipBackground
    fontFamily: root.fontFamily
    paddingX: 0
    paddingTop: 0
    paddingBottom: 0
  }

  Text {
    anchors.fill: parent
    anchors.topMargin: box.legendOffset
    anchors.leftMargin: Theme.space(8)
    anchors.rightMargin: Theme.space(8)
    textFormat: Text.PlainText
    text: root.displayValue
    color: root.valueColor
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
    id: hover
    anchors.fill: parent
    enabled: root.clickable
    hoverEnabled: enabled
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: root.clicked()
  }
}
