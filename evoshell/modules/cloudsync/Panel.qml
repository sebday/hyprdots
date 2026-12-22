import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.commons
import qs.ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "evo.cloudsync"
  ipcTarget: "evo.cloudsync"
  manageIpc: !!root.hostWidget && root.hostWidget.ownsIpc

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property color foreground: bar && bar.barForeground ? bar.barForeground : Theme.foreground
  readonly property color urgent: bar ? bar.urgent : Theme.urgent
  readonly property color accent: Theme.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Theme.font.family

  readonly property string statusScript: Util.localPath(Qt.resolvedUrl("bin/cloudsync-status"))
  readonly property string toggleHint: root.data && root.data.paused ? "Resume syncing" : "Pause syncing"
  readonly property int pollMs: 2000
  readonly property int closedPollMs: (data && (data.status === "syncing" || (Array.isArray(data.files) && data.files.length > 0)))
    ? 4000 : 15000

  property bool loading: true
  property var data: Model.emptyData()
  property real shownSynced: 0
  property real shownSyncing: 0
  property string settingsPair: ""
  property var folderRows: []
  property string folderError: ""
  property bool foldersLoading: false
  property bool editingRoot: false
  property string editingFolder: ""
  property string pathDraft: ""
  property string addName: ""
  property string addLocal: ""
  property string addError: ""
  property bool addingAccount: false
  property bool addingOpen: false

  Behavior on shownSynced {
    NumberAnimation { duration: 450; easing.type: Easing.OutCubic }
  }

  Behavior on shownSyncing {
    NumberAnimation { duration: 450; easing.type: Easing.OutCubic }
  }

  readonly property bool iconActive: Model.iconActive(data, loading)
  readonly property bool warningState: Model.hasWarning(data)
  readonly property bool iconError: warningState || !!(data && data.error)
  readonly property bool iconBusy: iconActive
  readonly property bool iconMuted: !loading && !iconActive && ((data && data.paused) || Model.isUnavailable(data) || !!(data && data.needsSetup))
  readonly property string barTooltip: Model.barTooltip(data, loading)
  readonly property string statusLine: Model.heroMeta(data, loading)
  readonly property color statusLineColor: Model.statusLineColor(data, loading, accent, urgent, foreground)
  readonly property real syncedBytes: Math.max(0, Number(data && data.syncedBytes) || 0)
  readonly property var displayAccounts: Array.isArray(data && data.accounts) ? data.accounts : []
  readonly property var displayErrors: Array.isArray(data && data.errors) ? data.errors : []
  readonly property var displayFiles: Array.isArray(data && data.files) ? data.files : []

  function applyPayload(raw) {
    var parsed = Model.parsePayload(raw)
    data = parsed
    loading = false
    syncAnimatedStats()
  }

  function syncAnimatedStats() {
    var current = data && typeof data === "object" ? data : Model.emptyData()
    shownSynced = Number(current.syncedFiles) || 0
    shownSyncing = current.paused === true || !Array.isArray(current.files) ? 0 : current.files.length
  }

  function refresh() {
    if (!statusScript || statusProc.running) return
    if (!data.ok && displayAccounts.length === 0) loading = true
    statusProc.run(["bash", statusScript, "popup"])
  }

  function runAction(subcmd, extra) {
    if (actionProc.running) return
    var cmd = ["bash", statusScript, subcmd]
    if (extra) cmd.push(extra)
    actionProc.command = cmd
    actionProc.running = true
  }

  function togglePaused() {
    if (actionProc.running) return
    var current = data && typeof data === "object" ? data : Model.emptyData()
    var wasPaused = current.paused === true
    data = {
      ok: current.ok,
      error: current.error,
      status: current.status,
      paused: !wasPaused,
      accounts: Array.isArray(current.accounts) ? current.accounts : [],
      files: [],
      errors: Array.isArray(current.errors) ? current.errors : [],
      recent: Array.isArray(current.recent) ? current.recent : [],
      syncedFiles: Number(current.syncedFiles) || 0,
      syncedBytes: Number(current.syncedBytes) || 0,
      needsSetup: current.needsSetup === true,
      daemon: current.daemon === true
    }
    syncAnimatedStats()
    root.runAction(wasPaused ? "resume" : "pause")
  }

  function showFolder() {
    openAccount("")
  }

  function openAccount(pairId) {
    if (!statusScript) return
    if (pairId)
      Quickshell.execDetached(["bash", statusScript, "open", String(pairId)])
    else
      Quickshell.execDetached(["bash", statusScript, "open"])
  }

  function openDrive(email) {
    var address = String(email || "").trim()
    if (address === "") return
    var url = "https://drive.google.com/drive/my-drive?authuser=" + encodeURIComponent(address)
    Quickshell.execDetached(["xdg-open", url])
  }

  function toggleAccountPaused(pairId, paused) {
    if (!pairId) return
    root.runAction(paused ? "resume" : "pause", String(pairId))
  }

  function connectAccount(pairId) {
    if (!pairId) return
    Quickshell.execDetached(["bash", statusScript, "connect", String(pairId)])
  }

  function openAddAccount() {
    addingOpen = true
    addError = ""
    Qt.callLater(function() {
      if (addNameField.visible) addNameField.forceActiveFocus()
    })
  }

  function closeAddAccount() {
    addingOpen = false
    addName = ""
    addLocal = ""
    addError = ""
    if (root.opened)
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function toggleAddAccount() {
    if (addingOpen) closeAddAccount()
    else openAddAccount()
  }

  function addAccount() {
    if (!statusScript || addProc.running) return
    var name = String(addName || "").trim()
    var local = String(addLocal || "").trim()
    if (!name) {
      addError = "Enter an account name"
      return
    }
    addError = ""
    addingAccount = true
    var cmd = ["bash", statusScript, "add", name]
    if (local) cmd.push(local)
    addProc.command = cmd
    addProc.running = true
  }

  function addedPairId(raw) {
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = String(lines[i] || "").trim()
      if (line.indexOf("added ") === 0)
        return line.substring(6).trim()
    }
    return ""
  }

  function toggleSettings(pairId) {
    pairId = String(pairId || "")
    if (!pairId) return
    if (settingsPair === pairId) {
      settingsPair = ""
      folderRows = []
      folderError = ""
      editingRoot = false
      editingFolder = ""
      pathDraft = ""
      return
    }
    settingsPair = pairId
    folderRows = []
    folderError = ""
    editingRoot = false
    editingFolder = ""
    pathDraft = ""
    loadFolders()
  }

  function loadFolders() {
    if (!settingsPair || foldersProc.running) return
    foldersLoading = true
    foldersProc.command = ["bash", statusScript, "folders", settingsPair]
    foldersProc.running = true
  }

  function setFolderIncluded(folder, included) {
    if (!settingsPair || !folder || folderProc.running) return
    folderError = ""
    folderProc.command = ["bash", statusScript, "set-folder", settingsPair, String(folder), included ? "include" : "exclude"]
    folderProc.running = true
  }

  function beginRootPath(path) {
    editingRoot = true
    editingFolder = ""
    pathDraft = String(path || "")
    Qt.callLater(function() {
      if (folderPathField.visible) folderPathField.forceActiveFocus()
    })
  }

  function saveRootPath() {
    if (!settingsPair || !editingRoot || folderProc.running) return
    var dest = String(pathDraft || "").trim()
    if (!dest) return
    folderProc.command = ["bash", statusScript, "set-root", settingsPair, dest]
    folderProc.running = true
  }

  function beginFolderPath(folder, path) {
    editingRoot = false
    editingFolder = String(folder || "")
    pathDraft = String(path || "")
    Qt.callLater(function() {
      if (folderPathField.visible) folderPathField.forceActiveFocus()
    })
  }

  function saveFolderPath() {
    if (!settingsPair || !editingFolder || folderProc.running) return
    var dest = String(pathDraft || "").trim()
    if (!dest) return
    folderProc.command = ["bash", statusScript, "set-folder", settingsPair, editingFolder, "path", dest]
    folderProc.running = true
  }

  function moveFolderToRoot(folder) {
    if (!settingsPair || !folder || folderProc.running) return
    editingRoot = false
    editingFolder = ""
    pathDraft = ""
    folderProc.command = ["bash", statusScript, "set-folder", settingsPair, String(folder), "path", "default"]
    folderProc.running = true
  }

  function applyFolders(raw) {
    foldersLoading = false
    var text = String(raw || "").trim()
    if (!text) {
      folderError = "Could not load folders"
      return
    }
    try {
      var json = JSON.parse(text)
      folderRows = Array.isArray(json.folders) ? json.folders : []
      folderError = json.ok === true ? "" : String(json.error || "Could not load folders")
    } catch (e) {
      folderError = "Could not load folders"
    }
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
    else
      root.closeAddAccount()
  }

  JsonPollRunner {
    id: statusProc
    active: false
    autoStart: false
    timeoutSec: 60
    onExited: function(exitCode, stdoutText) {
      var raw = String(stdoutText || "").trim()
      if (!raw) {
        root.loading = false
        root.data = Model.emptyData("CloudSync returned no status")
        return
      }
      root.applyPayload(raw)
    }
  }

  Process {
    id: actionProc
    onExited: root.refresh()
  }

  Process {
    id: addProc
    stdout: StdioCollector { id: addOut }
    stderr: StdioCollector { id: addErr }
    onExited: function(exitCode) {
      root.addingAccount = false
      if (exitCode !== 0) {
        var err = String(addErr.text || addOut.text || "").trim()
        root.addError = err || "Could not add account"
        return
      }
      var pairId = root.addedPairId(addOut.text)
      root.closeAddAccount()
      root.refresh()
      if (pairId)
        root.connectAccount(pairId)
    }
  }

  Process {
    id: foldersProc
    stdout: StdioCollector { id: foldersOut }
    stderr: StdioCollector { id: foldersErr }
    onExited: function(exitCode) {
      var raw = String(foldersOut.text || "").trim()
      if (!raw) {
        root.foldersLoading = false
        root.folderError = exitCode !== 0
          ? String(foldersErr.text || "Could not load folders").trim()
          : "Could not load folders"
        return
      }
      root.applyFolders(raw)
    }
  }

  Process {
    id: folderProc
    stdout: StdioCollector { id: folderOut }
    stderr: StdioCollector { id: folderErr }
    onExited: function(exitCode) {
      var raw = String(folderOut.text || "").trim()
      if (exitCode !== 0) {
        var err = String(folderErr.text || "").trim()
        root.foldersLoading = false
        root.folderError = err || "Could not save folder"
        root.refresh()
        return
      }
      root.applyFolders(raw)
      if (root.folderError === "") {
        root.editingRoot = false
        root.editingFolder = ""
        root.pathDraft = ""
      }
      root.refresh()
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
      blocked: folderPathField.activeFocus || addNameField.activeFocus || addLocalField.activeFocus
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: root.detached ? Math.max(height, column.implicitHeight) : column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          height: root.detached ? Math.max(implicitHeight, panelFlick.height) : implicitHeight
          spacing: Theme.space(12)

          PanelHero {
            id: hero
            width: parent.width
            title: "CloudSync"
            meta: root.statusLine
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: !root.data.paused ? (root.iconActive ? 1 : 0.7) : 0.5

            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: "󰋼"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Theme.font.display
                opacity: 0.92
              }
            }

            trailingControl: Component {
              Row {
                spacing: Theme.space(8)

                MouseArea {
                  id: addAccountButton
                  width: Theme.space(28)
                  height: Theme.space(28)
                  anchors.verticalCenter: parent.verticalCenter
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.toggleAddAccount()

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "+"
                    color: addAccountButton.containsMouse || root.addingOpen ? root.accent : root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.title
                    font.bold: true
                  }

                  PanelToolTip {
                    visible: addAccountButton.containsMouse
                    text: root.addingOpen ? "Close" : "Add account"
                    fontFamily: hero.fontFamily
                  }
                }

                ToggleSwitch {
                  id: pauseSwitch
                  anchors.verticalCenter: parent.verticalCenter
                  checked: !root.data.paused
                  busy: actionProc.running
                  foreground: hero.foreground
                  onColor: Theme.green
                  onToggled: root.togglePaused()

                  PanelToolTip {
                    visible: pauseSwitch.containsMouse
                    text: root.toggleHint
                    fontFamily: hero.fontFamily
                  }
                }
              }
            }
          }

          Row {
            visible: !root.loading && root.data.ok === true
            width: parent.width
            spacing: Theme.space(16)

            StatTile {
              width: (parent.width - parent.spacing * 2) / 3
              value: Model.formatCount(root.shownSynced)
              label: "synced"
            }

            Item {
              id: syncingTile
              width: (parent.width - parent.spacing * 2) / 3
              implicitHeight: syncingStat.implicitHeight
              height: implicitHeight

              StatTile {
                id: syncingStat
                anchors.fill: parent
                value: Model.formatCount(root.shownSyncing)
                label: "syncing"
                valueColor: root.shownSyncing > 0 ? root.accent : root.foreground
              }

              Text {
                id: syncingLegendMetrics
                visible: false
                text: "syncing"
                font.family: root.fontFamily
                font.pixelSize: Theme.font.caption
                font.bold: true
              }

              Canvas {
                id: syncingChase
                anchors.fill: parent
                visible: root.iconBusy
                antialiasing: true
                property real phase: 0

                NumberAnimation on phase {
                  running: syncingChase.visible && root.opened
                  loops: Animation.Infinite
                  from: 0
                  to: 1
                  duration: 3200
                  easing.type: Easing.Linear
                }

                onPhaseChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onVisibleChanged: if (visible) requestPaint()

                onPaint: {
                  var ctx = getContext("2d")
                  if (ctx.reset) ctx.reset()
                  ctx.clearRect(0, 0, width, height)

                  var lw = 2
                  var legendOffset = Math.max(1, syncingLegendMetrics.implicitHeight) / 2
                  var radius = Math.min(Theme.fieldsetCornerRadius, Math.max(0, (Math.min(width, height - legendOffset) - lw) / 2))
                  var left = lw / 2
                  var top = legendOffset + lw / 2
                  var boxW = Math.max(0, width - lw)
                  var boxH = Math.max(0, height - legendOffset - lw)
                  if (boxW < 4 || boxH < 4) return

                  var right = left + boxW
                  var bottom = top + boxH
                  var sweep = Math.PI / 2
                  var straightW = Math.max(0, boxW - 2 * radius)
                  var straightH = Math.max(0, boxH - 2 * radius)
                  var perimeter = straightW * 2 + straightH * 2 + sweep * radius * 4
                  var dash = Math.max(18, perimeter * 0.22)

                  ctx.lineWidth = lw
                  ctx.lineJoin = "round"
                  ctx.lineCap = "round"
                  ctx.strokeStyle = root.accent
                  if (ctx.setLineDash)
                    ctx.setLineDash([dash, Math.max(1, perimeter - dash)])
                  ctx.lineDashOffset = -phase * perimeter

                  ctx.beginPath()
                  ctx.moveTo(left + radius, top)
                  ctx.lineTo(right - radius, top)
                  if (radius > 0) ctx.arc(right - radius, top + radius, radius, -sweep, 0)
                  ctx.lineTo(right, bottom - radius)
                  if (radius > 0) ctx.arc(right - radius, bottom - radius, radius, 0, sweep)
                  ctx.lineTo(left + radius, bottom)
                  if (radius > 0) ctx.arc(left + radius, bottom - radius, radius, sweep, Math.PI)
                  ctx.lineTo(left, top + radius)
                  if (radius > 0) ctx.arc(left + radius, top + radius, radius, Math.PI, Math.PI + sweep)
                  ctx.closePath()
                  ctx.stroke()
                }

                Connections {
                  target: root
                  function onAccentChanged() { syncingChase.requestPaint() }
                }
              }

              Item {
                visible: root.iconBusy
                x: Theme.space(14)
                y: 0
                width: Math.min(syncingLegendMetrics.implicitWidth + Theme.space(8), Math.max(Theme.space(24), syncingTile.width - Theme.space(14) - Theme.space(6)))
                height: Math.max(1, syncingLegendMetrics.implicitHeight)

                Rectangle {
                  anchors.fill: parent
                  color: Theme.popups.background
                }

                Text {
                  x: Theme.space(4)
                  width: Math.max(1, parent.width - Theme.space(8))
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "syncing"
                  color: Qt.darker(Theme.foreground, 1.55)
                  font.family: Theme.font.family
                  font.pixelSize: Theme.font.caption
                  font.bold: true
                  elide: Text.ElideRight
                }
              }
            }

            StatTile {
              width: (parent.width - parent.spacing * 2) / 3
              value: Model.formatBytes(root.syncedBytes)
              label: "size"
            }
          }

          Item {
            id: accountsBox
            visible: true
            width: parent.width
            implicitHeight: accountsFrame.height + (accountsLegend.visible ? accountsLegend.height / 2 : 0)

            Rectangle {
              id: accountsFrame
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.topMargin: accountsLegend.visible ? accountsLegend.height / 2 : 0
              height: accountsColumn.implicitHeight + Theme.space(32)
              color: "transparent"
              radius: Theme.space(8)
              border.width: 1
              border.color: Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.9)
              antialiasing: true
            }

            Item {
              id: accountsLegend
              x: Theme.space(14)
              y: 0
              width: accountsLegendText.implicitWidth + Theme.space(8)
              height: Math.max(1, accountsLegendText.implicitHeight)
              visible: accountsBox.visible

              Rectangle {
                anchors.fill: parent
                color: Theme.popups.background
              }

              Text {
                id: accountsLegendText
                x: Theme.space(4)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "accounts"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Theme.font.caption
                font.bold: true
              }
            }

            Column {
              id: accountsColumn
              anchors.left: accountsFrame.left
              anchors.right: accountsFrame.right
              anchors.top: accountsFrame.top
              anchors.topMargin: Theme.space(16)
              anchors.leftMargin: Theme.space(12)
              anchors.rightMargin: Theme.space(12)
              spacing: Theme.space(8)

              Text {
                visible: root.displayAccounts.length === 0
                width: parent.width
                textFormat: Text.PlainText
                text: "Click + to add a Google Drive account."
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Theme.font.caption
                wrapMode: Text.WordWrap
              }

              Repeater {
                model: root.displayAccounts

                Column {
                  required property var modelData
                  width: accountsColumn.width
                  spacing: Theme.space(6)

                  AccountRow {
                    width: parent.width
                    account: modelData
                  }

                  Item {
                    visible: root.settingsPair === String(modelData.id || "") && String(modelData.local || "") !== ""
                    width: parent.width
                    height: Theme.space(22)

                    Text {
                      anchors.left: parent.left
                      anchors.right: rootMoveBtn.left
                      anchors.rightMargin: Theme.space(8)
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: String(modelData.local || "")
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Theme.font.caption
                      elide: Text.ElideMiddle
                    }

                    AccountIconButton {
                      id: rootMoveBtn
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      icon: "󰉒"
                      tooltip: "Set account root location"
                      enabled: !folderProc.running
                      onClicked: root.beginRootPath(String(modelData.local || ""))
                    }
                  }

                  Text {
                    visible: root.settingsPair === String(modelData.id || "") && root.foldersLoading
                    width: parent.width
                    textFormat: Text.PlainText
                    text: "Loading folders…"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.caption
                  }

                  Text {
                    visible: root.settingsPair === String(modelData.id || "") && root.folderError !== ""
                    width: parent.width
                    textFormat: Text.PlainText
                    text: root.folderError
                    color: root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.caption
                    wrapMode: Text.WordWrap
                  }

                  Column {
                    visible: root.settingsPair === String(modelData.id || "")
                    width: parent.width
                    spacing: Theme.space(1)

                    Repeater {
                      model: root.settingsPair === String(modelData.id || "") ? root.folderRows : []

                      FolderRow {
                        required property var modelData
                        width: parent.width
                        name: String(modelData.name || "")
                        path: String(modelData.path || "")
                        moved: modelData.moved === true
                        included: modelData.included === true
                        enabled: !folderProc.running
                        onClicked: root.setFolderIncluded(modelData.name, modelData.included !== true)
                        onMoveClicked: root.beginFolderPath(modelData.name, modelData.path)
                        onRootClicked: root.moveFolderToRoot(modelData.name)
                      }
                    }
                  }
                }
              }
            }
          }

          Column {
            id: addAccountBox
            visible: root.addingOpen
            width: parent.width
            spacing: Theme.space(6)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "Add account"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Theme.font.caption
              font.bold: true
            }

            TextField {
              id: addNameField
              width: parent.width
              text: root.addName
              placeholderText: "Account name"
              foreground: root.foreground
              accent: root.accent
              font.family: root.fontFamily
              verticalPadding: Theme.space(4)
              onTextEdited: root.addName = text
              onAccepted: root.addAccount()
              Keys.onEscapePressed: function(event) {
                root.closeAddAccount()
                event.accepted = true
              }
            }

            TextField {
              id: addLocalField
              width: parent.width
              text: root.addLocal
              placeholderText: "Local folder"
              foreground: root.foreground
              accent: root.accent
              font.family: root.fontFamily
              verticalPadding: Theme.space(4)
              onTextEdited: root.addLocal = text
              onAccepted: root.addAccount()
              Keys.onEscapePressed: function(event) {
                root.closeAddAccount()
                event.accepted = true
              }
            }

            Button {
              text: root.addingAccount ? "Adding…" : "Add and sign in"
              enabled: !root.addingAccount
              bordered: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.addAccount()
            }

            Text {
              visible: root.addError !== ""
              width: parent.width
              textFormat: Text.PlainText
              text: root.addError
              color: root.urgent
              font.family: root.fontFamily
              font.pixelSize: Theme.font.caption
              wrapMode: Text.WordWrap
            }
          }

          TextField {
            id: folderPathField
            width: parent.width
            visible: root.settingsPair !== "" && (root.editingRoot || root.editingFolder !== "")
            text: root.pathDraft
            placeholderText: root.editingRoot ? "Account root path" : (root.editingFolder ? ("Path for " + root.editingFolder) : "Folder path")
            foreground: root.foreground
            accent: root.accent
            font.family: root.fontFamily
            verticalPadding: Theme.space(4)
            onTextEdited: root.pathDraft = text
            onAccepted: root.editingRoot ? root.saveRootPath() : root.saveFolderPath()
            Keys.onEscapePressed: function(event) {
              root.editingRoot = false
              root.editingFolder = ""
              root.pathDraft = ""
              event.accepted = true
            }
          }

          PanelSeparator {
            visible: root.displayErrors.length > 0
            foreground: root.foreground
          }

          PanelSectionHeader {
            visible: root.displayErrors.length > 0
            width: parent.width
            text: "ERRORS"
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Repeater {
            model: root.displayErrors

            Text {
              textFormat: Text.PlainText
              required property var modelData
              width: column.width
              text: String(modelData)
              color: root.urgent
              font.family: root.fontFamily
              font.pixelSize: Theme.font.bodySmall
              wrapMode: Text.WordWrap
            }
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            visible: String(root.data && root.data.error ? root.data.error : "") !== "" && root.displayErrors.length === 0
            text: root.data && root.data.error ? String(root.data.error) : ""
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
            wrapMode: Text.WordWrap
          }

          Item {
            id: filesBox
            visible: root.displayFiles.length > 0
            width: parent.width
            readonly property real naturalHeight: filesFlick.naturalHeight + Theme.space(32) + (filesLegend.visible ? filesLegend.height / 2 : 0)
            implicitHeight: naturalHeight
            // In a detached window the list takes whatever height is left under the header.
            height: root.detached ? Math.max(naturalHeight, panelFlick.height - y) : implicitHeight

            Rectangle {
              id: filesFrame
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.topMargin: filesLegend.visible ? filesLegend.height / 2 : 0
              height: Math.max(0, filesBox.height - (filesLegend.visible ? filesLegend.height / 2 : 0))
              color: "transparent"
              radius: Theme.space(8)
              border.width: 1
              border.color: Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.9)
              antialiasing: true
            }

            Item {
              id: filesLegend
              x: Theme.space(14)
              y: 0
              width: filesLegendText.implicitWidth + Theme.space(8)
              height: Math.max(1, filesLegendText.implicitHeight)
              visible: filesBox.visible

              Rectangle {
                anchors.fill: parent
                color: Theme.popups.background
              }

              Text {
                id: filesLegendText
                x: Theme.space(4)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "activity"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Theme.font.caption
                font.bold: true
              }
            }

            Flickable {
              id: filesFlick
              anchors.left: filesFrame.left
              anchors.right: filesFrame.right
              anchors.top: filesFrame.top
              anchors.topMargin: Theme.space(16)
              anchors.leftMargin: Theme.space(12)
              anchors.rightMargin: Theme.space(12)
              readonly property int maxRows: 5
              readonly property real maxHeight: {
                var rows = []
                for (var i = 0; i < filesColumn.children.length; ++i) {
                  var child = filesColumn.children[i]
                  if (child && child.file !== undefined && child.visible && child.height > 1)
                    rows.push(child)
                }
                var n = Math.min(maxRows, rows.length)
                if (n <= 0)
                  return filesColumn.implicitHeight
                var total = 0
                for (var j = 0; j < n; ++j)
                  total += rows[j].height
                return total + filesColumn.spacing * Math.max(0, n - 1)
              }
              readonly property real naturalHeight: Math.min(filesColumn.implicitHeight, maxHeight)
              height: root.detached ? Math.max(0, filesFrame.height - Theme.space(32)) : naturalHeight
              contentWidth: width
              contentHeight: filesColumn.implicitHeight
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              flickableDirection: Flickable.VerticalFlick
              interactive: contentHeight > height
              ScrollBar.vertical: ScrollBar {
                policy: filesFlick.contentHeight > filesFlick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
              }

              Column {
                id: filesColumn
                width: filesFlick.width
                spacing: Theme.space(8)

                Repeater {
                  model: root.displayFiles

                  ActivityRow {
                    required property var modelData
                    width: filesColumn.width
                    file: modelData
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  component ActivityRow: Column {
    property var file: null
    spacing: Theme.spacing.labelGap
    width: parent.width
    readonly property string direction: file && file.direction ? String(file.direction) : ""
    readonly property bool transferring: file && file.action === "syncing" && Number(file.total) > 0
    readonly property real progress: {
      if (!transferring)
        return 0
      var pct = Number(file.percent)
      if (!isFinite(pct))
        pct = 0
      return Math.max(0, Math.min(1, pct / 100))
    }

    Text {
      textFormat: Text.PlainText
      width: parent.width
      text: Model.plain(file && file.name, 160)
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
      elide: Text.ElideMiddle
    }

    Row {
      width: parent.width
      spacing: Theme.space(4)

      Text {
        id: directionMark
        visible: direction === "up" || direction === "down"
        textFormat: Text.PlainText
        text: direction === "down" ? "󰁅" : "󰁝"
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
      }

      Text {
        width: parent.width - (directionMark.visible ? directionMark.implicitWidth + parent.spacing : 0)
        textFormat: Text.PlainText
        text: Model.plain(file && (file.detail || file.action), 80)
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        elide: Text.ElideRight
      }
    }

    Rectangle {
      visible: transferring
      width: parent.width
      height: Theme.space(3)
      radius: height / 2
      color: Qt.rgba(root.dim.r, root.dim.g, root.dim.b, 0.28)

      Rectangle {
        width: parent.width * progress
        height: parent.height
        radius: parent.radius
        color: root.accent
      }
    }
  }

  component AccountRow: Row {
    property var account: null
    spacing: Theme.spacing.sm
    width: parent.width

    Item {
      id: iconSlot
      width: details.height
      height: details.height

      Text {
        textFormat: Text.PlainText
        anchors.centerIn: parent
        text: Model.providerIcon(account ? account.provider : "")
        color: root.foreground
        opacity: 0.72
        font.family: root.fontFamily
        font.pixelSize: Math.round(parent.height * 0.78)
      }
    }

    Column {
      id: details
      width: parent.width - iconSlot.width - accountActions.width - parent.spacing * 2
      spacing: Theme.spacing.labelGap

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: String(account && account.email ? account.email : "")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Theme.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: Model.accountMeta(account)
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        elide: Text.ElideRight
      }

      Text {
        visible: account && account.ready !== true
        textFormat: Text.PlainText
        text: "Connect Google Drive"
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Theme.font.caption
        font.bold: true

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.connectAccount(account && account.id ? account.id : "")
        }
      }
    }

    Row {
      id: accountActions
      spacing: Theme.space(2)
      anchors.verticalCenter: parent.verticalCenter

      AccountIconButton {
        icon: account && account.paused === true ? "󰐊" : "󰏤"
        tooltip: account && account.paused === true ? "Resume" : "Pause"
        onClicked: root.toggleAccountPaused(account && account.id ? account.id : "", account && account.paused === true)
      }

      AccountIconButton {
        icon: "󰉋"
        tooltip: "Open folder"
        onClicked: root.openAccount(account && account.id ? account.id : "")
      }

      AccountIconButton {
        visible: account && String(account.email || "") !== ""
        icon: "󰊶"
        tooltip: "Open in Google Drive"
        onClicked: root.openDrive(account && account.email ? account.email : "")
      }

      AccountIconButton {
        icon: "󰒓"
        tooltip: root.settingsPair === String(account && account.id ? account.id : "") ? "Hide settings" : "Settings"
        iconColor: root.settingsPair === String(account && account.id ? account.id : "") ? root.accent : root.dim
        onClicked: root.toggleSettings(account && account.id ? account.id : "")
      }
    }
  }

  component FolderRow: Item {
    id: folderRow
    property string name: ""
    property string path: ""
    property bool moved: false
    property bool included: true
    property bool enabled: true
    signal clicked()
    signal moveClicked()
    signal rootClicked()

    height: folderRow.moved ? Theme.space(34) : Theme.space(22)
    opacity: enabled ? 1 : Theme.opacityDisabled

    Text {
      id: folderName
      anchors.left: parent.left
      anchors.right: folderRoot.left
      anchors.rightMargin: Theme.space(8)
      anchors.top: parent.top
      anchors.topMargin: folderRow.moved ? Theme.space(1) : 0
      height: folderRow.moved ? Theme.space(18) : parent.height
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: folderRow.name
      color: (folderMouse.containsMouse || folderSwitch.containsMouse) ? root.accent : root.foreground
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
      elide: Text.ElideRight
    }

    Text {
      visible: folderRow.moved
      anchors.left: parent.left
      anchors.right: folderRoot.left
      anchors.rightMargin: Theme.space(8)
      anchors.top: folderName.bottom
      textFormat: Text.PlainText
      text: folderRow.path
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Theme.font.caption
      elide: Text.ElideMiddle
    }

    AccountIconButton {
      id: folderRoot
      visible: folderRow.moved
      width: folderRow.moved ? Theme.space(22) : 0
      anchors.right: folderMove.left
      anchors.rightMargin: folderRow.moved ? Theme.space(2) : 0
      anchors.verticalCenter: parent.verticalCenter
      icon: "󰋜"
      tooltip: "Use account root"
      onClicked: folderRow.rootClicked()
    }

    AccountIconButton {
      id: folderMove
      anchors.right: folderSwitch.left
      anchors.rightMargin: Theme.space(4)
      anchors.verticalCenter: parent.verticalCenter
      icon: "󰉒"
      tooltip: "Set folder location"
      onClicked: folderRow.moveClicked()
    }

    ToggleSwitch {
      id: folderSwitch
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: folderRow.included
      busy: !folderRow.enabled
      interactive: folderRow.enabled
      cursorRing: false
      foreground: root.foreground
      accent: root.accent
      trackHeight: Theme.space(16)
      onToggled: folderRow.clicked()
    }

    MouseArea {
      id: folderMouse
      anchors.left: parent.left
      anchors.right: folderRoot.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      enabled: folderRow.enabled
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: folderRow.clicked()
    }
  }

  component AccountIconButton: MouseArea {
    property string icon: ""
    property string tooltip: ""
    property color iconColor: root.dim

    width: Theme.space(22)
    height: Theme.space(22)
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: parent.icon
      color: parent.containsMouse ? root.accent : parent.iconColor
      font.family: root.fontFamily
      font.pixelSize: Theme.font.body
    }

    PanelToolTip {
      visible: parent.containsMouse
      text: parent.tooltip
      fontFamily: root.fontFamily
    }
  }
}
