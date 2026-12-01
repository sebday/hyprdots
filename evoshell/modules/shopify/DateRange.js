.pragma library

var RANGE_PRESETS = [
  { kind: "today", label: "Today" },
  { kind: "last7Days", label: "Last 7 days" },
  { kind: "last30Days", label: "Last 30 days" },
  { kind: "last90Days", label: "Last 90 days" },
  { kind: "lastWeek", label: "Last Week" },
  { kind: "lastMonth", label: "Last Month" },
  { kind: "thisWeek", label: "This Week" },
  { kind: "thisMonth", label: "This Month" }
]

var MONTHS_LONG = [
  "January", "February", "March", "April", "May", "June",
  "July", "August", "September", "October", "November", "December"
]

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

function addMonths(iso, months) {
  var p = parseIso(iso)
  if (!p) return ""
  var parts = p.split("-")
  var y = Number(parts[0])
  var m = Number(parts[1]) - 1 + Number(months)
  var day = Number(parts[2])
  var dt = new Date(Date.UTC(y, m, 1))
  var dim = new Date(Date.UTC(dt.getUTCFullYear(), dt.getUTCMonth() + 1, 0)).getUTCDate()
  dt.setUTCDate(Math.min(day, dim))
  return dt.getUTCFullYear() + "-" + pad2(dt.getUTCMonth() + 1) + "-" + pad2(dt.getUTCDate())
}

function startOfMonth(iso) {
  var p = parseIso(iso)
  return p ? p.slice(0, 7) + "-01" : ""
}

function endOfMonth(iso) {
  var start = startOfMonth(iso)
  return start ? addDays(addMonths(start, 1), -1) : ""
}

function startOfWeek(iso) {
  var p = parseIso(iso)
  if (!p) return ""
  var parts = p.split("-")
  var dt = new Date(Date.UTC(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2])))
  return addDays(p, -((dt.getUTCDay() + 6) % 7))
}

function trailingRange(today, days) {
  var to = addDays(today, -1)
  return { from: addDays(to, -(days - 1)), to: to }
}

function rangeForPreset(kind, today) {
  var now = parseIso(today) || isoToday()
  if (kind === "today") return { from: now, to: now }
  if (kind === "last7Days") return trailingRange(now, 7)
  if (kind === "last30Days") return trailingRange(now, 30)
  if (kind === "last90Days") return trailingRange(now, 90)
  if (kind === "thisWeek") return { from: startOfWeek(now), to: now }
  if (kind === "thisMonth") return { from: startOfMonth(now), to: now }
  if (kind === "lastWeek") {
    var monday = startOfWeek(now)
    return { from: addDays(monday, -7), to: addDays(monday, -1) }
  }
  if (kind === "lastMonth") {
    var from = addMonths(startOfMonth(now), -1)
    return { from: from, to: endOfMonth(from) }
  }
  return trailingRange(now, 30)
}

function presetByKind(kind) {
  for (var i = 0; i < RANGE_PRESETS.length; i++) {
    if (RANGE_PRESETS[i].kind === kind) return RANGE_PRESETS[i]
  }
  return null
}

function formatDayLong(dateStr) {
  var text = parseIso(dateStr)
  if (!text) return ""
  var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
  return Number(text.slice(8, 10)) + " " + months[Number(text.slice(5, 7)) - 1] + " " + text.slice(0, 4)
}

function rangeButtonLabel(preset, from, to) {
  var item = presetByKind(preset)
  if (item) return item.label
  var a = formatDayLong(from)
  var b = formatDayLong(to)
  if (!a || !b) return "Last 30 days"
  return a === b ? a : a + " – " + b
}

function monthTitle(monthIso) {
  var start = startOfMonth(monthIso)
  if (!start) return ""
  return MONTHS_LONG[Number(start.slice(5, 7)) - 1] + " " + start.slice(0, 4)
}

function calendarDays(monthIso, from, to, pending, today) {
  var month = startOfMonth(monthIso)
  var start = startOfWeek(month)
  if (!month || !start) return []
  var out = []
  for (var i = 0; i < 42; i++) {
    var day = addDays(start, i)
    var picked = pending ? day === pending : (day >= from && day <= to)
    out.push({
      date: day,
      label: String(Number(day.slice(8, 10))),
      outside: day.slice(0, 7) !== month.slice(0, 7),
      future: today !== "" && day > today,
      today: day === today,
      inRange: picked,
      edge: pending ? day === pending : (day === from || day === to)
    })
  }
  return out
}
