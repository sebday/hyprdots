import QtQuick
import Quickshell
import qs.commons

Item {
  id: root
  visible: false

  property var shell: null
  property var manifest: null
  property bool flagsChanged: false
  property string lastError: ""
  property int siteCount: 0

  readonly property string webthemeScript: Util.localPath(Qt.resolvedUrl("bin/webtheme"))

  function setup() {
    if (!webthemeScript) return
    setupProc.run([webthemeScript, "setup"])
  }

  function assemble() {
    if (!webthemeScript) return
    setupProc.run([webthemeScript, "assemble"])
  }

  CommandRunner {
    id: setupProc
    onFinished: function(exitCode, stdoutText, stderrText) {
      var raw = String(stdoutText || "").trim()
      if (raw) {
        try {
          var parsed = JSON.parse(raw)
          root.flagsChanged = parsed.flagsChanged === true
          if (parsed.sites !== undefined) root.siteCount = Number(parsed.sites) || 0
          root.lastError = ""
        } catch (e) {
          root.lastError = "could not parse webtheme setup"
        }
      }
      var err = String(stderrText || "").trim()
      if (err) root.lastError = err
    }
  }

  // evo-theme swaps ~/.themes/current and then pushes the palette into Theme;
  // re-render the extension colors.css once the new colours land.
  function syncTheme() {
    if (!webthemeScript) return
    if (syncProc.running) {
      syncTimer.restart()
      return
    }
    syncProc.run([webthemeScript, "sync-theme"])
  }

  Timer {
    id: syncTimer
    interval: 800
    onTriggered: root.syncTheme()
  }

  Connections {
    target: Theme
    function onBackgroundChanged() { syncTimer.restart() }
    function onForegroundChanged() { syncTimer.restart() }
    function onAccentChanged() { syncTimer.restart() }
  }

  CommandRunner {
    id: syncProc
    onFinished: function(exitCode, stdoutText, stderrText) {
      var err = String(stderrText || "").trim()
      if (err) root.lastError = err.slice(0, 400)
    }
  }

  Component.onCompleted: syncTimer.restart()
}
