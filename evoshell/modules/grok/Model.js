.pragma library
.import "../../commons/TextUtil.js" as TextUtil

function plain(value, maxLen) { return TextUtil.plain(value, maxLen) }

var DEFAULT_HEATMAP_COLORS = ["#45475a", "#89b4fa", "#74c7ec", "#89dceb", "#cba6f7"]

function emptyDetail() {
  return {
    membership: "",
    billingCycleStart: "",
    billingCycleEnd: "",
    usagePeriodStart: "",
    usagePeriodEnd: "",
    autoMessage: "",
    apiMessage: "",
    onDemand: false,
    onDemandUsed: 0,
    cursorPercent: 0,
    otherPercent: 0,
    tokensTotal: 0,
    tokensToday: 0,
    todayTopModel: "",
    todayTopTokens: 0,
    todayMultiple: 0,
    poolDaysLeft: -1,
    fastToday: false,
    daily: [],
    modelSplit: [],
    gemini: [],
    geminiDaily: [],
    cycleDaysUsed: 0,
    cycleDaysTotal: 0,
    cycleProgress: 0,
    cursorColor: DEFAULT_HEATMAP_COLORS[2],
    otherColor: DEFAULT_HEATMAP_COLORS[4]
  }
}

function emptyData(error) {
  return {
    ok: false,
    error: String(error || ""),
    text: "",
    cursorPercent: 0,
    otherPercent: 0,
    cycleDaysUsed: 0,
    cycleDaysTotal: 0,
    cycleProgress: 0,
    detail: emptyDetail()
  }
}

function parsePayload(raw) {
  var text = String(raw || "").trim()
  if (!text) return emptyData("No data")

  try {
    var json = JSON.parse(text)
  } catch (e) {
    return emptyData("Invalid response")
  }

  if (json.class === "error") {
    return {
      ok: false,
      error: String(json.message || json.text || "Unavailable"),
      text: String(json.text || ""),
      cursorPercent: 0,
      otherPercent: 0,
      cycleDaysUsed: 0,
      cycleDaysTotal: 0,
      cycleProgress: 0,
      detail: emptyDetail()
    }
  }

  var detail = json.detail && typeof json.detail === "object" ? json.detail : emptyDetail()
  if (!Array.isArray(detail.modelSplit)) detail.modelSplit = []
  if (!Array.isArray(detail.gemini)) detail.gemini = []
  if (!Array.isArray(detail.geminiDaily)) detail.geminiDaily = []
  if (!Array.isArray(detail.daily)) detail.daily = []

  return {
    ok: true,
    error: "",
    text: String(json.text || ""),
    cursorPercent: parseInt(json.cursorPercent !== undefined ? json.cursorPercent : detail.cursorPercent, 10) || 0,
    otherPercent: parseInt(json.otherPercent !== undefined ? json.otherPercent : detail.otherPercent, 10) || 0,
    cycleDaysUsed: parseInt(json.cycleDaysUsed !== undefined ? json.cycleDaysUsed : detail.cycleDaysUsed, 10) || 0,
    cycleDaysTotal: parseInt(json.cycleDaysTotal !== undefined ? json.cycleDaysTotal : detail.cycleDaysTotal, 10) || 0,
    cycleProgress: Number(json.cycleProgress !== undefined ? json.cycleProgress : detail.cycleProgress) || 0,
    detail: detail
  }
}

function formatTokens(n) {
  var v = Number(n) || 0
  if (v >= 1e9) return (v / 1e9).toFixed(2) + "B"
  if (v >= 1e6) return (v / 1e6).toFixed(2) + "M"
  if (v >= 1e3) return (v / 1e3).toFixed(1) + "K"
  return String(Math.round(v))
}

// The three stat tiles share one display-sized line. "523.45M" is wider
// than the tile and elides to "523. ...". Drop decimals once they no
// longer fit, and keep the unit.
function formatTokensStat(n) {
  var v = Number(n) || 0
  if (v >= 1e9) {
    var billions = v / 1e9
    return (billions >= 10 ? String(Math.round(billions)) : (Math.round(billions * 10) / 10)) + "B"
  }
  if (v >= 100e6) return String(Math.round(v / 1e6)) + "M"
  if (v >= 10e6) return String(Math.round(v / 1e5) / 10) + "M"
  return formatTokens(v)
}

function heatmapColors(accent) {
  var accentColor = String(accent || DEFAULT_HEATMAP_COLORS[1])
  return [
    DEFAULT_HEATMAP_COLORS[0],
    accentColor,
    DEFAULT_HEATMAP_COLORS[2],
    DEFAULT_HEATMAP_COLORS[3],
    DEFAULT_HEATMAP_COLORS[4]
  ]
}

function usageStageColor(percent, green, blue, orange, red) {
  var used = Number(percent) || 0
  if (used >= 75) return red
  if (used >= 50) return orange
  if (used >= 25) return blue
  return green
}

function cycleColor(detail, palette) {
  var colors = palette && palette.length ? palette : DEFAULT_HEATMAP_COLORS
  if (detail && detail.cursorColor) return String(detail.cursorColor)
  return colors[3] || colors[2]
}

function iconActive(data) {
  if (!data || !data.ok) return false
  return (data.cursorPercent || 0) > 0
}

function formatMultiple(n) {
  var v = Number(n) || 0
  if (v >= 10) return String(Math.round(v))
  var rounded = Math.round(v * 10) / 10
  return String(rounded)
}

function todayHot(detail) {
  if (!detail) return false
  if (detail.fastToday) return true
  return (Number(detail.todayMultiple) || 0) >= 1.5
}

function weeklyPlan(detail) {
  return String(detail && detail.membership || "").toLowerCase().indexOf("unified_") === 0
}

function poolHot(detail) {
  if (!detail || weeklyPlan(detail)) return false
  var pool = Number(detail.poolDaysLeft)
  var left = cycleDaysLeft({
    cycleDaysTotal: detail.cycleDaysTotal,
    cycleDaysUsed: detail.cycleDaysUsed
  })
  return pool >= 0 && left > 0 && pool + 0.5 < left
}

function barValueOf(day, field) {
  return Number(day && day[field]) || 0
}

var chartDayCount = 30

function isoDay(date) {
  return date.getFullYear() + "-" + twoDigits(date.getMonth() + 1) + "-" + twoDigits(date.getDate())
}

// Last 30 local days, ending today. Missing days stay in the series at zero
// so both charts keep the same bar width.
function chartWindow(days) {
  var byDate = {}
  var i
  var list = Array.isArray(days) ? days : []
  for (i = 0; i < list.length; i++) {
    var day = list[i]
    var key = day && day.date ? String(day.date) : ""
    if (key)
      byDate[key] = day
  }
  var out = []
  var cursor = new Date()
  cursor.setHours(12, 0, 0, 0)
  cursor.setDate(cursor.getDate() - (chartDayCount - 1))
  for (i = 0; i < chartDayCount; i++) {
    var dateKey = isoDay(cursor)
    var found = byDate[dateKey]
    out.push({
      date: dateKey,
      tokens: found ? (Number(found.tokens) || 0) : 0,
      today: i === chartDayCount - 1
    })
    cursor.setDate(cursor.getDate() + 1)
  }
  return out
}

function barsFor(detail, todayColor, dayColor, valueOf) {
  var days = chartWindow(detail && detail.daily)
  var max = 0
  var i
  var values = []
  for (i = 0; i < days.length; i++) {
    var n = valueOf(days[i])
    values.push(n)
    if (n > max) max = n
  }
  var bars = []
  for (i = 0; i < days.length; i++) {
    var today = !!(days[i] && days[i].today)
    bars.push({
      level: max > 0 ? (values[i] / max) * 7 : 0,
      value: values[i],
      color: today ? todayColor : dayColor,
      date: days[i] && days[i].date ? String(days[i].date) : "",
      today: today
    })
  }
  return bars
}

function dailyBars(detail, todayColor, dayColor) {
  var bars = barsFor(detail, todayColor, dayColor, function(day) { return barValueOf(day, "tokens") })
  var total = 0
  var i
  for (i = 0; i < bars.length; i++) total += Number(bars[i].value) || 0
  for (i = 0; i < bars.length; i++)
    bars[i].percent = total > 0 ? (Number(bars[i].value) || 0) / total * 100 : 0
  return bars
}

function dayLabel(date) {
  var parts = String(date || "").split("-")
  if (parts.length !== 3) return ""
  var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
  var month = months[(parseInt(parts[1], 10) || 0) - 1] || ""
  var day = parseInt(parts[2], 10) || 0
  if (!month || !day) return ""
  return day + " " + month
}

function formatDayPercent(n) {
  var v = Number(n) || 0
  if (v >= 10) return String(Math.round(v))
  return String(Math.round(v * 10) / 10)
}

function chartDayTip(bar) {
  if (!bar) return ""
  var label = dayLabel(bar.date)
  if (!label) label = "Day"
  return label + " · " + formatDayPercent(bar.percent) + "%"
}

function planLabel(membership) {
  var key = String(membership || "").trim().toLowerCase().replace(/[\s-]+/g, "_")
  if (!key) return ""
  if (key === "unified_ultra" || key === "grok_ultra" || key === "ultra") return "Ultra"
  if (key === "unified_pro" || key === "pro") return "Pro"
  if (key === "unified_free" || key === "free" || key === "hobby") return "Free"
  return String(membership).replace(/_/g, " ")
}

function barTooltip(data, loading) {
  if (!data || !data.ok) {
    if (loading) return "Grok usage"
    return plain(data && data.error ? data.error : "Grok usage")
  }
  var cursor = parseInt(data.cursorPercent, 10)
  if (isNaN(cursor)) cursor = 0
  if (data.detail && data.detail.stale) return plain(cursor + "% Grok, last saved")
  var detail = data.detail
  if (!detail || (!todayHot(detail) && !poolHot(detail))) return plain(cursor + "% Grok")
  var extra = ""
  var mult = Number(detail.todayMultiple) || 0
  if (mult >= 1.5) extra += " · " + formatMultiple(mult) + "× usual"
  else if (detail.fastToday) extra += " · fast on"
  if (poolHot(detail)) {
    var pool = Number(detail.poolDaysLeft)
    extra += pool < 0.5 ? " · pool under a day" : " · pool " + Math.max(1, Math.round(pool)) + "d"
  }
  return plain(cursor + "% Grok" + extra)
}

function barValue(data) {
  if (!data || !data.ok) return ""
  var cursor = parseInt(data.cursorPercent, 10)
  if (isNaN(cursor)) cursor = 0
  return plain(cursor + "%", 8)
}

function showTokens(detail) {
  if (!detail || typeof detail !== "object") return false
  return !!(detail.tokensTotal || detail.tokensToday)
}

function twoDigits(n) {
  var v = parseInt(n, 10) || 0
  return (v < 10 ? "0" : "") + v
}

function resetLabel(iso) {
  var text = String(iso || "")
  if (!text) return ""
  var date = new Date(text)
  if (isNaN(date.getTime())) return ""
  var diff = date.getTime() - Date.now()
  if (diff < 36 * 3600 * 1000 && diff > -60000)
    return "Resets " + twoDigits(date.getHours()) + ":" + twoDigits(date.getMinutes())
  var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
  return "Resets " + date.getDate() + " " + months[date.getMonth()]
}

function remainingStageColor(percent, green, blue, orange, red) {
  var left = Number(percent) || 0
  if (left <= 25) return red
  if (left <= 50) return orange
  if (left <= 75) return blue
  return green
}

function daysUntil(iso) {
  var date = new Date(String(iso || ""))
  if (isNaN(date.getTime())) return -1
  var diff = date.getTime() - Date.now()
  if (diff <= 0) return 0
  return Math.ceil(diff / 86400000)
}

// Short reset countdown for a spent 5-hour window. Empty once the reset has passed.
function resetRemainLabel(iso, nowMs) {
  var date = new Date(String(iso || ""))
  if (isNaN(date.getTime())) return ""
  var now = Number(nowMs)
  if (!isFinite(now)) now = Date.now()
  var diff = date.getTime() - now
  if (diff <= 0) return ""
  var totalSec = Math.ceil(diff / 1000)
  if (totalSec >= 48 * 3600) return ""
  var hours = Math.floor(totalSec / 3600)
  var minutes = Math.floor((totalSec % 3600) / 60)
  var seconds = totalSec % 60
  if (hours >= 1)
    return minutes > 0 ? hours + "h " + minutes + "m" : hours + "h"
  if (minutes >= 1)
    return seconds > 0 ? minutes + "m " + seconds + "s" : minutes + "m"
  return Math.max(1, seconds) + "s"
}

function geminiDaysLeft(detail) {
  var rows = detail && Array.isArray(detail.gemini) ? detail.gemini : []
  var i
  for (i = 0; i < rows.length; i++) {
    var row = rows[i]
    if (!row || row.group !== "Gemini" || row.label !== "week") continue
    return daysUntil(row.resetAt)
  }
  return -1
}

function geminiDailyBars(detail, todayColor, dayColor) {
  return dailyBars({ daily: detail && detail.geminiDaily }, todayColor, dayColor)
}

function geminiWeeks(detail) {
  var rows = detail && Array.isArray(detail.gemini) ? detail.gemini : []
  var out = []
  var i
  for (i = 0; i < rows.length; i++) {
    var row = rows[i]
    if (!row || String(row.label || "") !== "week") continue
    var name = plain(row.group || "Gemini", 16)
    if (!name) continue
    var remaining = Number(row.remaining)
    if (isNaN(remaining)) continue
    if (remaining < 0) remaining = 0
    if (remaining > 100) remaining = 100
    out.push({
      label: name,
      remaining: remaining,
      resetLabel: resetLabel(row.resetAt)
    })
  }
  return out
}

function periodLengthDays(detail) {
  var start = new Date(String(detail && detail.usagePeriodStart || ""))
  var end = new Date(String(detail && detail.usagePeriodEnd || ""))
  if (isNaN(start.getTime()) || isNaN(end.getTime()) || end.getTime() <= start.getTime())
    return 7
  var days = Math.round((end.getTime() - start.getTime()) / 86400000)
  return days > 0 ? days : 7
}

function grokDaysLeft(detail, data) {
  var period = daysUntil(detail && detail.usagePeriodEnd)
  if (period >= 0)
    return period
  var total = parseInt(data && data.cycleDaysTotal, 10) || 0
  if (total > 0)
    return cycleDaysLeft(data)
  return -1
}

function grokPeriodDays(detail, data) {
  if (detail && detail.usagePeriodEnd)
    return periodLengthDays(detail)
  var total = parseInt(data && data.cycleDaysTotal, 10) || 0
  return total > 0 ? total : 7
}

function cycleDaysLeft(data) {
  var total = parseInt(data && data.cycleDaysTotal, 10) || 0
  var used = parseInt(data && data.cycleDaysUsed, 10) || 0
  return Math.max(0, total - used)
}

function cycleDaysLeftText(data, loading) {
  if (loading) return "…"
  var left = cycleDaysLeft(data)
  return left === 1 ? "1 day" : left + " days"
}
