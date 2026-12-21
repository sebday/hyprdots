import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.webtheme"
  ipcTarget: "evo.webtheme"

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: Theme.foreground
  readonly property color urgent: bar ? bar.urgent : Theme.urgent
  readonly property color accent: Theme.accent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family
  readonly property string webthemeScript: Util.localPath(Qt.resolvedUrl("bin/webtheme"))

  property var sites: []
  property bool loading: false
  property bool saving: false
  property bool globalEnabled: true
  property string statusText: ""
  property real shownEnabled: 0

  readonly property var bundledSites: Model.bundledSites(sites)
  readonly property var mineSites: Model.mineSites(sites)
  readonly property int enabledSites: Model.enabledCount(sites)
  readonly property int bundledCount: bundledSites.length
  readonly property int mineCount: mineSites.length
  readonly property bool iconError: !!statusText && statusText.indexOf("webtheme:") === 0
  readonly property bool iconBusy: loading || saving
  readonly property bool iconMuted: !loading && (!globalEnabled || enabledSites === 0)
  readonly property string barTooltip: !globalEnabled
    ? "Paused"
    : (enabledSites + " site" + (enabledSites === 1 ? "" : "s") + " themed")
  readonly property string heroMeta: !globalEnabled ? "Paused" : "sites themed"

  Behavior on shownEnabled {
    enabled: !root.loading
    NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
  }

  function refresh() {
    if (!webthemeScript || listProc.running) return
    loading = true
    listProc.command = [webthemeScript, "list"]
    listProc.running = true
  }

  function toggleGlobal() {
    if (!webthemeScript || globalProc.running) return
    globalEnabled = !globalEnabled
    saving = true
    globalProc.command = [webthemeScript, "enabled", globalEnabled ? "true" : "false"]
    globalProc.running = true
  }

  function openFromHotkey() {
    root.controller.show()
    root.refresh()
  }

  function runSetup() {
    if (!webthemeScript || setupProc.running) return
    loading = true
    setupProc.command = [webthemeScript, "setup"]
    setupProc.running = true
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  Component.onCompleted: refresh()

  onOpenedChanged: {
    if (opened) {
      refresh()
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    }
  }

  Process {
    id: setupProc
    onStarted: { stdoutBuf = ""; stderrBuf = "" }
    property string stdoutBuf: ""
    property string stderrBuf: ""
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        setupProc.stdoutBuf += chunk
        if (setupProc.stdoutBuf.length > 262144) {
          setupProc.signal(15)
          setupProc.stdoutBuf = ""
        }
      }
    }
    stderr: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        setupProc.stderrBuf += chunk
        if (setupProc.stderrBuf.length > 4096) {
          setupProc.signal(15)
          setupProc.stderrBuf = ""
        }
      }
    }
    onExited: function(exitCode) {
      var err = String(stderrBuf || "").trim()
      if (err) root.statusText = Model.plain(err)
      root.loading = false
      root.refresh()
    }
  }

  Process {
    id: listProc
    onStarted: { stdoutBuf = ""; stderrBuf = "" }

    property string stdoutBuf: ""
    property string stderrBuf: ""
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        listProc.stdoutBuf += chunk
        if (listProc.stdoutBuf.length > 262144) {
          listProc.signal(15)
          listProc.stdoutBuf = ""
        }
      }
    }
    stderr: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        listProc.stderrBuf += chunk
        if (listProc.stderrBuf.length > 4096) {
          listProc.signal(15)
          listProc.stderrBuf = ""
        }
      }
    }
    onExited: function(exitCode) {
      var catalog = Model.parseCatalog(stdoutBuf)
        root.sites = catalog.sites
        root.globalEnabled = catalog.enabled !== false
        root.shownEnabled = catalog.enabled === false ? 0 : Model.enabledCount(catalog.sites)
        root.loading = false
      var err = String(stderrBuf || "").trim()
        if (err) root.statusText = err
        root.loading = false
      root.loading = false
    }
  }

  Process {
    id: globalProc
    onStarted: { stdoutBuf = ""; stderrBuf = "" }

    property string stdoutBuf: ""
    property string stderrBuf: ""
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        globalProc.stdoutBuf += chunk
        if (globalProc.stdoutBuf.length > 262144) {
          globalProc.signal(15)
          globalProc.stdoutBuf = ""
        }
      }
    }
    stderr: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        globalProc.stderrBuf += chunk
        if (globalProc.stderrBuf.length > 4096) {
          globalProc.signal(15)
          globalProc.stderrBuf = ""
        }
      }
    }
    onExited: function(exitCode) {
      root.saving = false
        root.statusText = ""
        root.refresh()
      var err = String(stderrBuf || "").trim()
        if (err) root.statusText = err
        root.saving = false
        root.refresh()
      root.saving = false
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Theme.space(420))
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
        interactive: !root.detached && contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

      Column {
        id: column
        width: panelFlick.width
        spacing: Theme.space(12)

        PanelHero {
          id: hero
          width: parent.width
          title: "Webtheme"
          meta: root.loading ? "Loading…" : root.heroMeta
          detail: root.statusText
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconOpacity: root.globalEnabled ? 1.0 : 0.5

          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: "󰸌"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Theme.font.display
            }
          }

          trailingControl: Component {
            CountBadge {
              loading: root.loading
              value: root.shownEnabled
              fillColor: root.globalEnabled ? root.accent : root.dim
              fontFamily: root.fontFamily
            }
          }
        }

        Row {
          visible: !root.loading
          width: parent.width
          spacing: Theme.space(16)

          StatTile {
            width: (parent.width - parent.spacing * 3) / 4
            animatedValue: root.enabledSites
            label: "enabled"
            valueColor: root.globalEnabled ? root.accent : root.dim
          }

          StatTile {
            width: (parent.width - parent.spacing * 3) / 4
            animatedValue: root.bundledCount
            label: "bundled"
          }

          StatTile {
            width: (parent.width - parent.spacing * 3) / 4
            animatedValue: root.mineCount
            label: "mine"
          }

          StatTile {
            width: (parent.width - parent.spacing * 3) / 4
            animatedValue: root.sites.length
            label: "total"
          }
        }

        Toggle {
          width: parent.width
          visible: !root.loading
          label: "Theming"
          description: root.globalEnabled ? "Pause all site CSS" : "Theming is paused"
          checked: root.globalEnabled
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          onClicked: root.toggleGlobal()
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: !root.loading
          text: "Manage sites from the Brave or Chromium toolbar extension."
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Theme.font.bodySmall
          wrapMode: Text.WordWrap
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: !root.loading
          text: "Install browser integration"
          color: root.accent
          font.family: root.fontFamily
          font.pixelSize: Theme.font.bodySmall
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.runSetup()
          }
        }
      }
      }
    }
  }

  component CountBadge: Rectangle {
    id: badge
    property bool loading: false
    property real value: 0
    property color fillColor: Theme.accent
    property string fontFamily: Theme.font.family

    readonly property int rounded: Math.round(value)

    implicitWidth: countText.implicitWidth + Theme.spacing.lg * 2
    implicitHeight: countText.implicitHeight + Theme.spacing.sm * 2
    radius: implicitHeight / 2
    color: Qt.rgba(fillColor.r, fillColor.g, fillColor.b, 0.14)

    Text {
      textFormat: Text.PlainText
      id: countText
      anchors.centerIn: parent
      text: parent.loading ? "…" : String(parent.rounded)
      color: parent.fillColor
      font.family: parent.fontFamily
      font.pixelSize: Theme.font.displayLarge
      font.bold: true
    }
  }
}
