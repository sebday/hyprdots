import QtQuick
import qs.commons
import qs.ui
import "Model.js" as Model

PanelHost {
  id: root
  moduleName: "evo.cloudsync"
  panelUrl: Qt.resolvedUrl("Panel.qml")
  anchor: button

  function showFolder() {
    if (panel && panel.showFolder)
      panel.showFolder()
  }

  readonly property bool iconError: panel ? panel.iconError === true : false
  readonly property bool iconBusy: panel ? panel.iconBusy === true : false
  readonly property bool iconMuted: panel ? panel.iconMuted === true : false
  readonly property string tooltip: panel ? panel.barTooltip : "CloudSync"
  readonly property bool iconPulsing: root.iconBusy && !root.iconError

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  width: implicitWidth
  height: implicitHeight

  SequentialAnimation on opacity {
    running: root.iconPulsing
    loops: Animation.Infinite

    NumberAnimation {
      from: Theme.barIconPulseMin
      to: Theme.barIconPulseMax
      duration: Theme.barIconPulseDuration
      easing.type: Easing.InOutSine
    }

    NumberAnimation {
      from: Theme.barIconPulseMax
      to: Theme.barIconPulseMin
      duration: Theme.barIconPulseDuration
      easing.type: Easing.InOutSine
    }
  }

  onIconPulsingChanged: if (!iconPulsing) opacity = 1

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰋼"
    active: root.iconError
    useActiveColor: root.iconError
    dimmed: root.iconMuted && !root.iconError && !root.iconBusy
    tooltipText: Model.plain(root.tooltip)

    onPressed: function(b) {
      if (!root.bar) return
      if (b === Qt.MiddleButton) {
        root.showFolder()
        return
      }
      if (b === Qt.RightButton) {
        root.refresh()
        return
      }
      root.togglePanel()
    }
  }
}
