import QtQuick

// Shared open/cycle state and shortcut matcher for the runner, system menu,
// and clipboard menu action rows.
QtObject {
  id: root

  property bool open: false
  property int index: 0

  function reset() {
    open = false
  }

  function toggle(count) {
    if (count <= 0)
      return
    if (!open) {
      index = count > 1 ? 1 : 0
      open = true
      return
    }
    index = (index + 1) % count
  }

  function move(delta, count) {
    if (count <= 0)
      return
    index = (index + delta + count) % count
  }

  function actionIndexForEvent(items, event, fieldText) {
    var empty = String(fieldText || "").length === 0
    var alt = (event.modifiers & Qt.AltModifier) !== 0
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    if (!items || ctrl)
      return -1
    for (var i = 0; i < items.length; i++) {
      var key = items[i] && items[i].key ? String(items[i].key) : ""
      if (!key)
        continue
      if (key === "backspace" && event.key === Qt.Key_Backspace)
        return empty ? i : -1
      if (key.length === 1 && !shift && event.text && String(event.text).toLowerCase() === key) {
        if (alt || (empty && !items[i].alt))
          return i
      }
    }
    return -1
  }
}
