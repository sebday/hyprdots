import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.watch"
  ipcTarget: "evo.watch"
  manageIpc: !!root.hostWidget && root.hostWidget.ownsIpc

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: bar && bar.barForeground ? bar.barForeground : Theme.foreground
  readonly property color urgent: bar ? bar.urgent : Theme.urgent
  readonly property color accent: Theme.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family

  readonly property string statusScript: Util.localPath(Qt.resolvedUrl("bin/watch-status"))
  readonly property int pollMs: 15000
  readonly property int closedPollMs: 60000

  property bool loading: true
  property var data: Model.emptyData()
  property string section: "tv"
  property string openShow: ""
  property string playError: ""

  readonly property bool iconError: !loading && !!(data && data.ok !== true)
  readonly property bool iconBusy: loading
  readonly property bool iconMuted: !loading && data && data.ok === true && (Number(data.tvCount) || 0) === 0 && (Number(data.filmCount) || 0) === 0
  readonly property string barTooltip: Model.barTooltip(data, loading)
  readonly property string statusLine: Model.heroMeta(data, loading, section === "tv" && openShow ? "show" : section, openShow)
  readonly property var shows: Model.shows(data)
  readonly property var films: Model.films(data)
  readonly property var currentShow: Model.showByName(data, openShow)
  readonly property var currentEpisodes: Model.episodes(currentShow)

  function applyPayload(raw) {
    data = Model.parsePayload(raw)
    loading = false
    if (openShow && !Model.showByName(data, openShow))
      openShow = ""
  }

  function refresh() {
    if (!statusScript || listProc.running) return
    if (!data.ok) loading = true
    listProc.run(["bash", statusScript, "list"])
  }

  function playPath(path) {
    path = String(path || "")
    if (!path || !statusScript) return
    playError = ""
    Quickshell.execDetached(["bash", statusScript, "play", path])
  }

  function openFromHotkey() {
    root.controller.show()
    root.refresh()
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
    if (opened)
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  JsonPollRunner {
    id: listProc
    active: false
    autoStart: false
    timeoutSec: 90
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        root.loading = false
        root.data = Model.emptyData("Could not load library")
        return
      }
      root.applyPayload(raw)
    }
  }

  PollTimer {
    open: root.opened
    closedMs: root.closedPollMs
    openMs: root.pollMs
    onPoll: root.refresh()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Theme.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Theme.space(640))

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
            id: hero
            width: parent.width
            title: "Watch"
            meta: root.statusLine
            foreground: root.foreground
            fontFamily: root.fontFamily

            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: "󰿎"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Theme.font.display
                opacity: 0.92
              }
            }
          }

          Row {
            width: parent.width
            spacing: Theme.space(8)

            Repeater {
              model: [
                { id: "tv", label: "TV" },
                { id: "films", label: "Films" }
              ]

              Rectangle {
                required property var modelData
                width: (column.width - Theme.space(8)) / 2
                height: Theme.space(28)
                radius: Theme.space(6)
                color: root.section === modelData.id ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : "transparent"
                border.width: 1
                border.color: root.section === modelData.id ? root.accent : Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.7)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: root.section === modelData.id ? root.accent : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Theme.font.body
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.section = modelData.id
                    if (modelData.id !== "tv") root.openShow = ""
                  }
                }
              }
            }
          }

          Text {
            visible: root.loading
            width: parent.width
            textFormat: Text.PlainText
            text: "Loading library…"
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
          }

          Text {
            visible: !root.loading && root.data && root.data.ok !== true
            width: parent.width
            textFormat: Text.PlainText
            text: root.data && root.data.error ? String(root.data.error) : "Could not load library"
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            wrapMode: Text.WordWrap
          }

          Text {
            visible: root.playError !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: root.playError
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Theme.font.caption
            wrapMode: Text.WordWrap
          }

          Column {
            visible: !root.loading && root.data && root.data.ok === true && root.section === "tv" && root.openShow === ""
            width: parent.width
            spacing: Theme.space(4)

            Text {
              visible: root.shows.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: "No TV in Videos/TV"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Theme.font.body
            }

            Repeater {
              model: root.shows

              WatchRow {
                required property var modelData
                width: parent.width
                title: String(modelData.name || "")
                detail: (Array.isArray(modelData.episodes) ? modelData.episodes.length : 0) + " episodes"
                onClicked: root.openShow = String(modelData.name || "")
              }
            }
          }

          Column {
            visible: !root.loading && root.data && root.data.ok === true && root.section === "tv" && root.openShow !== ""
            width: parent.width
            spacing: Theme.space(4)

            WatchRow {
              width: parent.width
              title: "Back"
              detail: root.openShow
              onClicked: root.openShow = ""
            }

            Text {
              visible: root.currentEpisodes.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: "No episodes"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Theme.font.body
            }

            Repeater {
              model: root.currentEpisodes

              WatchRow {
                required property var modelData
                width: parent.width
                title: String(modelData.name || "")
                detail: "Play"
                onClicked: root.playPath(modelData.path)
              }
            }
          }

          Column {
            visible: !root.loading && root.data && root.data.ok === true && root.section === "films"
            width: parent.width
            spacing: Theme.space(4)

            Text {
              visible: root.films.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: "No films in Videos/Films"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Theme.font.body
            }

            Repeater {
              model: root.films

              WatchRow {
                required property var modelData
                width: parent.width
                title: String(modelData.name || "")
                detail: "Play"
                onClicked: root.playPath(modelData.path)
              }
            }
          }
        }
      }
    }
  }

  component WatchRow: Item {
    id: row
    property string title: ""
    property string detail: ""
    signal clicked()

    height: Theme.space(28)

    Text {
      anchors.left: parent.left
      anchors.right: detailText.left
      anchors.rightMargin: Theme.space(8)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.title
      color: rowMouse.containsMouse ? root.accent : root.foreground
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
      elide: Text.ElideRight
    }

    Text {
      id: detailText
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.detail
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Theme.font.caption
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.clicked()
    }
  }
}
