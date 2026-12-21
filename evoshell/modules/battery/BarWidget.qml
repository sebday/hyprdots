import QtQuick
import qs.commons
import qs.ui
import "Model.js" as Model

PanelHost {
  id: root
  moduleName: "evo.battery"
  panelUrl: Qt.resolvedUrl("Panel.qml")
  anchor: button

  readonly property bool iconError: panel ? panel.iconError === true : false
  readonly property bool iconBusy: false
  readonly property bool iconMuted: panel ? panel.iconMuted === true : false
  readonly property string iconGlyph: panel ? panel.iconGlyph : Model.outlineGlyph()
  readonly property string tooltip: panel ? panel.barTooltip : "Battery"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  width: implicitWidth
  height: implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.iconGlyph
    active: root.iconError
    useActiveColor: root.iconError
    dimmed: root.iconMuted
    tooltipText: root.tooltip

    onPressed: function() {
      if (!root.bar)
        return
      root.togglePanel()
    }
  }
}
