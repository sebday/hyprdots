import QtQuick
import QtQuick.Layouts
import qs.commons
import "."
import "../Model.js" as Model

Item {
  id: entry

  required property var panelRoot
  property var row: null
  property var pills: []
  property var pillWidths: panelRoot ? panelRoot.listColumnWidths : []
  property bool showDivider: true
  // Empty when the row lives on the overview, so Esc returns there instead of
  // to a type list.
  property string openedFrom: panelRoot && panelRoot.shownDetail ? String(panelRoot.shownDetail.kind || "") : ""

  readonly property color tone: {
    if (!panelRoot) return Theme.accent
    return row && row.alarming ? panelRoot.urgent : panelRoot.statTone({ target: row ? row.kind : "" })
  }
  readonly property string subtitle: row && row.liveHost && row.liveHost !== row.name ? String(row.liveHost) : ""

  implicitHeight: entryLayout.implicitHeight + Theme.spacing.lg + (showDivider ? 1 : 0)

  Rectangle {
    anchors.fill: parent
    anchors.bottomMargin: entry.showDivider ? 1 : 0
    radius: Theme.cornerRadius
    visible: entryMouse.containsMouse
    color: {
      var fg = entry.panelRoot ? entry.panelRoot.foreground : Theme.foreground
      return Qt.rgba(fg.r, fg.g, fg.b, 0.05)
    }
  }

  RowLayout {
    id: entryLayout
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.topMargin: Theme.spacing.sm
    spacing: Theme.spacing.md

    Item {
      Layout.preferredWidth: 28
      Layout.preferredHeight: 28
      Layout.alignment: Qt.AlignVCenter

      Rectangle {
        anchors.fill: parent
        radius: Theme.cornerRadius
        color: Qt.rgba(entry.tone.r, entry.tone.g, entry.tone.b, 0.14)
      }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: Model.glyphFor(entry.row ? entry.row.kind : "")
        color: entry.tone
        font.family: entry.panelRoot ? entry.panelRoot.fontFamily : Theme.font.family
        font.pixelSize: Theme.font.body
        font.bold: true
      }
    }

    ColumnLayout {
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      spacing: 0

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: entry.row ? String(entry.row.name || "") : ""
        color: entry.row && entry.row.alarming
          ? (entry.panelRoot ? entry.panelRoot.urgent : Theme.urgent)
          : (entry.panelRoot ? entry.panelRoot.foreground : Theme.foreground)
        font.family: entry.panelRoot ? entry.panelRoot.fontFamily : Theme.font.family
        font.pixelSize: Theme.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      Text {
        Layout.fillWidth: true
        visible: entry.subtitle !== ""
        textFormat: Text.PlainText
        text: entry.subtitle
        color: entry.panelRoot ? entry.panelRoot.dim : Theme.foreground
        font.family: entry.panelRoot ? entry.panelRoot.fontFamily : Theme.font.family
        font.pixelSize: Theme.font.caption
        elide: Text.ElideRight
      }
    }

    PillRow {
      Layout.alignment: Qt.AlignVCenter
      panelRoot: entry.panelRoot
      pills: entry.pills
      widths: entry.pillWidths
    }
  }

  Rectangle {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    visible: entry.showDivider
    height: 1
    color: {
      var fg = entry.panelRoot ? entry.panelRoot.foreground : Theme.foreground
      return Qt.rgba(fg.r, fg.g, fg.b, 0.12)
    }
  }

  MouseArea {
    id: entryMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: if (entry.panelRoot) entry.panelRoot.showItem(entry.row, entry.openedFrom)
  }
}
