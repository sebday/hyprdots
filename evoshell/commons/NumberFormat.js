.pragma library

function formatIntCommas(value) {
  var rounded = Math.round(Number(value))
  if (!isFinite(rounded)) return "0"
  var neg = rounded < 0
  var s = String(Math.abs(rounded))
  var out = ""
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 === 0) out += ","
    out += s.charAt(i)
  }
  return (neg ? "-" : "") + out
}
