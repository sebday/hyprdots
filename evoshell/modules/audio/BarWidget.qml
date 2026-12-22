import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs.commons
import qs.ui

Item {
  id: root

  property var bar: null
  property var barPanel: null
  property var shell: null
  property var settings: ({})

  readonly property string moduleName: "evo.sys.media.audio"
  readonly property PwNode sink: Pipewire.defaultAudioSink
  readonly property bool ready: sink !== null && sink.ready && sink.audio !== null
  readonly property real level: ready ? sink.audio.volume : 0
  readonly property bool muted: ready ? sink.audio.muted : false
  readonly property int percent: muted ? 0 : Math.round(level * 100)
  readonly property string glyph: {
    if (!ready) return "󰕾"
    if (muted) return "󰝟"
    return SystemVolume.icon(percent, false)
  }
  readonly property string tooltip: !ready
    ? "Volume"
    : (muted ? "Muted (click to unmute, scroll to adjust)" : ("Volume " + percent + "% (click to mute, scroll to adjust)"))

  PwObjectTracker {
    objects: root.sink ? [root.sink] : []
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  width: implicitWidth
  height: implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.glyph
    dimmed: root.muted
    tooltipText: root.tooltip

    onPressed: function() {
      var svc = root.shell && typeof root.shell.serviceFor === "function"
        ? root.shell.serviceFor("evo.sys.media.audio")
        : null
      if (svc && typeof svc.toggleMute === "function")
        svc.toggleMute()
    }
  }

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    onWheel: function(wheel) {
      var svc = root.shell && typeof root.shell.serviceFor === "function"
        ? root.shell.serviceFor("evo.sys.media.audio")
        : null
      if (!svc)
        return
      if (wheel.angleDelta.y > 0 && typeof svc.stepUp === "function")
        svc.stepUp()
      else if (wheel.angleDelta.y < 0 && typeof svc.stepDown === "function")
        svc.stepDown()
    }
  }
}
