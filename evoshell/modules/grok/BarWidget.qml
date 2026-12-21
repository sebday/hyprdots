import QtQuick
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model

PanelHost {
  id: root
  moduleName: "evo.grok"
  panelUrl: Qt.resolvedUrl("Panel.qml")
  anchor: button
  forceRefresh: true

  function openDashboard() {
    if (panel && panel.openDashboard) {
      panel.openDashboard()
      return
    }
    Quickshell.execDetached(["brave", "--new-window", "https://grok.com/dashboard/billing"])
  }

  readonly property bool iconError: panel ? panel.iconError === true : false
  readonly property bool iconBusy: panel ? panel.iconBusy === true : false
  readonly property bool iconMuted: panel ? panel.iconMuted === true : false
  readonly property string tooltip: panel ? panel.barTooltip : "Grok usage"
  readonly property string valueText: panel ? panel.barValue : ""
  readonly property color themeGreen: Theme.green
  readonly property color themeBlue: Theme.blue
  readonly property color themeOrange: Theme.orange
  readonly property color themeRed: Theme.red
  readonly property real openPanelIndicatorWidth: button.usageWidth

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  width: implicitWidth
  height: implicitHeight

  IpcHandler {
    enabled: root.ownsIpc
    target: "evo.grok"

    function refresh(): void { root.refresh() }
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.togglePanel() }
    function detach(): void { root.detachPanel() }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.valueText
    labelVisible: false
    hasVisualContent: true
    fixedWidth: Theme.bar.iconSlot
    active: root.iconError
    useActiveColor: root.iconError
    dimmed: root.iconMuted && !root.iconError
    tooltipText: Model.plain(root.tooltip)
    opacity: root.iconBusy && !root.iconError ? iconPulse.pulseOpacity : 1
    readonly property real usageWidth: contentRow.implicitWidth

    BarIconPulse {
      id: iconPulse
      running: root.iconBusy && !root.iconError
    }

    UsageCircle {
      id: contentRow
      anchors.centerIn: parent
      fontFamily: button.fontFamily
      color: button.foreground
    }

    onPressed: function(b) {
      if (!root.bar) return
      if (b === Qt.MiddleButton) root.openDashboard()
      else if (b === Qt.RightButton) root.refresh()
      else root.togglePanel()
    }
  }

  component UsageCircle: Item {
    id: circle

    property color color: Theme.foreground
    property string fontFamily: Theme.font.family
    readonly property int glyphBox: Theme.bar.iconCanvas

    width: glyphBox
    height: glyphBox
    implicitWidth: glyphBox
    implicitHeight: glyphBox

    OpticalGlyph {
      anchors.fill: parent
      text: "󱚣"
      fontFamily: circle.fontFamily
      fontSize: Theme.bar.iconFont
      color: circle.color
    }
  }
}
