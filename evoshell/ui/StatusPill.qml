import QtQuick
import qs.commons

// Rounded status badge tinted from textColor.
Rectangle {
  id: root

  property string text: ""
  property color foreground: Theme.foreground
  property color textColor: foreground
  property string fontFamily: Theme.font.family
  property real fillOpacity: 0.14
  property real pixelSize: Theme.font.caption
  property bool bold: true

  implicitWidth: pillText.implicitWidth + Theme.spacing.lg * 2
  implicitHeight: pillText.implicitHeight + Theme.spacing.sm * 2
  radius: implicitHeight / 2
  color: Qt.rgba(textColor.r, textColor.g, textColor.b, fillOpacity)

  Text {
    id: pillText
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.text
    color: root.textColor
    font.family: root.fontFamily
    font.pixelSize: root.pixelSize
    font.bold: root.bold
  }
}
