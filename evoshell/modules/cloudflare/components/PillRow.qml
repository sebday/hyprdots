import QtQuick
import qs.commons

Row {
  id: pillRow

  required property var panelRoot
  property var pills: []
  property var widths: []
  spacing: Theme.space(4)

  Repeater {
    model: pillRow.pills

    Rectangle {
      id: pillBox
      required property var modelData
      required property int index
      readonly property color tone: pillRow.panelRoot ? pillRow.panelRoot.toneColor(modelData.tone) : Theme.foreground
      width: pillRow.widths[index] || 0
      height: pillLabel.implicitHeight + Theme.space(4)
      visible: width > 0
      radius: Theme.cornerRadius
      color: modelData.text === ""
        ? "transparent"
        : Qt.rgba(tone.r, tone.g, tone.b, modelData.tone ? 0.16 : 0.08)

      Text {
        id: pillLabel
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: pillBox.modelData.text
        color: pillBox.tone
        opacity: pillBox.modelData.tone ? 1 : 0.75
        font: pillRow.panelRoot.pillMetrics.font
      }
    }
  }
}
