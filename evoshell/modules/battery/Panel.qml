import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.battery"
  ipcTarget: "evo.battery"
  manageIpc: !!root.hostWidget && root.hostWidget.ownsIpc

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: bar ? bar.barForeground : Theme.foreground
  readonly property color accent: Theme.accent
  readonly property color urgent: bar ? bar.urgent : Theme.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family
  readonly property string script: {
    var dir = bar && bar.shell && bar.shell.shellDir ? String(bar.shell.shellDir) : ""
    if (!dir)
      dir = String(Quickshell.shellDir || "")
    return dir + "/modules/battery/bin/battery"
  }

  property var snapshot: ({})
  property bool loaded: false
  property string serviceError: ""

  readonly property var batteries: snapshot.batteries || []
  readonly property var battery: batteries.length ? batteries[0] : null
  readonly property bool present: !!(battery && battery.present !== false && battery.status)
  readonly property int percent: battery ? Math.round(Number(battery.percent) || 0) : 0
  readonly property string status: battery ? String(battery.status || "Unknown") : ""
  readonly property bool acOnline: snapshot.ac === true
  readonly property bool chargingIcon: Model.showsCharging(status, acOnline)
  readonly property string profileLabel: Model.titleCase(snapshot.profile)

  readonly property string iconGlyph: {
    if (!loaded)
      return Model.outlineGlyph()
    if (!present)
      return Model.offGlyph()
    if (status === "Unknown")
      return Model.unknownGlyph()
    if (status === "Discharging" && percent < 20)
      return Model.alertGlyph()
    return Model.glyph(percent, chargingIcon)
  }
  readonly property bool iconMuted: loaded && !present
  readonly property bool iconError: loaded && present && status === "Discharging" && percent < 20
  readonly property string barTooltip: {
    if (!loaded)
      return "Battery"
    if (!present)
      return serviceError || "No battery"
    var pct = percent + "%"
    if (status === "Charging") {
      var untilFull = Model.formatDuration(battery.minutesToFull)
      return untilFull ? ("Charging, " + pct + ", " + untilFull + " to full") : ("Charging, " + pct)
    }
    if (status === "Discharging") {
      var left = Model.formatDuration(battery.minutesLeft)
      return left ? (pct + ", " + left + " left") : pct
    }
    if (status === "Full")
      return acOnline ? ("Full, " + pct) : (pct + ", full")
    if (status === "Not charging")
      return "Not charging, " + pct
    return pct
  }
  readonly property string heroTitle: present ? (percent + "%") : "Battery"
  readonly property string heroMeta: loaded && present ? status : (loaded ? "None" : "")

  function timeText(cell) {
    if (!cell)
      return ""
    var cellStatus = String(cell.status || "")
    if (cellStatus === "Charging") {
      var untilFull = Model.formatDuration(cell.minutesToFull)
      if (untilFull)
        return untilFull + " to full"
    }
    if (cellStatus === "Discharging") {
      var left = Model.formatDuration(cell.minutesLeft)
      if (left)
        return left + " left"
    }
    if (acOnline && (cellStatus === "Full" || cellStatus === "Not charging" || cellStatus === "Charging"))
      return "Plugged in"
    return ""
  }

  function limitText(cell) {
    var limit = Number(cell && cell.limit)
    if (!isFinite(limit) || limit <= 0 || limit >= 100)
      return ""
    return Math.round(limit) + "%"
  }

  function cycleText(cell) {
    var cycles = Number(cell && cell.cycles)
    if (!isFinite(cycles) || cycles <= 0)
      return ""
    return String(Math.round(cycles))
  }

  function refresh() {
    if (!script || proc.running)
      return
    proc.exec([script])
  }

  function applyPayload(text) {
    var raw = String(text || "").trim()
    if (!raw)
      return
    var line = raw.split("\n").pop()
    var payload
    try {
      payload = JSON.parse(line)
    } catch (error) {
      if (!loaded)
        serviceError = "Battery status unreadable"
      return
    }
    if (!payload || payload.ok === false) {
      if (!loaded)
        serviceError = String(payload && payload.error || "Battery status failed")
      return
    }
    serviceError = ""
    snapshot = payload
    loaded = true
  }

  Timer {
    interval: root.opened ? 4000 : 15000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  onOpenedChanged: {
    if (opened)
      refresh()
  }

  Process {
    id: proc
    stdout: StdioCollector {
      id: procOut
      waitForEnd: true
      onStreamFinished: root.applyPayload(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
    }
    onExited: function(code) {
      if (code !== 0 && !String(procOut.text || "").trim() && !root.loaded)
        root.serviceError = "Battery status failed"
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Theme.space(320))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Theme.space(420))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          spacing: Theme.space(12)

          PanelHero {
            width: parent.width
            title: root.heroTitle
            meta: root.heroMeta
            detail: root.profileLabel
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.present || !root.loaded ? 1 : 0.5

            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: root.iconGlyph
                color: root.iconError ? root.urgent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Theme.font.display
              }
            }
          }

          PanelSeparator {
            foreground: root.foreground
            visible: root.present || (root.loaded && !root.present)
          }

          Repeater {
            model: root.present ? root.batteries : []
            delegate: SectionFieldset {
              required property var modelData
              required property int index
              width: parent.width
              legend: root.batteries.length > 1
                ? (modelData.model || modelData.name || "Battery")
                : "Battery"

              DetailRow { label: "Time"; value: root.timeText(modelData) }
              DetailRow { label: "Power"; value: Model.formatWatts(modelData.powerW) }
              DetailRow { label: "Health"; value: Model.formatHealth(modelData.health) }
              DetailRow { label: "Capacity"; value: Model.formatWh(modelData.fullWh) }
              DetailRow { label: "Cycles"; value: root.cycleText(modelData) }
              DetailRow { label: "Limit"; value: root.limitText(modelData) }
              DetailRow { label: "Model"; value: String(modelData.model || "") }
            }
          }

          Text {
            visible: root.loaded && !root.present
            width: parent.width
            textFormat: Text.PlainText
            text: root.serviceError || "No battery"
            color: Qt.darker(root.foreground, 1.4)
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            wrapMode: Text.WordWrap
          }
        }
      }
    }
  }

  component DetailRow: Item {
    id: row
    property string label: ""
    property string value: ""
    visible: value !== ""
    implicitHeight: labelText.implicitHeight
    width: parent ? parent.width : implicitWidth

    Text {
      id: labelText
      width: Math.max(0, parent.width - valueText.width - Theme.space(12))
      textFormat: Text.PlainText
      text: row.label
      color: Qt.darker(root.foreground, 1.4)
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
      elide: Text.ElideRight
    }

    Text {
      id: valueText
      anchors.right: parent.right
      anchors.verticalCenter: labelText.verticalCenter
      width: Math.min(implicitWidth, parent.width * 0.62)
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: row.value
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
      font.bold: true
      elide: Text.ElideRight
    }
  }

  component SectionFieldset: Item {
    id: fieldset
    property string legend: ""
    default property alias contentData: fieldColumn.data

    implicitHeight: box.implicitHeight
    height: implicitHeight

    FieldsetBox {
      id: box
      anchors.fill: parent
      legend: fieldset.legend
      legendColor: Qt.darker(root.foreground, 1.4)
      borderColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.28)
      fontFamily: root.fontFamily
      paddingTop: Theme.space(14)
      paddingBottom: Theme.space(12)
      contentHeight: fieldColumn.implicitHeight

      Column {
        id: fieldColumn
        width: parent.width
        spacing: Theme.space(8)
      }
    }
  }
}
