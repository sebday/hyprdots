import QtQuick
import qs.commons

// Bordered card with an optional legend chip interrupting the top border.
Item {
  id: root

  property string legend: ""
  property real legendX: Theme.space(14)
  property color legendColor: Qt.darker(Theme.foreground, 1.5)
  property color borderColor: Qt.rgba(legendColor.r, legendColor.g, legendColor.b, 0.9)
  property real borderWidth: 1
  property real radius: Theme.space(8)
  property color fillColor: "transparent"
  property color chipBackground: Theme.popups.background
  property string fontFamily: Theme.font.family
  property real paddingX: Theme.space(12)
  property real paddingTop: Theme.space(16)
  property real paddingBottom: Theme.space(16)
  property real contentHeight: -1

  default property alias contentData: body.data
  readonly property alias frameItem: frame

  readonly property real resolvedContentHeight: contentHeight >= 0 ? contentHeight : body.childrenRect.height
  readonly property real legendOffset: legendChip.visible ? legendChip.height / 2 : 0

  implicitHeight: resolvedContentHeight + paddingTop + paddingBottom + legendOffset

  Rectangle {
    id: frame
    anchors.fill: parent
    anchors.topMargin: root.legendOffset
    color: root.fillColor
    radius: root.radius
    border.width: root.borderWidth
    border.color: root.borderColor
    antialiasing: true
  }

  Item {
    id: legendChip
    x: root.legendX
    y: 0
    width: Math.min(legendTextItem.implicitWidth + Theme.space(8), Math.max(Theme.space(24), root.width - root.legendX - Theme.space(6)))
    height: Math.max(1, legendTextItem.implicitHeight)
    visible: root.legend !== ""

    Rectangle {
      anchors.fill: parent
      color: root.chipBackground
    }

    Text {
      id: legendTextItem
      x: Theme.space(4)
      width: Math.max(1, parent.width - Theme.space(8))
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.legend
      color: root.legendColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.caption
      font.bold: true
      elide: Text.ElideRight
    }
  }

  Item {
    id: body
    anchors.left: frame.left
    anchors.right: frame.right
    anchors.top: frame.top
    anchors.leftMargin: root.paddingX
    anchors.rightMargin: root.paddingX
    anchors.topMargin: root.paddingTop
    height: root.resolvedContentHeight
  }
}
