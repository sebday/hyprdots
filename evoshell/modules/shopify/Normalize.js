.pragma library
.import "../../commons/TextUtil.js" as TextUtil

var MAX_STORES = 16
var MAX_BARS = 400
var MAX_TEXT = 80

var STORE_COLOR_NAMES = { TGS: "blue", IN: "bright_green" }
// Bed for The Good Sheet, home-and-thermometer for Insulation Nation.
var STORE_ICONS = { TGS: "󰋣", IN: "󰽔" }
var STORE_COLOR_FALLBACK = ["cyan", "bright_green", "blue", "yellow", "magenta"]
var COLOR_KEYS = [
  "cyan", "bright_green", "blue", "yellow", "magenta",
  "muted", "foreground", "bright_foreground", "background"
]

function plain(value, maxLen) { return TextUtil.plain(value, maxLen || MAX_TEXT) }

function finite(v) {
  if (typeof v === "boolean" || v === null || v === undefined) return NaN
  if (typeof v === "string") {
    if (v.length === 0 || v.length > 32) return NaN
    if (!/^-?\d+(\.\d+)?$/.test(v)) return NaN
  } else if (typeof v !== "number") {
    return NaN
  }
  var n = typeof v === "number" ? v : Number(v)
  if (!isFinite(n) || Math.abs(n) > 1e12) return NaN
  return n
}

function finiteOrNull(v) {
  if (v === null || v === undefined || v === "") return null
  var n = finite(v)
  return isFinite(n) ? n : null
}

function intOf(v) {
  var n = finite(v)
  if (!isFinite(n)) return 0
  return Math.round(n)
}

function pickColor(hex, fallback) {
  if (typeof hex === "string" && /^#[0-9A-Fa-f]{6}$/.test(hex)) return hex
  return fallback
}

function sanitizeColors(raw) {
  var out = {}
  if (!raw || typeof raw !== "object") return out
  for (var i = 0; i < COLOR_KEYS.length; i++) {
    var key = COLOR_KEYS[i]
    var hex = pickColor(raw[key], "")
    if (hex) out[key] = hex
  }
  return out
}

function storeIcon(key) {
  var k = String(key || "").toUpperCase().replace(/^\s+|\s+$/g, "")
  return STORE_ICONS[k] || ""
}

function storeColor(key, index, colors, fallback) {
  var k = String(key || "").toUpperCase().replace(/^\s+|\s+$/g, "")
  var name = STORE_COLOR_NAMES[k]
  if (!name) {
    var i = parseInt(index, 10)
    if (!isFinite(i) || i < 0) i = 0
    name = STORE_COLOR_FALLBACK[i % STORE_COLOR_FALLBACK.length]
  }
  return pickColor(colors && colors[name], fallback)
}

function emptyChannels() {
  return {
    paid: 0, organic: 0, direct: 0, email: 0,
    prevPaid: null, prevOrganic: null, prevDirect: null, prevEmail: null
  }
}

function emptyChannelBars() {
  return { paid: [], organic: [], direct: [], email: [] }
}

function emptyPrevDaily() {
  return {
    revenue: [], orders: [], sessions: [], spend: [],
    cvr: [], aov: [], cos: [], refunds: []
  }
}

function emptyPayload() {
  return {
    ok: false,
    error: "No data",
    symbol: "£",
    today: { date: "", calendarDate: "", revenue: 0, orders: 0, sessions: 0, cos: "", spend: null, cvr: null, refunds: null, prev: null },
    period: { days: 0, revenue: 0, prevRevenue: 0, orders: 0, sessions: 0, spend: 0, refunds: null, prevRefunds: null },
    channels: emptyChannels(),
    channelBars: emptyChannelBars(),
    prevDaily: emptyPrevDaily(),
    month: { forecastRevenue: 0 },
    bars: [],
    orderBars: [],
    sessionBars: [],
    spendBars: [],
    cvrBars: [],
    aovBars: [],
    cosBars: [],
    refundBars: []
  }
}

function dateOf(v) {
  var text = plain(v, 32)
  return /^\d{4}-\d{2}-\d{2}$/.test(text) ? text : ""
}

function barsOf(list) {
  if (!Array.isArray(list)) return []
  if (list.length > MAX_BARS) return null
  var out = []
  for (var i = 0; i < list.length; i++) {
    var b = list[i]
    if (!b || typeof b !== "object") continue
    var value = finite(b.value)
    if (!isFinite(value) || value < 0) value = 0
    out.push({ date: dateOf(b.date), value: value })
  }
  return out
}

function normalizePayload(json) {
  var empty = emptyPayload()
  if (!json || typeof json !== "object" || Array.isArray(json)) return empty

  var bars = barsOf(json.bars)
  var orderBars = barsOf(json.orderBars)
  var sessionBars = barsOf(json.sessionBars)
  var spendBars = barsOf(json.spendBars)
  var cvrBars = barsOf(json.cvrBars)
  var aovBars = barsOf(json.aovBars)
  var cosBars = barsOf(json.cosBars)
  var refundBars = barsOf(json.refundBars)
  if (!bars || !orderBars || !sessionBars || !spendBars || !cvrBars || !aovBars || !cosBars || !refundBars)
    return empty

  var today = json.todayDetail && typeof json.todayDetail === "object" ? json.todayDetail : {}
  var period = json.period && typeof json.period === "object" ? json.period : {}
  var channelBarsIn = json.channelBars && typeof json.channelBars === "object" ? json.channelBars : {}
  var paidBars = barsOf(channelBarsIn.paid)
  var organicBars = barsOf(channelBarsIn.organic)
  var directBars = barsOf(channelBarsIn.direct)
  var emailBars = barsOf(channelBarsIn.email)
  if (!paidBars || !organicBars || !directBars || !emailBars) return empty

  var prevIn = json.prevDaily && typeof json.prevDaily === "object" ? json.prevDaily : {}
  var prevRevenue = barsOf(prevIn.revenue)
  var prevOrders = barsOf(prevIn.orders)
  var prevSessions = barsOf(prevIn.sessions)
  var prevSpend = barsOf(prevIn.spend)
  var prevCvr = barsOf(prevIn.cvr)
  var prevAov = barsOf(prevIn.aov)
  var prevCos = barsOf(prevIn.cos)
  var prevRefunds = barsOf(prevIn.refunds)
  if (!prevRevenue || !prevOrders || !prevSessions || !prevSpend || !prevCvr || !prevAov || !prevCos || !prevRefunds)
    return empty

  var channels = json.channels && typeof json.channels === "object" ? json.channels : {}
  var month = json.month && typeof json.month === "object" ? json.month : {}
  var days = intOf(period.days)
  if (days < 0) days = 0
  if (days > 366) days = 366

  var symbol = plain(json.symbol, 4)
  if (!symbol) symbol = "£"

  var todayPrev = today.prev && typeof today.prev === "object" ? {
    revenue: finiteOrNull(today.prev.revenue),
    orders: finiteOrNull(today.prev.orders),
    sessions: finiteOrNull(today.prev.sessions),
    spend: finiteOrNull(today.prev.spend),
    refunds: finiteOrNull(today.prev.refunds),
    cos: finiteOrNull(today.prev.cos),
    cvr: finiteOrNull(today.prev.cvr),
    aov: finiteOrNull(today.prev.aov)
  } : null

  var payload = {
    ok: false,
    error: "",
    symbol: symbol,
    today: {
      date: dateOf(today.date),
      calendarDate: dateOf(today.calendarDate),
      revenue: finite(today.revenue) || 0,
      orders: Math.max(0, intOf(today.orders)),
      sessions: Math.max(0, intOf(today.sessions)),
      cos: plain(today.cos, 16),
      spend: finiteOrNull(today.spend),
      cvr: finiteOrNull(today.cvr),
      refunds: finiteOrNull(today.refunds),
      prev: todayPrev
    },
    period: {
      days: days,
      revenue: finite(period.revenue) || 0,
      prevRevenue: finite(period.prevRevenue) || 0,
      orders: Math.max(0, intOf(period.orders)),
      sessions: Math.max(0, intOf(period.sessions)),
      spend: finite(period.spend) || 0,
      refunds: finiteOrNull(period.refunds),
      prevRefunds: finiteOrNull(period.prevRefunds)
    },
    channels: {
      paid: Math.max(0, finite(channels.paid) || 0),
      organic: Math.max(0, finite(channels.organic) || 0),
      direct: Math.max(0, finite(channels.direct) || 0),
      email: Math.max(0, finite(channels.email) || 0),
      prevPaid: finiteOrNull(channels.prevPaid),
      prevOrganic: finiteOrNull(channels.prevOrganic),
      prevDirect: finiteOrNull(channels.prevDirect),
      prevEmail: finiteOrNull(channels.prevEmail)
    },
    channelBars: {
      paid: paidBars,
      organic: organicBars,
      direct: directBars,
      email: emailBars
    },
    prevDaily: {
      revenue: prevRevenue,
      orders: prevOrders,
      sessions: prevSessions,
      spend: prevSpend,
      cvr: prevCvr,
      aov: prevAov,
      cos: prevCos,
      refunds: prevRefunds
    },
    month: { forecastRevenue: Math.max(0, finite(month.forecastRevenue) || 0) },
    bars: bars,
    orderBars: orderBars,
    sessionBars: sessionBars,
    spendBars: spendBars,
    cvrBars: cvrBars,
    aovBars: aovBars,
    cosBars: cosBars,
    refundBars: refundBars
  }

  var revenue = finite(json.revenue) || 0
  var orders = intOf(json.orders)
  payload.ok = payload.today.date !== "" || payload.bars.length > 0 || revenue !== 0 || orders !== 0
  if (!payload.ok) {
    var err = plain(json.text || json.label || "No data", 160)
    payload.error = err || "No data"
  }
  return payload
}

function storeKeyOk(key) {
  if (key === "__proto__" || key === "constructor" || key === "prototype") return false
  return /^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/.test(key)
}

function parseSnapshot(raw) {
  var text = String(raw || "").replace(/^\s+|\s+$/g, "")
  var empty = { stores: [], payloads: {} }
  if (!text) return empty
  var json
  try { json = JSON.parse(text) } catch (e) { return empty }
  if (!json || typeof json !== "object" || Array.isArray(json)) return empty

  var list = Array.isArray(json.stores) ? json.stores : []
  if (list.length > MAX_STORES) return empty
  var stores = []
  for (var i = 0; i < list.length; i++) {
    var entry = list[i] || {}
    var key = plain(entry.key, 64).replace(/^\s+|\s+$/g, "")
    if (!storeKeyOk(key)) continue
    var title = plain(entry.title || key, MAX_TEXT).replace(/^\s+|\s+$/g, "")
    stores.push({ key: key, title: title || key })
  }

  var src = json.payloads && typeof json.payloads === "object" && !Array.isArray(json.payloads)
    ? json.payloads : {}
  var payloads = {}
  for (var s = 0; s < stores.length; s++) {
    var storeKey = stores[s].key
    payloads[storeKey] = Object.prototype.hasOwnProperty.call(src, storeKey)
      ? normalizePayload(src[storeKey])
      : emptyPayload()
  }
  return { stores: stores, payloads: payloads }
}

function asPayload(p) {
  if (!p || typeof p !== "object" || !Array.isArray(p.bars)) return emptyPayload()
  return p
}
