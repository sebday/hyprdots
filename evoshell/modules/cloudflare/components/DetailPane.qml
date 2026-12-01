import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.commons
import qs.ui
import "../Model.js" as Model

Item {
  id: detailPane

  required property var panelRoot
  readonly property var cf: panelRoot ? panelRoot.cf : null
  readonly property real contentImplicitHeight: detailColumn.implicitHeight

  readonly property string kind: panelRoot ? panelRoot.shownDetail.kind : ""
  readonly property bool itemMode: panelRoot ? panelRoot.shownDetail.name !== "" : false
  readonly property color tone: {
    if (!panelRoot) return Theme.accent
    return itemMode && panelRoot.detailItem && panelRoot.detailItem.alarming
      ? panelRoot.urgent : panelRoot.statTone({ target: kind })
  }

  visible: width > 0
  clip: true

  Flickable {
    id: detailFlick
    width: panelRoot ? panelRoot.detailInnerWidth : parent.width
    height: parent.height
    contentWidth: width
    contentHeight: detailColumn.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.VerticalFlick
    interactive: contentHeight > height
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    Column {
      id: detailColumn
      width: detailFlick.width
      spacing: Theme.space(12)

      RowLayout {
        width: parent.width
        spacing: Theme.spacing.md

        PaneButton {
          visible: detailPane.itemMode && panelRoot && panelRoot.shownDetail.from !== ""
          glyph: "\uf053"
          onClicked: if (panelRoot) panelRoot.stepBack()
        }

        Item {
          Layout.preferredWidth: 34
          Layout.preferredHeight: 34

          Rectangle {
            anchors.fill: parent
            radius: Theme.cornerRadius
            color: Qt.rgba(detailPane.tone.r, detailPane.tone.g, detailPane.tone.b, 0.14)
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: Model.glyphFor(detailPane.kind)
            color: detailPane.tone
            font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
            font.pixelSize: Theme.font.title
            font.bold: true
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 0

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: detailPane.itemMode
              ? (panelRoot ? panelRoot.shownDetail.name : "")
              : Model.typeLabel(detailPane.kind)
            color: panelRoot ? panelRoot.foreground : Theme.foreground
            font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
            font.pixelSize: Theme.font.title
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: detailPane.itemMode
              ? Model.typeName(detailPane.kind)
              : (panelRoot ? panelRoot.detailListRows.length : 0) + " total, busiest first"
            color: panelRoot ? panelRoot.dim : Theme.foreground
            font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
            font.pixelSize: Theme.font.caption
            font.bold: true
            elide: Text.ElideRight
          }
        }

        PaneButton {
          glyph: "\uf00d"
          onClicked: if (panelRoot) panelRoot.detail = null
        }
      }

      Column {
        width: parent.width
        spacing: 0
        visible: !detailPane.itemMode

        Repeater {
          model: panelRoot ? panelRoot.detailListRows : []

          ResourceEntry {
            required property var modelData
            required property int index
            width: detailColumn.width
            row: modelData
            pills: panelRoot && panelRoot.detailListPills[index] ? panelRoot.detailListPills[index] : []
            showDivider: panelRoot ? index < panelRoot.detailListRows.length - 1 : false
          }
        }
      }

      Column {
        width: parent.width
        spacing: Theme.space(10)
        visible: detailPane.itemMode

        Repeater {
          model: panelRoot ? panelRoot.detailFieldRows : []

          RowLayout {
            required property var modelData
            width: detailColumn.width
            spacing: Theme.spacing.md

            Text {
              Layout.preferredWidth: Theme.space(96)
              Layout.alignment: Qt.AlignTop
              textFormat: Text.PlainText
              text: modelData.label
              color: panelRoot ? panelRoot.dim : Theme.foreground
              font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
              font.pixelSize: Theme.font.caption
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignTop
              textFormat: Text.PlainText
              text: modelData.value
              color: modelData.alarming
                ? (panelRoot ? panelRoot.urgent : Theme.urgent)
                : (panelRoot ? panelRoot.foreground : Theme.foreground)
              font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
              font.pixelSize: Theme.font.body
              wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }
          }
        }

        Text {
          width: parent.width
          visible: panelRoot ? panelRoot.detailFieldRows.length === 0 : false
          textFormat: Text.PlainText
          text: panelRoot && panelRoot.detailItem ? "Nothing more to show" : "No longer exists"
          color: panelRoot ? panelRoot.dim : Theme.foreground
          font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
          font.pixelSize: Theme.font.body
        }
      }

      Column {
        width: parent.width
        spacing: Theme.space(8)
        visible: detailPane.itemMode && detailPane.kind === "zone"

        PanelSectionHeader {
          width: parent.width
          text: panelRoot && panelRoot.zoneInfoEntry && panelRoot.zoneInfoEntry.loading ? "SECURITY  \u2026" : "SECURITY"
          foreground: panelRoot ? panelRoot.foreground : Theme.foreground
          fontFamily: panelRoot ? panelRoot.fontFamily : Theme.font.family
        }

        Grid {
          id: securityGrid
          width: parent.width
          columns: 2
          columnSpacing: Theme.spacing.lg
          rowSpacing: Theme.space(6)

          Repeater {
            model: panelRoot ? panelRoot.securityRows : []

            RowLayout {
              required property var modelData
              width: (securityGrid.width - securityGrid.columnSpacing) / 2
              spacing: Theme.spacing.md

              Text {
                Layout.preferredWidth: panelRoot ? panelRoot.securityLabelWidth : 0
                textFormat: Text.PlainText
                text: modelData.label
                color: panelRoot ? panelRoot.dim : Theme.foreground
                font: panelRoot.pillMetrics.font
                elide: Text.ElideRight
              }

              PillRow {
                pills: [modelData.pill]
                widths: [panelRoot ? panelRoot.securityPillWidth : 0]
              }

              Item { Layout.fillWidth: true }
            }
          }
        }

        Text {
          width: parent.width
          visible: !!(panelRoot && panelRoot.zoneInfoEntry && panelRoot.zoneInfoEntry.error)
          textFormat: Text.PlainText
          text: panelRoot && panelRoot.zoneInfoEntry ? panelRoot.zoneInfoEntry.error : ""
          color: panelRoot ? panelRoot.urgent : Theme.urgent
          font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
          font.pixelSize: Theme.font.caption
          wrapMode: Text.WordWrap
        }
      }

      Column {
        width: parent.width
        spacing: 0
        visible: detailPane.itemMode && panelRoot && panelRoot.detailHosts.length > 0

        RowLayout {
          width: parent.width
          spacing: Theme.spacing.md

          PanelSectionHeader {
            Layout.fillWidth: true
            text: "UPTIME"
            foreground: panelRoot ? panelRoot.foreground : Theme.foreground
            fontFamily: panelRoot ? panelRoot.fontFamily : Theme.font.family
          }

          PaneButton {
            glyph: "\uf021"
            onClicked: if (panelRoot) panelRoot.recheckAll()
          }
        }

        Repeater {
          model: panelRoot ? panelRoot.detailHosts : []

          HostEntry {
            required property var modelData
            required property int index
            width: detailColumn.width
            host: modelData.host
            proxied: modelData.proxied
            pills: panelRoot && panelRoot.hostPills[index] ? panelRoot.hostPills[index] : []
          }
        }
      }
    }
  }

  component PaneButton: Rectangle {
    id: paneButton
    property string glyph: ""
    signal clicked()

    Layout.preferredWidth: 28
    Layout.preferredHeight: 28
    Layout.alignment: Qt.AlignVCenter
    radius: Theme.cornerRadius
    color: {
      var fg = panelRoot ? panelRoot.foreground : Theme.foreground
      return Qt.rgba(fg.r, fg.g, fg.b, buttonMouse.containsMouse ? 0.12 : 0.06)
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: paneButton.glyph
      color: panelRoot ? panelRoot.foreground : Theme.foreground
      font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
      font.pixelSize: Theme.font.caption
    }

    MouseArea {
      id: buttonMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: paneButton.clicked()
    }
  }

  component PillRow: Row {
    id: pillRow
    property var pills: []
    property var widths: []
    spacing: Theme.space(4)

    Repeater {
      model: pillRow.pills

      Rectangle {
        id: pillBox
        required property var modelData
        required property int index
        readonly property color tone: panelRoot ? panelRoot.toneColor(modelData.tone) : Theme.foreground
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
          font: panelRoot.pillMetrics.font
        }
      }
    }
  }

  component HostEntry: Item {
    id: hostEntry
    property string host: ""
    property bool proxied: true
    property var pills: []

    implicitHeight: hostLayout.implicitHeight + Theme.spacing.md

    Rectangle {
      anchors.fill: parent
      radius: Theme.cornerRadius
      visible: hostMouse.containsMouse
      color: {
        var fg = panelRoot ? panelRoot.foreground : Theme.foreground
        return Qt.rgba(fg.r, fg.g, fg.b, 0.05)
      }
    }

    RowLayout {
      id: hostLayout
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Theme.spacing.md

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: hostEntry.host
        color: panelRoot ? panelRoot.foreground : Theme.foreground
        opacity: hostEntry.proxied ? 1 : 0.6
        font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
        font.pixelSize: Theme.font.body
        elide: Text.ElideMiddle
      }

      PillRow {
        pills: hostEntry.pills
        widths: panelRoot ? panelRoot.hostColumnWidths : []
      }
    }

    MouseArea {
      id: hostMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: if (detailPane.cf) detailPane.cf.checkHosts([hostEntry.host], true)
    }
  }

  component ResourceEntry: Item {
    id: entry
    property var row: null
    property var pills: []
    property bool showDivider: true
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
        var fg = panelRoot ? panelRoot.foreground : Theme.foreground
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
          font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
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
            ? (panelRoot ? panelRoot.urgent : Theme.urgent)
            : (panelRoot ? panelRoot.foreground : Theme.foreground)
          font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
          font.pixelSize: Theme.font.body
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          visible: entry.subtitle !== ""
          textFormat: Text.PlainText
          text: entry.subtitle
          color: panelRoot ? panelRoot.dim : Theme.foreground
          font.family: panelRoot ? panelRoot.fontFamily : Theme.font.family
          font.pixelSize: Theme.font.caption
          elide: Text.ElideRight
        }
      }

      PillRow {
        Layout.alignment: Qt.AlignVCenter
        pills: entry.pills
        widths: panelRoot ? panelRoot.listColumnWidths : []
      }
    }

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      visible: entry.showDivider
      height: 1
      color: {
        var fg = panelRoot ? panelRoot.foreground : Theme.foreground
        return Qt.rgba(fg.r, fg.g, fg.b, 0.12)
      }
    }

    MouseArea {
      id: entryMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: if (panelRoot) panelRoot.showItem(entry.row, panelRoot.shownDetail.kind)
    }
  }
}
