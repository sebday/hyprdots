.pragma library

// Strength glyphs are Material Design codepoints in the nerd font:
// outline, 1, 2, 3, 4, then the locked set, then wifi-off.
var OPEN_GLYPHS = [0xF092F, 0xF091F, 0xF0922, 0xF0925, 0xF0928]
var LOCK_GLYPHS = [0xF092C, 0xF0921, 0xF0924, 0xF0927, 0xF092A]

function offGlyph() {
  return String.fromCodePoint(0xF092D)
}

function checkGlyph() {
  return String.fromCodePoint(0xF012C)
}

function forgetGlyph() {
  return String.fromCodePoint(0xF0159)
}

function strengthIndex(signal) {
  var s = Number(signal)
  if (!isFinite(s) || s <= 0)
    return 0
  if (s >= 0.75)
    return 4
  if (s >= 0.5)
    return 3
  if (s >= 0.25)
    return 2
  return 1
}

function strengthGlyph(signal, secured) {
  var table = secured ? LOCK_GLYPHS : OPEN_GLYPHS
  return String.fromCodePoint(table[strengthIndex(signal)])
}

function securityOf(network) {
  return String(network && network.security || "")
}

function needsPsk(security) {
  return String(security || "") === "psk"
}

function needsSavedSignIn(security) {
  var kind = String(security || "")
  return kind === "8021x" || kind === "wep"
}

function isSecured(security) {
  var kind = String(security || "")
  return kind !== "" && kind !== "open"
}

function securityLabel(security) {
  switch (String(security || "")) {
    case "psk": return "WPA"
    case "8021x": return "Enterprise"
    case "wep": return "WEP"
    case "open": return "Open"
    default: return ""
  }
}

function signalOf(network) {
  var s = Number(network && network.signal)
  return isFinite(s) ? s : 0
}

function ssidOf(network) {
  return network ? String(network.ssid || network.name || "") : ""
}

// iwd's ordered list is the networks currently in range, plus the connected one.
function group(networks) {
  var current = []
  var available = []
  var list = networks || []
  var i, row, name
  for (i = 0; i < list.length; i++) {
    row = list[i]
    if (!row)
      continue
    name = ssidOf(row)
    if (!name)
      continue
    if (row.connected === true)
      current.push(row)
    else
      available.push(row)
  }
  current.sort(byStrength)
  available.sort(byStrength)
  return { current: current, available: available }
}

function byStrength(a, b) {
  var left = Math.round(signalOf(a) * 20)
  var right = Math.round(signalOf(b) * 20)
  if (left !== right)
    return right - left
  return ssidOf(a).localeCompare(ssidOf(b))
}

function sameRows(a, b) {
  if (a === b)
    return true
  if (!a || !b || a.length !== b.length)
    return false
  var i
  for (i = 0; i < a.length; i++) {
    if (ssidOf(a[i]) !== ssidOf(b[i]) || (a[i].connected === true) !== (b[i].connected === true))
      return false
  }
  return true
}

function sameMembers(a, b) {
  if (a === b)
    return true
  if (!a || !b || a.length !== b.length)
    return false
  var i, j, found
  for (i = 0; i < a.length; i++) {
    found = false
    for (j = 0; j < b.length; j++) {
      if (ssidOf(a[i]) === ssidOf(b[j])) {
        found = true
        break
      }
    }
    if (!found)
      return false
  }
  return true
}

function visibleSections(current, available) {
  var out = []
  if (current && current.length)
    out.push("current")
  if (available && available.length)
    out.push("available")
  return out
}

function cloneMap(map) {
  var next = {}
  var key
  if (!map)
    return next
  for (key in map)
    next[key] = map[key]
  return next
}

function withPendingAction(map, ssid, action) {
  var next = cloneMap(map)
  if (!ssid)
    return next
  if (action)
    next[ssid] = action
  else
    delete next[ssid]
  return next
}

function pendingAction(map, ssid) {
  if (!map || !ssid)
    return ""
  return String(map[ssid] || "")
}
