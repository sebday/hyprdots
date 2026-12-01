.pragma library

// Strip control, bidi-override, and markup characters from untrusted text.
function plain(value, maxLen) {
  var s = String(value == null ? "" : value)
  var max = maxLen || 240
  var out = ""
  for (var i = 0; i < s.length && out.length < max; i++) {
    var code = s.charCodeAt(i)
    if (code < 32 || (code >= 127 && code < 160)) continue
    if (code >= 0x202A && code <= 0x202E) continue
    if (code >= 0x2066 && code <= 0x2069) continue
    var c = s.charAt(i)
    if (c === "<" || c === ">" || c === "&") continue
    out += c
  }
  return out
}

function formatBytes(bytes) {
  var n = Number(bytes)
  if (!isFinite(n) || n < 0) return "—"
  if (n < 1024) return Math.round(n) + " B"
  var units = ["KB", "MB", "GB", "TB", "PB"]
  var value = n / 1024
  var unit = 0
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024
    unit++
  }
  var decimals = value >= 100 ? 0 : (value >= 10 ? 1 : 2)
  return value.toFixed(decimals) + " " + units[unit]
}

function formatCount(n) {
  var v = Number(n)
  if (!isFinite(v)) return "0"
  var abs = Math.abs(v)
  if (abs >= 1e9) return (v / 1e9).toFixed(abs >= 1e10 ? 0 : 1) + "B"
  if (abs >= 1e6) return (v / 1e6).toFixed(abs >= 1e7 ? 0 : 1) + "M"
  if (abs >= 1e3) return (v / 1e3).toFixed(abs >= 1e4 ? 0 : 1) + "k"
  return String(Math.round(v))
}

function formatAgo(epochSec, nowMs) {
  var sec = Number(epochSec)
  if (!isFinite(sec) || sec <= 0) return ""
  var now = Math.floor((nowMs !== undefined ? Number(nowMs) : Date.now()) / 1000)
  var diff = Math.max(0, now - Math.floor(sec))
  if (diff < 60) return "just now"
  if (diff < 3600) return Math.floor(diff / 60) + "m ago"
  if (diff < 86400) return Math.floor(diff / 3600) + "h ago"
  return Math.floor(diff / 86400) + "d ago"
}
