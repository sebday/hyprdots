import QtQuick
import Quickshell.Io
import qs.commons

// Base item for plugin popup widgets. Owns the shared open/close lifecycle
// and IPC wiring while implementations own button behavior, keyboard
// navigation, and content.
Item {
  id: root

  property QtObject bar: null
  property string moduleName: ""
  property var settings: ({})
  property string ipcTarget: ""
  property bool manageIpc: true
  property bool popoutSwitching: false
  property bool popoutSwitchClosing: false

  property bool _opened: false
  property bool detached: false
  readonly property bool opened: _opened
  readonly property color barForeground: bar ? bar.barForeground : Theme.foreground

  // Compatibility shim for panels calling root.controller.show()/hide().
  readonly property QtObject controller: QtObject {
    readonly property bool open: root._opened
    function show() { if (!root._opened) root._opened = true }
    function hide() {
      root.detached = false
      root._opened = false
    }
    function toggle() {
      if (root._opened) root.detached = false
      root._opened = !root._opened
    }
  }

  function open() { controller.show() }
  function openFromHotkey() { open() }
  function close() { controller.hide() }
  function refresh() {}
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(function() { popoutSwitchClosing = false })
  }
  function toggle() { opened ? close() : open() }
  function switchPanel(direction) { return false }

  // Dragging dead space on the open panel past a sensible distance calls
  // detach(), which moves that same panel into a tiled window.
  function beginDetachDrag() {
    if (detached) return
    if (!opened) open()
  }

  function detach() {
    detached = true
    if (!_opened) openFromHotkey()
  }

  function detachPanel() { detach() }

  // Read a single value from this panel's inline shell.json entry, with a
  // fallback for missing/null values. Matches BarWidget.setting().
  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  IpcHandler {
    enabled: root.manageIpc && root.ipcTarget !== ""
    target: root.ipcTarget

    function open(): void { root.openFromHotkey() }
    function close(): void { root.close() }
    function show(): void { root.openFromHotkey() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function detach(): void { root.detachPanel() }
    function refresh(): string { root.refresh(true); return "ok" }
  }
}
