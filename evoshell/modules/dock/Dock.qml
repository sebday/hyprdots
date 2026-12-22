import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.commons
import qs.ui
import "../menu/MenuEntries.js" as MenuEntries

// Pinned-app dock along the bottom of each screen, just above the bar when
// the bar sits on that edge. Icons only: each pin's own art, duotoned into
// the theme by evo-dock-icons. An empty workspace shows them floating with
// no chrome only while that monitor has the pointer/focus.
// Super+D (`evo ipc shell toggle evo.dock`) slides them up over windows on
// a borderless translucent shelf, and back down. `opened` is only that
// summon: it drops as soon as close starts, so a second Super+D is not
// swallowed by the slide, and an empty workspace stays shown.
Item {
  id: root

  property var shell: null
  property int selectedIndex: 0
  property string query: ""
  property var hostScreen: null
  // Workspace the current Super+D summon belongs to. -1 while it is down.
  property int summonedWorkspaceId: -1
  // Toplevel counts arrive a moment after connect. Until then a zero would
  // flash the dock over windows that are already open.
  property bool layoutReady: false
  property int workspaceEpoch: 0

  SlideLifecycle {
    id: life
    durationMs: Theme.duration(180)
  }
  readonly property bool opened: life.opened

  readonly property int windowCensus: {
    var tops = Hyprland.toplevels
    var values = tops ? tops.values : null
    return values ? values.length : 0
  }

  Timer {
    interval: 300
    running: !root.layoutReady
    onTriggered: root.layoutReady = true
  }

  Timer {
    id: hyprSyncTimer
    interval: 60
    repeat: false
    onTriggered: {
      if (typeof Hyprland.refreshToplevels === "function")
        Hyprland.refreshToplevels()
      if (typeof Hyprland.refreshWorkspaces === "function")
        Hyprland.refreshWorkspaces()
      root.workspaceEpoch++
      hyprSettleTimer.restart()
    }
  }

  Timer {
    id: hyprSettleTimer
    interval: 120
    repeat: false
    onTriggered: root.workspaceEpoch++
  }

  Connections {
    target: Hyprland

    function onRawEvent(event) {
      // Any compositor event can move a window on or off the workspace in
      // front of the dock. Re-count immediately, and schedule a brief
      // authoritative refresh so stale lastIpcObject/toplevel state reconciles.
      root.workspaceEpoch++
      root.noteLayout()
      var name = event ? String(event.name || "") : ""
      if (name === "movewindow" || name === "movewindowv2"
          || name === "openwindow" || name === "closewindow"
          || name === "workspace" || name === "workspacev2"
          || name === "moveworkspace" || name === "moveworkspacev2"
          || name === "destroyworkspace" || name === "destroyworkspacev2"
          || name === "focusedmon" || name === "focusedmonv2") {
        hyprSyncTimer.restart()
      }
    }

    function onFocusedWorkspaceChanged() {
      root.workspaceEpoch++
      if (!root.opened)
        return
      var ws = Hyprland.focusedWorkspace
      if (ws && ws.id !== root.summonedWorkspaceId)
        root.dismiss()
    }

    function onFocusedMonitorChanged() {
      root.workspaceEpoch++
    }
  }

  function noteLayout() {
    if (layoutReady)
      return
    if (windowCensus > 0)
      layoutReady = true
  }

  Component.onCompleted: {
    noteLayout()
    refreshDockIcons()
  }

  readonly property int iconSize: Theme.space(48)
  readonly property int cellWidth: iconSize
  readonly property int cellHeight: iconSize
  readonly property int barPad: Theme.space(10)
  readonly property int cellSpacing: Theme.space(16)
  readonly property real dragThreshold: Theme.space(4)

  // Index into `entries` of the icon being dragged, -1 when idle.
  property int dragIndex: -1
  property int dropIndex: -1
  property bool dropAfter: false
  property real dragX: 0
  property real dragY: 0

  // Filenames evo-dock-icons has duotoned for the active theme.
  property var dockIcons: ({})
  property bool dockIconsLoaded: false
  property int dockIconsVersion: 0

  function applyDockIconIndex(raw) {
    var text = String(raw || "").trim()
    var next = ({})
    if (text) {
      try {
        var parsed = JSON.parse(text)
        if (parsed && typeof parsed === "object")
          next = parsed
      } catch (e) {
        next = ({})
      }
    }
    dockIcons = next
    dockIconsLoaded = true
    dockIconsVersion++
  }

  FileView {
    id: dockIconIndex
    path: {
      var xdg = String(Quickshell.env("XDG_CACHE_HOME") || "")
      var home = String(Quickshell.env("HOME") || "")
      var base = xdg.length ? xdg : (home + "/.cache")
      return base + "/evo-icons/dock/index.json"
    }
    watchChanges: true
    printErrors: false
    onLoaded: root.applyDockIconIndex(text())
    onLoadFailed: root.applyDockIconIndex("")
    onFileChanged: reload()
  }

  property bool iconRenderAgain: false

  Process {
    id: iconRender
    command: [Util.evoshellScript(Quickshell.env("HOME"), root.shell, "evo-dock-icons")]
    stdout: StdioCollector {}
    stderr: StdioCollector {
      onStreamFinished: {
        var msg = String(text || "").trim()
        if (msg)
          console.warn(msg)
      }
    }
    onExited: {
      if (!root.iconRenderAgain)
        return
      root.iconRenderAgain = false
      iconRender.running = true
    }
  }

  function refreshDockIcons() {
    if (iconRender.running) {
      iconRenderAgain = true
      return
    }
    iconRender.running = true
  }

  Connections {
    target: DockPins
    function onPinsChanged() { root.refreshDockIcons() }
  }

  // The pin's own art, recoloured. Wait for the index before falling back so
  // startup does not transiently load raw SVGs, and bust Qt's image cache on
  // theme switches.
  function dockIconSource(iconName) {
    var name = String(iconName || "")
    var version = dockIconsVersion
    var file = name && dockIcons ? String(dockIcons[name] || "") : ""
    if (file) {
      var dir = String(dockIconIndex.path || "").replace(/\/index\.json$/, "")
      if (dir)
        return Util.fileUrl(dir + "/" + file) + "?v=" + version
    }
    if (!dockIconsLoaded)
      return ""
    return Util.iconSourceForName(name) || ""
  }

  readonly property var entries: {
    var ids = DockPins.resolvedIds
    var next = []
    for (var i = 0; i < ids.length; i++) {
      if (!ids[i])
        continue
      var entry = DockPins.lookupEntry(ids[i])
      if (!entry)
        continue
      next.push({
        id: String(entry.id || ids[i]),
        name: String(entry.name || ids[i]),
        iconSource: dockIconSource(String(entry.icon || "")) || "",
        pinIndex: i
      })
    }
    return next
  }

  onEntriesChanged: {
    if (query !== "")
      selectBestMatch()
    else if (selectedIndex >= entries.length)
      selectedIndex = 0
  }

  function clearQuery() {
    query = ""
  }

  function typeQuery(text, modifiers) {
    if (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
      return
    var ch = String(text || "")
    if (ch.length !== 1)
      return
    var code = ch.charCodeAt(0)
    if (code < 32 || code === 127)
      return
    query += ch
    selectBestMatch()
  }

  function popQuery() {
    if (query.length === 0)
      return
    query = query.substring(0, query.length - 1)
    if (query.length > 0)
      selectBestMatch()
  }

  // Highest name score wins. Equal scores keep the earlier pin.
  function selectBestMatch() {
    if (entries.length === 0) {
      selectedIndex = 0
      return
    }
    var best = -1
    var bestScore = 0
    for (var i = 0; i < entries.length; i++) {
      var label = String(entries[i].name || entries[i].id || "")
      var score = MenuEntries.scoreText(label, query)
      if (score > bestScore) {
        bestScore = score
        best = i
      }
    }
    if (best >= 0)
      selectedIndex = best
    else if (selectedIndex < 0 || selectedIndex >= entries.length)
      selectedIndex = 0
  }

  // Slot under a point in iconRow coordinates. Cells share one width, so the
  // slot falls out of the x position.
  function dropAt(rowX) {
    if (entries.length === 0)
      return null
    var stride = cellWidth + cellSpacing
    var slot = Math.floor(rowX / stride)
    slot = Math.max(0, Math.min(entries.length - 1, slot))
    var within = rowX - slot * stride
    return { index: slot, after: within > cellWidth / 2 }
  }

  function clearDrag() {
    dragIndex = -1
    dropIndex = -1
    dropAfter = false
  }

  function finishDrag() {
    var from = dragIndex
    var target = dropIndex
    var after = dropAfter
    clearDrag()
    if (from < 0 || target < 0 || from >= entries.length || target >= entries.length)
      return
    var movedId = entries[from].id
    DockPins.movePin(entries[from].pinIndex, entries[target].pinIndex, after)
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].id === movedId) {
        selectedIndex = i
        break
      }
    }
  }

  // Mapped windows on this workspace. The epoch and census arguments are
  // read by the binding so the count tracks open, close, and move. The
  // per-workspace toplevel model can stay empty, so this walks the global list.
  // Once Hyprland.toplevels is populated (census > 0), trust the live toplevel
  // list rather than ws.lastIpcObject.windows, which stays stale after windows
  // are moved off a workspace until refreshWorkspaces() completes.
  function workspaceWindowCount(ws, epoch, census) {
    if (!ws || epoch < 0 || census < 0)
      return 0
    var wsId = ws.id
    var tops = Hyprland.toplevels
    var values = tops ? tops.values : null
    var counted = 0
    if (values) {
      for (var i = 0; i < values.length; i++) {
        var top = values[i]
        if (!top || !top.workspace || top.workspace.id !== wsId)
          continue
        var tipc = top.lastIpcObject
        if (tipc && (tipc.hidden === true || tipc.mapped === false))
          continue
        counted++
      }
    }
    if (census > 0)
      return counted
    var ipc = ws.lastIpcObject
    if (ipc && ipc.windows !== undefined && ipc.windows !== null && ipc.windows !== "") {
      var n = Number(ipc.windows)
      if (!isNaN(n))
        return n
    }
    return counted
  }

  // On an empty workspace the icons float off the edge. Over windows they
  // sit on the bottom, still clearing the status bar when it is on this screen.
  function bottomClearance(screen, floating) {
    var gap = floating ? Theme.space(12) : 0
    var cfg = shell && shell.barConfig ? shell.barConfig : null
    if (!cfg || String(cfg.position || "") !== "bottom")
      return gap
    var output = String(cfg.output || "").trim()
    if (output && screen && String(screen.name || "") !== output)
      return gap
    return Theme.barHeight + gap
  }

  function open(payloadJson) {
    if (shell) shell.hideExclusiveOverlays("evo.dock")
    hostScreen = Util.focusedScreen()
    var ws = Hyprland.focusedWorkspace
    summonedWorkspaceId = ws ? ws.id : -1
    var initialQuery = ""
    try {
      var payload = JSON.parse(payloadJson || "{}")
      if (payload && payload.query)
        initialQuery = String(payload.query)
    } catch (e) {
      initialQuery = ""
    }
    clearQuery()
    life.show()
    Qt.callLater(function() {
      if (!root.opened)
        return
      if (initialQuery !== "") {
        root.query = initialQuery
        root.selectBestMatch()
      }
    })
  }

  function close() {
    if (!opened)
      return
    summonedWorkspaceId = -1
    life.hide()
    clearQuery()
    clearDrag()
  }

  function dismiss() {
    if (shell)
      shell.hide("evo.dock")
    else
      close()
  }

  function moveSelection(dx) {
    if (entries.length === 0 || dx === 0)
      return
    var next = selectedIndex + dx
    if (next < 0)
      next = entries.length - 1
    else if (next >= entries.length)
      next = 0
    selectedIndex = next
  }

  function launchIndex(index) {
    if (index < 0 || index >= entries.length)
      return
    var item = entries[index]
    var entry = DockPins.lookupEntry(item.id)
    if (entry && entry.runInTerminal)
      Quickshell.execDetached(["gtk-launch", String(entry.id)])
    else if (entry && typeof entry.execute === "function")
      entry.execute()
    else
      Quickshell.execDetached(["gtk-launch", String(item.id)])
    dismiss()
  }

  function activateSelection() {
    launchIndex(selectedIndex)
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData

      // Epoch and focused monitor are arguments so this re-resolves when the
      // active workspace moves. monitorFor itself is not a notifying property.
      readonly property var hyprMonitor: Util.monitorForScreen(modelData, root.workspaceEpoch, Hyprland.focusedMonitor)
      readonly property var hyprWorkspace: hyprMonitor ? hyprMonitor.activeWorkspace : null
      readonly property int windowCount: root.workspaceWindowCount(hyprWorkspace, root.workspaceEpoch, root.windowCensus)
      readonly property bool monitorFocused: {
        var focused = Hyprland.focusedMonitor
        if (!focused || !hyprMonitor)
          return false
        if (focused === hyprMonitor)
          return true
        var a = String(focused.name || "")
        var b = String(hyprMonitor.name || "")
        return a !== "" && a === b
      }
      readonly property bool workspaceEmpty: root.layoutReady && !!hyprWorkspace && windowCount === 0
      readonly property bool emptyHere: workspaceEmpty && monitorFocused
      readonly property bool summonedHere: {
        if (!root.opened || !Util.screenMatches(modelData, root.hostScreen))
          return false
        if (root.summonedWorkspaceId < 0 || !hyprWorkspace)
          return true
        return hyprWorkspace.id === root.summonedWorkspaceId
      }
      readonly property bool wantShown: !Theme.windowMode && (emptyHere || summonedHere)
      // Glass only while the dock is covering windows. An empty workspace
      // leaves the icons on the wallpaper.
      readonly property bool frosted: summonedHere && !workspaceEmpty
      // 0 is parked below the screen, 1 is the resting dock.
      property real shownAmount: wantShown ? 1 : 0

      Behavior on shownAmount {
        NumberAnimation {
          duration: Theme.duration(180)
          easing.type: Easing.OutCubic
        }
      }

      function focusKeys() {
        if (summonedHere && root.opened)
          keys.forceActiveFocus()
      }

      screen: modelData
      visible: wantShown || shownAmount > 0.02
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "evo-panels-dock"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: summonedHere ? life.focusMode : WlrKeyboardFocus.None
      anchors { top: true; bottom: true; left: true; right: true }
      // Pointer input is the dock alone while it is parked on an empty
      // workspace, so the desktop still receives clicks. A summon over
      // windows takes the whole screen so a click outside dismisses it.
      // The region drops as soon as the dock is no longer wanted, so the
      // slide-down does not eat clicks meant for the windows underneath.
      mask: Region {
        x: panel.summonedHere && !panel.workspaceEmpty ? 0 : dockBar.x
        y: panel.summonedHere && !panel.workspaceEmpty ? 0 : dockBar.y
        width: !panel.wantShown ? 0
             : (panel.summonedHere && !panel.workspaceEmpty ? panel.width : dockBar.width)
        height: !panel.wantShown ? 0
              : (panel.summonedHere && !panel.workspaceEmpty ? panel.height : dockBar.height)
      }

      onVisibleChanged: if (visible) focusKeys()
      onBackingWindowVisibleChanged: if (backingWindowVisible) focusKeys()

      Connections {
        target: root
        function onOpenedChanged() { panel.focusKeys() }
      }

      MouseArea {
        anchors.fill: parent
        enabled: panel.summonedHere && !panel.workspaceEmpty
        onClicked: root.dismiss()
      }

      Item {
        id: dockBar
        z: 1
        readonly property int chrome: panel.frosted ? root.barPad : 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.bottomClearance(panel.modelData, panel.workspaceEmpty)
        width: iconRow.implicitWidth + chrome * 2
        height: Math.max(iconRow.implicitHeight, root.iconSize) + chrome * 2
        transform: Translate {
          y: (1 - panel.shownAmount) * (dockBar.height + dockBar.anchors.bottomMargin)
        }

        Rectangle {
          anchors.fill: parent
          visible: panel.frosted
          radius: Theme.cornerRadius
          color: Theme.withOpacity(Theme.background, 0.55)
          border.width: 0
        }

        MouseArea {
          anchors.fill: parent
          onClicked: {}
        }

        Row {
          id: iconRow
          x: dockBar.chrome
          y: dockBar.chrome
          spacing: root.cellSpacing

          Repeater {
            model: root.entries

            Rectangle {
              id: cell
              required property var modelData
              required property int index
              readonly property bool dragSource: root.dragIndex === index

              implicitWidth: root.cellWidth
              implicitHeight: root.cellHeight
              radius: Theme.cornerRadius
              color: "transparent"

              Rectangle {
                visible: root.dropIndex === cell.index && root.dragIndex >= 0
                width: 2
                height: parent.height
                x: root.dropAfter
                  ? parent.width + root.cellSpacing / 2 - width / 2
                  : -root.cellSpacing / 2 - width / 2
                color: Theme.accent
                z: 3
              }

              MouseArea {
                id: iconMouse

                property bool dragging: false
                property bool suppressClick: false
                property real pressedX: 0
                property real pressedY: 0

                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: dragging ? Qt.SizeHorCursor : Qt.PointingHandCursor
                onEntered: if (root.dragIndex < 0 && root.query === "") root.selectedIndex = index
                onExited: if (root.dragIndex < 0 && root.query === "" && root.selectedIndex === index) root.selectedIndex = -1

                onPressed: function(mouse) {
                  dragging = false
                  suppressClick = false
                  pressedX = mouse.x
                  pressedY = mouse.y
                  root.clearDrag()
                }

                onPositionChanged: function(mouse) {
                  if (!(mouse.buttons & Qt.LeftButton) || root.entries.length < 2)
                    return
                  var distance = Math.abs(mouse.x - pressedX) + Math.abs(mouse.y - pressedY)
                  if (distance >= root.dragThreshold && !dragging) {
                    dragging = true
                    suppressClick = true
                    root.dragIndex = index
                  }
                  if (!dragging)
                    return
                  var scenePoint = cell.mapToItem(null, mouse.x, mouse.y)
                  root.dragX = scenePoint.x
                  root.dragY = scenePoint.y
                  var rowPoint = cell.mapToItem(iconRow, mouse.x, mouse.y)
                  var drop = root.dropAt(rowPoint.x)
                  root.dropIndex = drop ? drop.index : -1
                  root.dropAfter = drop ? drop.after : false
                }

                onReleased: function(mouse) {
                  var wasDragging = dragging
                  dragging = false
                  if (wasDragging)
                    root.finishDrag()
                  else
                    root.clearDrag()
                }

                onCanceled: {
                  dragging = false
                  suppressClick = false
                  root.clearDrag()
                }

                onClicked: {
                  if (suppressClick) {
                    suppressClick = false
                    return
                  }
                  root.launchIndex(index)
                }
              }

              Image {
                id: iconImage
                anchors.centerIn: parent
                width: root.iconSize
                height: root.iconSize
                visible: source !== "" && status !== Image.Error
                opacity: cell.dragSource ? 0.22 : 1
                source: cell.modelData ? Util.normalizeIconSource(cell.modelData.iconSource) : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: true
                smooth: true
                sourceSize: Qt.size(root.iconSize * 2, root.iconSize * 2)
                transformOrigin: Item.Bottom
                scale: cell.dragSource ? 1
                  : (root.dragIndex < 0 && (index === root.selectedIndex || (root.query === "" && iconMouse.containsMouse)) ? 1.14 : 1)

                Behavior on scale {
                  NumberAnimation {
                    duration: Theme.duration(120)
                    easing.type: Easing.OutCubic
                  }
                }
              }

              Text {
                anchors.centerIn: parent
                visible: !iconImage.visible
                text: {
                  var name = cell.modelData ? String(cell.modelData.name || "") : ""
                  return name.length > 0 ? name.charAt(0).toUpperCase() : ""
                }
                color: Theme.accent
                font.family: Theme.fontFamily
                font.pixelSize: Theme.space(20)
                font.bold: Theme.fontBold
              }
            }
          }
        }
      }

      Image {
        readonly property var dragged: root.dragIndex >= 0 && root.dragIndex < root.entries.length
          ? root.entries[root.dragIndex]
          : null
        z: 2
        visible: dragged !== null && panel.wantShown && source !== ""
        x: Math.round(root.dragX - width / 2)
        y: Math.round(root.dragY - height / 2)
        width: root.iconSize
        height: root.iconSize
        source: dragged ? Util.normalizeIconSource(dragged.iconSource) : ""
        fillMode: Image.PreserveAspectFit
        sourceSize: Qt.size(root.iconSize * 2, root.iconSize * 2)
        smooth: true
        opacity: 0.9
      }

      PanelKeyCatcher {
        id: keys
        width: 1
        height: 1
        enabled: panel.summonedHere
        typing: true
        onMoveRequested: function(dx, dy) { root.moveSelection(dx) }
        onActivateRequested: root.activateSelection()
        onCloseRequested: root.dismiss()
        onTextKey: function(text, modifiers) { root.typeQuery(text, modifiers) }
        onBackspaceRequested: root.popQuery()
        onDeleteRequested: root.clearQuery()
      }
    }
  }
}
