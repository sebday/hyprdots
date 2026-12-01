import QtQuick
import qs.commons

// Bottom action shortcut hints row shared by SystemMenu, Runner, and ClipboardMenu.
Row {
  id: root

  property var items: []
  property bool actionsOpen: false
  property int actionIndex: 0
  property color accentColor: Theme.accent
  property color foregroundColor: Theme.foreground

  signal triggered(int index)

  spacing: 10

  Repeater {
    model: root.items

    delegate: Item {
      id: actionChip
      required property var modelData
      required property int index

      readonly property bool armed: root.actionsOpen
        ? index === root.actionIndex
        : index === 0
      readonly property string keyText: {
        if (index === 0)
          return "⏎"
        var key = modelData && modelData.key ? String(modelData.key) : ""
        if (key === "backspace")
          return "⌫"
        if (key && modelData.alt)
          return "alt+" + key
        return key
      }

      width: chipRow.implicitWidth
      height: chipRow.implicitHeight

      Row {
        id: chipRow
        spacing: 4

        Text {
          visible: actionChip.keyText !== ""
          anchors.verticalCenter: parent.verticalCenter
          text: actionChip.keyText
          color: root.accentColor
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSizeS
          font.bold: Theme.fontBold
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          text: actionChip.modelData
            ? String(actionChip.modelData.label || "").toLowerCase()
            : ""
          color: root.foregroundColor
          opacity: actionChip.armed ? Theme.opacitySecondary : Theme.opacityMuted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSizeS
        }
      }

      MouseArea {
        anchors.fill: parent
        anchors.margins: -4
        cursorShape: Qt.PointingHandCursor
        onClicked: root.triggered(actionChip.index)
      }
    }
  }
}
