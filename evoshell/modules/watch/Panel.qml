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
  property string openPath: ""
  property string playError: ""
  property string query: ""
  property var thumbMap: ({})
  property var thumbFailed: ({})
  property var thumbQueue: []
  property string thumbCurrent: ""

  readonly property bool iconError: !loading && !!(data && data.ok !== true)
  readonly property bool iconBusy: loading
  readonly property bool iconMuted: !loading && data && data.ok === true && (Number(data.tvCount) || 0) === 0 && (Number(data.filmCount) || 0) === 0
  readonly property string barTooltip: Model.barTooltip(data, loading)
  readonly property var shows: Model.filterShows(data, query)
  readonly property var films: Model.filterFilms(data, query)
  readonly property var currentFolder: Model.nodeByPath(data, openPath)
  readonly property var currentEntries: Model.filterEntries(currentFolder, query)
  readonly property string currentFolderName: currentFolder && openPath ? String(currentFolder.name || "") : ""
  readonly property int matchCount: {
    if (section === "films") return films.length
    if (openPath) return currentEntries.length
    return shows.length
  }
  readonly property string statusLine: Model.heroMeta(data, loading, section === "tv" && openPath ? "show" : section, currentFolderName, query, matchCount)
  readonly property int maxListRows: 10
  readonly property int maxListHeight: maxListRows * Theme.space(36) + (maxListRows - 1) * Theme.space(2)
  readonly property bool panelMode: root.detached

  function resetScroll() {
    panelFlick.contentY = 0
    listFlick.contentY = 0
  }

  function applyPayload(raw) {
    data = Model.parsePayload(raw)
    loading = false
    while (openPath && !Model.nodeByPath(data, openPath))
      openPath = Model.parentPath(openPath)
    queueVisibleThumbs()
  }

  function refresh() {
    if (!statusScript || listProc.running) return
    if (!data.ok) loading = true
    listProc.run(["bash", statusScript, "list"])
  }

  function playPath(path) {
    path = String(path || "")
    if (!path || !statusScript || playProc.running) return
    playError = ""
    playProc.command = ["bash", statusScript, "play", path]
    playProc.running = true
  }

  function playFolder(entry) {
    entry = resolvedEntry(entry)
    if (!entry || !statusScript || playProc.running) return
    playError = ""
    if (entry.virtual === true) {
      var paths = Model.filePaths(entry)
      if (!paths.length) return
      playProc.command = ["bash", statusScript, "play-list"].concat(paths)
      playProc.running = true
      return
    }
    var path = String(entry.path || "")
    if (!path || path.indexOf("..") !== -1) return
    playProc.command = ["bash", statusScript, "play-folder", path]
    playProc.running = true
  }

  function resolvedEntry(modelData) {
    if (!modelData) return null
    var name = String(modelData.name || "")
    var kind = String(modelData.kind || "")
    var folder = openPath ? currentFolder : { entries: data && data.tv ? data.tv : [] }
    var list = Model.entries(folder)
    var i
    for (i = 0; i < list.length; i++) {
      if (list[i] && String(list[i].name || "") === name && (!kind || String(list[i].kind || "") === kind))
        return list[i]
    }
    if (kind === "file" || modelData.path) {
      var files = Model.collectFiles(folder)
      for (i = 0; i < files.length; i++) {
        if (files[i] && String(files[i].name || "") === name)
          return files[i]
      }
    }
    return modelData
  }

  function openEntry(entry) {
    entry = resolvedEntry(entry)
    if (!entry) return
    if (entry.kind === "dir") {
      var name = String(entry.name || "")
      if (!name) return
      openPath = openPath ? (openPath + "/" + name) : name
      return
    }
    playPath(entry.path)
  }

  function setQuery(text) {
    query = String(text || "")
    resetScroll()
    queueVisibleThumbs()
  }

  function cachedThumbPath(path) {
    path = String(path || "")
    if (!path) return ""
    if (thumbMap[path]) return String(thumbMap[path])
    var films = Model.films(data)
    for (var i = 0; i < films.length; i++) {
      if (films[i] && String(films[i].path || "") === path && films[i].thumb)
        return String(films[i].thumb)
    }
    var files = []
    var shows = Model.shows(data)
    for (var s = 0; s < shows.length; s++)
      Model.collectFiles(shows[s], files)
    for (var e = 0; e < files.length; e++) {
      if (files[e] && String(files[e].path || "") === path && files[e].thumb)
        return String(files[e].thumb)
    }
    return ""
  }

  function thumbSource(path) {
    var cached = cachedThumbPath(path)
    return cached ? ("file://" + cached) : ""
  }

  function entryThumbPath(entry) {
    if (!entry) return ""
    if (entry.kind === "file") return String(entry.path || "")
    var episode = Model.firstEpisode(entry)
    return episode ? String(episode.path || "") : ""
  }

  function queueVisibleThumbs() {
    if (!root.opened || !statusScript || loading || !data || data.ok !== true) {
      thumbQueue = []
      return
    }
    var jobs = []
    var seen = ({})
    function add(path, size) {
      path = String(path || "")
      if (!path || seen[path] || cachedThumbPath(path) || thumbFailed[path] || path === thumbCurrent) return
      seen[path] = true
      jobs.push({ path: path, size: Number(size) || 0 })
    }
    if (section === "films") {
      for (var i = 0; i < films.length; i++)
        add(films[i] && films[i].path, films[i] && films[i].size)
    } else if (openPath) {
      for (var j = 0; j < currentEntries.length; j++) {
        var entry = currentEntries[j]
        if (!entry) continue
        var resolved = root.resolvedEntry(entry)
        if (resolved && resolved.kind === "file") add(resolved.path, resolved.size)
        else {
          var nested = Model.firstEpisode(resolved)
          if (nested) add(nested.path, nested.size)
        }
      }
    } else {
      for (var k = 0; k < shows.length; k++) {
        var show = root.resolvedEntry(shows[k])
        var episode = Model.firstEpisode(show)
        if (episode) add(episode.path, episode.size)
      }
    }
    thumbQueue = jobs
    pumpThumbs()
  }

  function pumpThumbs() {
    if (!root.opened || thumbProc.running || thumbQueue.length === 0) return
    var job = thumbQueue[0]
    var rest = thumbQueue.slice(1)
    thumbQueue = rest
    thumbCurrent = String(job.path || "")
    thumbProc.command = ["bash", statusScript, "thumb", thumbCurrent, String(job.size || 0)]
    thumbProc.running = true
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
    if (opened) {
      query = ""
      searchField.text = ""
      refresh()
      queueVisibleThumbs()
      Qt.callLater(function() {
        if (searchField.visible) searchField.forceActiveFocus()
        else keyCatcher.forceActiveFocus()
      })
    } else {
      thumbQueue = []
    }
  }

  onLoadingChanged: {
    if (opened && !loading && searchField.visible)
      Qt.callLater(function() { searchField.forceActiveFocus() })
  }

  onSectionChanged: {
    resetScroll()
    queueVisibleThumbs()
  }
  onOpenPathChanged: {
    resetScroll()
    queueVisibleThumbs()
  }

  JsonPollRunner {
    id: listProc
    active: false
    autoStart: false
    timeoutSec: 90
    maxStdoutBytes: 2097152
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

  Process {
    id: playProc
    stdout: StdioCollector { id: playOut }
    stderr: StdioCollector { id: playErr }
    onExited: function(exitCode) {
      var err = String(playErr.text || "").trim()
      if (exitCode === 0) {
        root.playError = ""
        root.close()
        return
      }
      root.playError = err || "Could not start playback"
    }
  }

  Process {
    id: thumbProc
    stdout: StdioCollector { id: thumbOut }
    stderr: StdioCollector { id: thumbErr }
    onExited: function(exitCode) {
      var path = root.thumbCurrent
      var raw = String(thumbOut.text || "").trim()
      root.thumbCurrent = ""
      if (path && exitCode === 0 && raw) {
        var next = Object.assign({}, root.thumbMap)
        next[path] = raw
        root.thumbMap = next
      } else if (path) {
        var failed = Object.assign({}, root.thumbFailed)
        failed[path] = true
        root.thumbFailed = failed
      }
      root.pumpThumbs()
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
    contentWidth: panel.fittedContentWidth(Theme.space(400))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Theme.space(640))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: searchField.activeFocus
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
        interactive: !root.panelMode && contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          spacing: Theme.space(10)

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
                    if (modelData.id !== "tv") root.openPath = ""
                    searchField.forceActiveFocus()
                  }
                }
              }
            }
          }

          TextField {
            id: searchField
            width: parent.width
            visible: !root.loading && root.data && root.data.ok === true
            placeholderText: root.section === "films" ? "Search films" : (root.openPath ? "Search folder" : "Search TV")
            foreground: root.foreground
            accent: root.accent
            font.family: root.fontFamily
            verticalPadding: Theme.space(6)
            onTextEdited: root.setQuery(text)
            Keys.onEscapePressed: function(event) {
              root.close()
              event.accepted = true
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

          Flickable {
            id: listFlick
            width: parent.width
            height: root.panelMode
              ? Math.max(0, panelFlick.height - y)
              : Math.min(listColumn.implicitHeight, root.maxListHeight)
            visible: !root.loading && root.data && root.data.ok === true
            contentWidth: width
            contentHeight: listColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            interactive: contentHeight > height
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            Column {
              id: listColumn
              width: listFlick.width
              spacing: 0

          Column {
            visible: root.section === "tv" && root.openPath === ""
            width: parent.width
            spacing: Theme.space(2)

            Text {
              visible: root.shows.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: root.query.trim() ? "No matching shows" : "No TV in Videos/TV"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Theme.font.body
            }

            Repeater {
              model: root.shows

              WatchRow {
                required property var modelData
                width: parent.width
                title: Model.displayName(modelData.name)
                detail: Model.folderDetail(root.resolvedEntry(modelData))
                thumbSource: root.thumbSource(root.entryThumbPath(root.resolvedEntry(modelData)))
                onClicked: root.openEntry(modelData)
                onRightClicked: root.playFolder(modelData)
              }
            }
          }

          Column {
            visible: root.section === "tv" && root.openPath !== ""
            width: parent.width
            spacing: Theme.space(2)

            WatchRow {
              width: parent.width
              title: "Back"
              detail: root.currentFolderName
              showThumb: false
              onClicked: root.openPath = Model.parentPath(root.openPath)
            }

            Text {
              visible: root.currentEntries.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: root.query.trim() ? "No matching items" : "Empty folder"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Theme.font.body
            }

            Repeater {
              model: root.currentEntries

              WatchRow {
                required property var modelData
                width: parent.width
                title: Model.displayName(modelData.name)
                detail: root.resolvedEntry(modelData) && root.resolvedEntry(modelData).kind === "dir" ? Model.folderDetail(root.resolvedEntry(modelData)) : ""
                thumbSource: root.thumbSource(root.entryThumbPath(root.resolvedEntry(modelData)))
                onClicked: root.openEntry(modelData)
                onRightClicked: {
                  var entry = root.resolvedEntry(modelData)
                  if (entry && entry.kind === "dir") root.playFolder(entry)
                }
              }
            }
          }

          Column {
            visible: root.section === "films"
            width: parent.width
            spacing: Theme.space(2)

            Text {
              visible: root.films.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: root.query.trim() ? "No matching films" : "No films in Videos/Films"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Theme.font.body
            }

            Repeater {
              model: root.films

              WatchRow {
                required property var modelData
                width: parent.width
                title: Model.displayName(modelData.name)
                thumbSource: root.thumbSource(modelData.path)
                onClicked: root.playPath(modelData.path)
              }
            }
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
    property string thumbSource: ""
    property bool showThumb: true
    signal clicked()
    signal rightClicked()

    height: Theme.space(36)

    Rectangle {
      id: thumbBox
      visible: row.showThumb
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: row.showThumb ? Theme.space(56) : 0
      height: Theme.space(32)
      radius: Theme.space(4)
      color: Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.18)
      clip: true

      Image {
        anchors.fill: parent
        source: row.thumbSource
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        visible: status === Image.Ready
      }
    }

    Text {
      anchors.left: row.showThumb ? thumbBox.right : parent.left
      anchors.leftMargin: row.showThumb ? Theme.space(8) : 0
      anchors.right: detailText.visible ? detailText.left : parent.right
      anchors.rightMargin: detailText.visible ? Theme.space(8) : 0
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
      visible: row.detail !== ""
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
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) row.rightClicked()
        else row.clicked()
      }
    }
  }
}
