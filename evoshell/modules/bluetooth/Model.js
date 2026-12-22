.pragma library

function compactAddress(value) {
  return String(value || "").replace(/[^0-9A-Fa-f]/g, "").toLowerCase()
}

function isAddressLike(value, address) {
  var text = String(value || "").trim()
  if (/^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}$/.test(text))
    return true
  var compact = compactAddress(text)
  return compact.length === 12 && compact === compactAddress(address)
}

function isUuidLike(value) {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(value || "").trim())
}

function usableName(value, address) {
  var text = String(value || "").trim()
  if (!text || isAddressLike(text, address) || isUuidLike(text))
    return ""
  return text
}

function iconLabel(icon) {
  var key = String(icon || "").trim()
  if (key === "audio-headset")
    return "Headset"
  if (key === "audio-headphones")
    return "Headphones"
  if (key === "audio-card")
    return "Speaker"
  if (key === "input-keyboard")
    return "Keyboard"
  if (key === "input-mouse")
    return "Mouse"
  if (key === "input-gaming")
    return "Game controller"
  if (key === "input-tablet")
    return "Tablet"
  if (key === "phone")
    return "Phone"
  if (key === "computer")
    return "Computer"
  if (key === "camera-photo")
    return "Camera"
  if (key === "printer")
    return "Printer"
  if (key === "video-display")
    return "Display"
  return ""
}

function hintFor(hints, address) {
  if (!hints || !address)
    return null
  return hints[address] || hints[String(address).toUpperCase()] || hints[String(address).toLowerCase()] || null
}

function deviceLabel(device, hint) {
  if (!device && !hint)
    return ""
  var address = String((device && device.address) || (hint && hint.address) || "")
  var alias = usableName(device && device.name, address)
  var given = usableName(device && device.deviceName, address)
  if (alias)
    return alias
  if (given)
    return given
  var hinted = usableName(hint && hint.label, address)
  if (hinted)
    return hinted
  var icon = iconLabel((hint && hint.icon) || (device && device.icon))
  if (icon)
    return icon
  return "Nearby device"
}

function sameAdapter(device, adapter) {
  if (!adapter || !device)
    return false
  if (!device.adapter)
    return true
  var id = String(device.adapter.adapterId || "")
  var want = String(adapter.adapterId || "")
  if (id && want)
    return id === want
  return device.adapter === adapter
}

function deviceRow(device, hints) {
  if (!device)
    return null
  var battery = Number(device.battery)
  var address = String(device.address || "")
  var hint = hintFor(hints, address)
  var named = !!(usableName(device.name, address) || usableName(device.deviceName, address) || (hint && hint.named))
  return {
    address: address,
    name: deviceLabel(device, hint) || "Device",
    named: named,
    connected: device.connected === true,
    paired: device.paired === true || device.bonded === true,
    trusted: device.trusted === true,
    pairing: device.pairing === true,
    state: device.state !== undefined ? device.state : -1,
    batteryAvailable: device.batteryAvailable === true && isFinite(battery),
    battery: isFinite(battery) ? battery : 0
  }
}

function disambiguate(rows) {
  var counts = {}
  var seen = {}
  var i, name
  for (i = 0; i < rows.length; i++) {
    if (rows[i].named)
      continue
    name = String(rows[i].name || "")
    counts[name] = (counts[name] || 0) + 1
  }
  for (i = 0; i < rows.length; i++) {
    if (rows[i].named)
      continue
    name = String(rows[i].name || "")
    if ((counts[name] || 0) < 2)
      continue
    seen[name] = (seen[name] || 0) + 1
    if (seen[name] > 1)
      rows[i].name = name + " " + seen[name]
  }
  return rows
}

function byName(a, b) {
  var left = String(a && a.name || "").toLowerCase()
  var right = String(b && b.name || "").toLowerCase()
  if (left < right)
    return -1
  if (left > right)
    return 1
  return String(a && a.address || "").localeCompare(String(b && b.address || ""))
}

function deviceLists(devices, adapter, hints) {
  var connected = []
  var known = []
  var discovered = []
  var list = devices || []
  var i, row
  for (i = 0; i < list.length; i++) {
    if (!sameAdapter(list[i], adapter))
      continue
    row = deviceRow(list[i], hints)
    if (!row || !row.address)
      continue
    if (row.connected)
      connected.push(row)
    else if (row.paired || row.trusted)
      known.push(row)
    else
      discovered.push(row)
  }
  connected.sort(byName)
  known.sort(byName)
  discovered.sort(byName)
  disambiguate(connected)
  disambiguate(known)
  disambiguate(discovered)
  return { connected: connected, known: known, discovered: discovered }
}

function visibleSections(groups, discovering) {
  var out = []
  if (groups && groups.connected && groups.connected.length)
    out.push("connected")
  if (groups && groups.known && groups.known.length)
    out.push("known")
  if (discovering && groups && groups.discovered && groups.discovered.length)
    out.push("discovered")
  return out
}

function scrollRows(groups, discovering) {
  var rows = []
  var known = groups && groups.known ? groups.known : []
  var found = groups && groups.discovered ? groups.discovered : []
  var i
  for (i = 0; i < known.length; i++)
    rows.push({ dev: known[i], section: "known", indexInSection: i })
  if (discovering) {
    for (i = 0; i < found.length; i++)
      rows.push({ dev: found[i], section: "discovered", indexInSection: i })
  }
  return rows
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

function withPendingAction(map, address, action) {
  var next = cloneMap(map)
  if (!address)
    return next
  if (action)
    next[address] = action
  else
    delete next[address]
  return next
}

function pendingAction(map, address) {
  if (!map || !address)
    return ""
  return String(map[address] || "")
}
