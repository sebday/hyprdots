.pragma library

function pad2(n) {
  return (n < 10 ? "0" : "") + n
}

function parseIso(value) {
  var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(value || ""))
  if (!m) return ""
  var y = Number(m[1])
  var mo = Number(m[2])
  var d = Number(m[3])
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return ""
  var dt = new Date(Date.UTC(y, mo - 1, d))
  if (dt.getUTCFullYear() !== y || dt.getUTCMonth() !== mo - 1 || dt.getUTCDate() !== d) return ""
  return m[0]
}

function isoToday() {
  var d = new Date()
  return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
}

function addDays(iso, days) {
  var p = parseIso(iso)
  if (!p) return ""
  var parts = p.split("-")
  var dt = new Date(Date.UTC(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2])))
  dt.setUTCDate(dt.getUTCDate() + Number(days))
  return dt.getUTCFullYear() + "-" + pad2(dt.getUTCMonth() + 1) + "-" + pad2(dt.getUTCDate())
}
