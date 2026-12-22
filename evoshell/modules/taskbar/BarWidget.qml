import QtQuick
import QtQml.Models
import Quickshell
import Quickshell.Hyprland
import qs.commons
import qs.ui

// Windows 10-style taskbar strip:
//   [Start] [Pinned dock app icons] | [Open window tabs ...]
Item {
  id: root

  property var bar: null
  property var barPanel: null
  property var shell: null
  property var settings: ({})
  property real maxWidth: 0

  readonly property string moduleName: "evo.taskbar"
  readonly property string evo: Quickshell.env("HOME") + "/.local/bin/evo"

  readonly property real controlHeight: Math.max(Theme.space(26), Theme.barHeight - Theme.space(8))
  readonly property real startWidth: startBtn.implicitWidth
  readonly property real pinsBlockWidth: pinnedEntries.length > 0
    ? (Theme.space(8) + pinsRow.implicitWidth + Theme.space(10) + 1)
    : 0
  readonly property real availableTabsWidth: maxWidth > 0
    ? Math.max(0, maxWidth - startWidth - pinsBlockWidth - Theme.space(10))
    : Theme.space(900)

  implicitHeight: Theme.barHeight
  height: Theme.barHeight
  implicitWidth: maxWidth > 0
    ? Math.min(maxWidth, startWidth + pinsBlockWidth + Theme.space(10) + tabsRow.implicitWidth)
    : startWidth + pinsBlockWidth + Theme.space(10) + tabsRow.implicitWidth
  width: implicitWidth

  // Stable rows so a click survives title updates. Grok retitles its window
  // with a spinner while a turn is running; rebuilding the tab delegates on
  // every title event drops the press before the release arrives.
  ListModel {
    id: windowModel
  }

  function normalizeAddress(addr) {
    var value = String(addr || "")
    if (!value)
      return ""
    return value.indexOf("0x") === 0 ? value : ("0x" + value)
  }

  function collectWindows() {
    var tops = Hyprland.toplevels
    var vals = tops ? tops.values : null
    var out = []
    if (!vals || vals.length === 0)
      return out
    for (var i = 0; i < vals.length; i++) {
      var t = vals[i]
      if (!t)
        continue
      var obj = t.lastIpcObject || {}
      var addr = normalizeAddress(t.address || obj.address || "")
      var cls = String(obj.class || obj.initialClass || "")
      var title = String(t.title || obj.title || cls || "Window")
      if (!addr || cls === "org.quickshell")
        continue
      var wsName = ""
      if (t.workspace && t.workspace.name)
        wsName = String(t.workspace.name)
      else if (obj.workspace && obj.workspace.name)
        wsName = String(obj.workspace.name)
      var minimized = wsName === "special:minimized"
      out.push({
        address: addr,
        appClass: cls,
        title: title,
        iconSource: iconForClass(cls),
        minimized: minimized,
        focused: t.activated === true && !minimized
      })
    }
    return out
  }

  function indexOfAddress(addr) {
    for (var i = 0; i < windowModel.count; i++) {
      if (String(windowModel.get(i).address) === addr)
        return i
    }
    return -1
  }

  function setWindowField(index, key, value) {
    if (windowModel.get(index)[key] !== value)
      windowModel.setProperty(index, key, value)
  }

  // User order lives in the model. Sync updates titles and membership, and
  // leaves that order alone so a drag is not undone by the next title event.
  property string dragAddress: ""
  property bool tabDragging: false

  function syncWindows() {
    var next = collectWindows()
    var seen = ({})
    var i
    for (i = 0; i < next.length; i++) {
      var entry = next[i]
      seen[entry.address] = true
      var idx = indexOfAddress(entry.address)
      if (idx < 0) {
        windowModel.append(entry)
      } else {
        setWindowField(idx, "appClass", entry.appClass)
        setWindowField(idx, "title", entry.title)
        setWindowField(idx, "iconSource", entry.iconSource)
        setWindowField(idx, "minimized", entry.minimized)
        setWindowField(idx, "focused", entry.focused)
      }
    }
    for (i = windowModel.count - 1; i >= 0; i--) {
      var addr = String(windowModel.get(i).address)
      if (!seen[addr]) {
        if (dragAddress === addr) {
          dragAddress = ""
          tabDragging = false
        }
        windowModel.remove(i)
      }
    }
  }

  function tabIndexAt(x) {
    var count = windowModel.count
    if (count <= 0)
      return -1
    var stride = tabWidth + Theme.space(4)
    if (stride <= 0)
      return 0
    var idx = Math.floor(Math.max(0, x) / stride)
    if (idx >= count)
      idx = count - 1
    return idx
  }

  function dragTabTo(address, x) {
    var from = indexOfAddress(address)
    var to = tabIndexAt(x)
    if (from < 0 || to < 0 || from === to)
      return
    windowModel.move(from, to, 1)
  }

  Timer {
    id: syncTimer
    interval: 50
    repeat: false
    onTriggered: {
      if (typeof Hyprland.refreshToplevels === "function")
        Hyprland.refreshToplevels()
      if (typeof Hyprland.refreshWorkspaces === "function")
        Hyprland.refreshWorkspaces()
      root.syncWindows()
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name || "") : ""
      if (name === "openwindow" || name === "closewindow"
          || name === "activewindow" || name === "activewindowv2"
          || name === "windowtitle" || name === "windowtitlev2"
          || name === "movewindow" || name === "movewindowv2"
          || name === "workspace" || name === "workspacev2") {
        root.syncWindows()
        syncTimer.restart()
      }
    }
    function onFocusedWorkspaceChanged() { root.syncWindows() }
  }

  Component.onCompleted: syncWindows()

  function iconForClass(appClass) {
    var cls = String(appClass || "").trim()
    if (!cls)
      return ""
    try {
      var entry = DesktopEntries.heuristicLookup(cls)
      if (entry && entry.icon) {
        var src = Util.iconSourceForName(String(entry.icon))
        if (src)
          return src
      }
    } catch (e) {}
    return Util.iconSourceForName(cls.toLowerCase()) || ""
  }

  function activeWorkspaceId() {
    var ws = Hyprland.focusedWorkspace
    if (ws && ws.id > 0)
      return ws.id
    return 1
  }

  readonly property var pinnedEntries: {
    var _ = DockPins.entriesRevision
    var rawPins = Array.isArray(DockPins.pins) ? DockPins.pins : []
    var out = []
    for (var i = 0; i < rawPins.length; i++) {
      var entry = DockPins.lookupEntry(rawPins[i])
      if (!entry)
        continue
      var iconSrc = entry.icon ? (Util.iconSourceForName(String(entry.icon)) || "") : ""
      out.push({
        id: String(entry.id || rawPins[i]),
        name: String(entry.name || entry.id || rawPins[i]),
        iconSource: iconSrc,
        entryRef: entry
      })
    }
    return out
  }

  function launchPin(pin) {
    if (!pin)
      return
    var ref = pin.entryRef
    if (ref && ref.runInTerminal)
      Quickshell.execDetached(["gtk-launch", String(pin.id)])
    else if (ref && typeof ref.execute === "function")
      ref.execute()
    else
      Quickshell.execDetached(["gtk-launch", String(pin.id)])
  }

  readonly property real tabWidth: {
    var count = windowModel.count
    if (count <= 0)
      return 0
    var gapTotal = Math.max(0, count - 1) * Theme.space(4)
    var per = Math.floor((availableTabsWidth - gapTotal) / count)
    return Math.max(Theme.space(64), Math.min(Theme.space(200), per))
  }

  function handleTabClick(address) {
    var normalized = normalizeAddress(address)
    if (!normalized)
      return
    var addr = "address:" + normalized
    Quickshell.execDetached([
      "hyprctl", "eval",
      "hl_elena_taskbar_click(\"" + addr + "\")"
    ])
    syncTimer.restart()
  }

  function handleTabClose(address) {
    var normalized = normalizeAddress(address)
    if (!normalized)
      return
    var addr = "address:" + normalized
    Quickshell.execDetached([
      "hyprctl", "dispatch",
      "hl.dsp.window.close({ window = \"" + addr + "\" })"
    ])
    syncTimer.restart()
  }

  // Start button
  Rectangle {
    id: startBtn
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    height: root.controlHeight
    implicitWidth: startRow.implicitWidth + Theme.space(20)
    width: implicitWidth
    radius: Theme.cornerRadius
    color: startMouse.containsMouse
      ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.24)
      : Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.08)
    border.width: 1
    border.color: startMouse.containsMouse
      ? Theme.accent
      : Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.14)

    Row {
      id: startRow
      anchors.centerIn: parent
      spacing: Theme.space(7)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "󰣇"
        color: Theme.accent
        font.family: Theme.iconFontFamily
        font.pixelSize: Theme.font.body + 2
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "Start"
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
        font.bold: true
      }
    }

    MouseArea {
      id: startMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        if (root.shell && typeof root.shell.toggle === "function")
          root.shell.toggle("evo.sys.runner")
        else
          Quickshell.execDetached([root.evo, "ipc", "shell", "toggle", "evo.sys.runner"])
      }
      onEntered: if (root.bar) root.bar.showTooltip(startBtn, "Start menu (Super)")
      onExited: if (root.bar) root.bar.hideTooltip(startBtn)
    }
  }

  // Pinned dock app icons next to Start
  Row {
    id: pinsRow
    visible: root.pinnedEntries.length > 0
    anchors.left: startBtn.right
    anchors.leftMargin: Theme.space(8)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Theme.space(4)

    Repeater {
      model: root.pinnedEntries

      delegate: Rectangle {
        id: pinBtn
        required property var modelData
        width: root.controlHeight
        height: root.controlHeight
        radius: Theme.cornerRadius
        color: pinMouse.containsMouse
          ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
          : "transparent"
        border.width: pinMouse.containsMouse ? 1 : 0
        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)

        Image {
          id: pinIcon
          anchors.centerIn: parent
          width: Theme.space(22)
          height: Theme.space(22)
          visible: status === Image.Ready && String(modelData.iconSource || "") !== ""
          source: String(modelData.iconSource || "")
          sourceSize.width: Theme.space(44)
          sourceSize.height: Theme.space(44)
          smooth: true
        }

        Text {
          anchors.centerIn: parent
          visible: !pinIcon.visible
          textFormat: Text.PlainText
          text: "󰣆"
          color: Theme.accent
          font.family: Theme.iconFontFamily
          font.pixelSize: Theme.space(18)
        }

        MouseArea {
          id: pinMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.launchPin(modelData)
          onEntered: if (root.bar) root.bar.showTooltip(pinBtn, String(modelData.name || ""))
          onExited: if (root.bar) root.bar.hideTooltip(pinBtn)
        }
      }
    }
  }

  // Subtle divider between pinned app icons and open-window tabs
  Rectangle {
    id: pinsDivider
    visible: root.pinnedEntries.length > 0 && windowModel.count > 0
    anchors.left: pinsRow.right
    anchors.leftMargin: Theme.space(6)
    anchors.verticalCenter: parent.verticalCenter
    width: 1
    height: Math.max(Theme.space(16), root.controlHeight - Theme.space(10))
    color: Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.18)
  }

  // Open-window tab strip
  Item {
    id: tabsClip
    anchors.left: root.pinnedEntries.length > 0 ? pinsDivider.right : startBtn.right
    anchors.leftMargin: Theme.space(8)
    anchors.verticalCenter: parent.verticalCenter
    width: root.availableTabsWidth
    height: Theme.barHeight
    clip: true

    Row {
      id: tabsRow
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Theme.space(4)

      Repeater {
        model: windowModel

        delegate: Rectangle {
          id: tab
          required property string address
          required property string appClass
          required property string title
          required property string iconSource
          required property bool minimized
          required property bool focused
          width: root.tabWidth
          height: root.controlHeight
          radius: Theme.cornerRadius
          opacity: root.tabDragging && root.dragAddress === address
            ? 0.72
            : (minimized ? 0.58 : 1.0)
          color: {
            if (focused)
              return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
            if (tabMouse.containsMouse || (root.tabDragging && root.dragAddress === address))
              return Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.14)
            return Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.06)
          }
          border.width: 1
          border.color: focused
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
            : Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.10)

          Row {
            anchors.fill: parent
            anchors.leftMargin: Theme.space(8)
            anchors.rightMargin: Theme.space(8)
            spacing: Theme.space(6)

            Image {
              visible: status === Image.Ready && String(iconSource || "") !== ""
              anchors.verticalCenter: parent.verticalCenter
              width: Theme.space(18)
              height: Theme.space(18)
              source: String(iconSource || "")
              sourceSize.width: Theme.space(36)
              sourceSize.height: Theme.space(36)
              smooth: true
            }

            Text {
              visible: !parent.children[0].visible
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "󰖯"
              color: focused ? Theme.accent : Theme.foreground
              font.family: Theme.iconFontFamily
              font.pixelSize: Theme.font.body
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(0, parent.width - Theme.space(24))
              textFormat: Text.PlainText
              text: String(title || appClass || "Window")
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: Theme.font.bodySmall
              font.bold: focused
              elide: Text.ElideRight
            }
          }

          // Active window underline indicator (Win10 style)
          Rectangle {
            visible: focused
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.space(5)
            anchors.rightMargin: Theme.space(5)
            height: 2
            radius: 1
            color: Theme.accent
          }

          MouseArea {
            id: tabMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            preventStealing: true
            cursorShape: root.tabDragging && root.dragAddress === address
              ? Qt.ClosedHandCursor
              : Qt.PointingHandCursor

            property bool dragging: false
            property bool suppressClick: false
            property real pressRowX: 0
            readonly property real dragThreshold: Theme.space(6)

            function rowX(mouse) {
              return tab.mapToItem(tabsRow, mouse.x, mouse.y).x
            }

            onPressed: function(mouse) {
              dragging = false
              suppressClick = false
              pressRowX = rowX(mouse)
              if (mouse.button === Qt.LeftButton) {
                root.dragAddress = address
                root.tabDragging = false
              }
            }

            onPositionChanged: function(mouse) {
              if (!(mouse.buttons & Qt.LeftButton))
                return
              var x = rowX(mouse)
              if (!dragging && Math.abs(x - pressRowX) >= dragThreshold) {
                dragging = true
                suppressClick = true
                root.dragAddress = address
                root.tabDragging = true
                if (root.bar)
                  root.bar.hideTooltip(tab)
              }
              if (dragging)
                root.dragTabTo(address, x)
            }

            onReleased: function(mouse) {
              if (dragging) {
                root.dragTabTo(address, rowX(mouse))
                mouse.accepted = true
              }
              dragging = false
              root.tabDragging = false
              root.dragAddress = ""
            }

            onCanceled: {
              dragging = false
              suppressClick = false
              root.tabDragging = false
              root.dragAddress = ""
            }

            onClicked: function(mouse) {
              if (suppressClick) {
                suppressClick = false
                mouse.accepted = true
                return
              }
              if (mouse.button === Qt.MiddleButton)
                root.handleTabClose(address)
              else
                root.handleTabClick(address)
            }
            onEntered: {
              if (root.tabDragging)
                return
              if (root.bar) {
                var hint = String(title || appClass || "")
                if (minimized) hint += " (minimized)"
                root.bar.showTooltip(tab, hint)
              }
            }
            onExited: if (root.bar) root.bar.hideTooltip(tab)
          }
        }
      }
    }
  }
}
