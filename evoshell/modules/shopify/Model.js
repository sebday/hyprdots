.pragma library
.import qs.commons as Commons
.import "../../commons/NumberFormat.js" as NumberFormat
.import "Normalize.js" as Normalize
.import "DateRange.js" as DateRange

var KPI_ORDER = [
  "revenue", "cos", "sessions", "spend"
]

var CHARTS = {
  revenue: { id: "revenue", label: "revenue", valueKind: "currency" },
  orders: { id: "orders", label: "orders", valueKind: "integer" },
  sessions: { id: "sessions", label: "sessions", valueKind: "integer" },
  cvr: { id: "cvr", label: "conversion rate", valueKind: "percent" },
  aov: { id: "aov", label: "order value", valueKind: "currency" },
  cos: { id: "cos", label: "cost of sale", valueKind: "percent" },
  spend: { id: "spend", label: "ad spend", valueKind: "currency" },
  refunds: { id: "refunds", label: "refunds", valueKind: "currency" }
}

var HIGHER_IS_WORSE = { cos: true, spend: true, refunds: true }

function plain(value, maxLen) { return Normalize.plain(value, maxLen) }
function finite(v) { return Normalize.finite(v) }
function pickColor(hex, fallback) { return Normalize.pickColor(hex, fallback) }
function sanitizeColors(raw) { return Normalize.sanitizeColors(raw) }
function storeColor(key, index, colors, fallback) { return Normalize.storeColor(key, index, colors, fallback) }
function parseSnapshot(raw) { return Normalize.parseSnapshot(raw) }
function asPayload(p) { return Normalize.asPayload(p) }
function isoToday() { return DateRange.isoToday() }

function currency(p) {
  var payload = asPayload(p)
  return payload.symbol || "£"
}

function commaInt(n) {
  return NumberFormat.formatIntCommas(n)
}

function formatRevenue(val, symbol) {
  return Commons.Format.formatRevenue(val, symbol)
}

function formatMoney(val, symbol) {
  if (val === null || val === undefined || !isFinite(val) || val <= 0) return "—"
  return formatRevenue(val, symbol)
}

function formatPct(val) {
  if (val === null || val === undefined || !isFinite(val)) return "—"
  return (val * 100).toFixed(1) + "%"
}

function formatInt(n) {
  var v = finite(n)
  if (!isFinite(v)) v = 0
  return commaInt(v)
}

function formatRefund(val, symbol) {
  var n = finite(val)
  if (!isFinite(n)) return "—"
  return formatRevenue(n, symbol)
}

function formatAov(detail, symbol) {
  if (!detail || !detail.orders) return "—"
  return formatRevenue(detail.revenue / detail.orders, symbol)
}

function formatDay(dateStr) {
  var text = String(dateStr || "").replace(/^\s+|\s+$/g, "")
  var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(text)
  if (!m) return ""
  var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
  var month = parseInt(m[2], 10)
  var day = parseInt(m[3], 10)
  if (month < 1 || month > 12 || day < 1 || day > 31) return ""
  return months[month - 1] + " " + day
}

function dashIfEmpty(s) {
  var text = String(s || "").replace(/^\s+|\s+$/g, "")
  if (!text || text === "—") return "—"
  return plain(text, 16)
}

function kpiHeroMeta(detail) {
  if (!detail) return ""
  var date = String(detail.date || "")
  var cal = String(detail.calendarDate || "")
  if (date && cal && date !== cal) {
    var label = formatDay(date)
    if (label) return "As of " + label
  }
  return ""
}

function metricById(id) {
  return CHARTS[id] || CHARTS.revenue
}

function barsFor(payload, id) {
  var p = asPayload(payload)
  if (id === "orders") return p.orderBars
  if (id === "sessions") return p.sessionBars
  if (id === "cvr") return p.cvrBars
  if (id === "aov") return p.aovBars
  if (id === "cos") return p.cosBars
  if (id === "spend") return p.spendBars
  if (id === "refunds") return p.refundBars || []
  return p.bars
}

function prevBarsFor(payload, id) {
  var p = asPayload(payload)
  var prev = p.prevDaily || Normalize.emptyPrevDaily()
  if (id === "orders") return prev.orders
  if (id === "sessions") return prev.sessions
  if (id === "cvr") return prev.cvr
  if (id === "aov") return prev.aov
  if (id === "cos") return prev.cos
  if (id === "spend") return prev.spend
  if (id === "refunds") return prev.refunds || []
  return prev.revenue
}

function utcDay(dateStr) {
  var match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dateStr || ""))
  if (!match) return NaN
  return Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]))
}

function weekdayAlign(current, previous) {
  var prev = (previous || []).slice()
  prev.sort(function(a, b) {
    return String(a && a.date || "").localeCompare(String(b && b.date || ""))
  })
  var out = []
  if (!current || !current.length || !prev.length) return out
  var currentStart = utcDay(current[0] && current[0].date)
  var prevStart = utcDay(prev[0] && prev[0].date)
  if (!isFinite(currentStart) || !isFinite(prevStart)) return out
  var shift = (new Date(currentStart).getUTCDay() - new Date(prevStart).getUTCDay() + 7) % 7
  for (var i = 0; i < current.length; i++) {
    var src = prev[i + shift]
    var value = src && typeof src.value === "number" ? src.value : null
    out.push({ date: current[i] && current[i].date || "", value: value })
  }
  return out
}

function compareBarsFor(payload, id) {
  return weekdayAlign(barsFor(payload, id), prevBarsFor(payload, id))
}

function seriesSum(series) {
  var total = 0
  var seen = false
  for (var i = 0; i < (series || []).length; i++) {
    var v = series[i] && series[i].value
    if (typeof v !== "number" || !isFinite(v)) continue
    total += v
    seen = true
  }
  return seen ? total : null
}

function ratio(a, b) {
  if (a === null || b === null || !isFinite(a) || !isFinite(b) || b <= 0) return null
  return a / b
}

// Period totals. The prior period is summed from prevDaily where the API has
// no total of its own.
function periodTotals(p, previous) {
  var period = p.period
  var prev = p.prevDaily || Normalize.emptyPrevDaily()
  if (!previous) {
    return {
      revenue: period.revenue,
      orders: period.orders,
      sessions: period.sessions,
      spend: period.spend,
      refunds: period.refunds
    }
  }
  // The today cards do not use this. Their vs line is one day, seven days back.
  if (showsToday(p)) {
    return {
      revenue: seriesSum(prev.revenue),
      orders: seriesSum(prev.orders),
      sessions: seriesSum(prev.sessions),
      spend: seriesSum(prev.spend),
      refunds: seriesSum(prev.refunds)
    }
  }
  return {
    revenue: period.prevRevenue > 0 ? period.prevRevenue : seriesSum(prev.revenue),
    orders: seriesSum(prev.orders),
    sessions: seriesSum(prev.sessions),
    spend: seriesSum(prev.spend),
    refunds: period.prevRefunds !== null ? period.prevRefunds : seriesSum(prev.refunds)
  }
}

function periodValue(p, metricId, previous) {
  var t = periodTotals(p, previous)
  if (metricId === "aov") return ratio(t.revenue, t.orders)
  if (metricId === "cos") return ratio(t.spend, t.revenue)
  if (metricId === "cvr") return ratio(t.orders, t.sessions)
  var v = t[metricId]
  return typeof v === "number" && isFinite(v) ? v : null
}

function chartSource(payload, metricId, previous) {
  var p = asPayload(payload)
  return showsToday(p) ? comparisonValue(p, metricId, previous) : periodValue(p, metricId, previous)
}

function chartFigure(payload, metricId) {
  var p = asPayload(payload)
  var value = chartSource(p, metricId, false)
  return value === null ? "—" : formatSeriesValue(metricId, value, currency(p))
}

function chartCompare(payload, metricId) {
  var p = asPayload(payload)
  var previous = chartSource(p, metricId, true)
  return previous === null ? "" : versusText(formatSeriesValue(metricId, previous, currency(p)))
}

function chartChange(payload, metricId) {
  var p = asPayload(payload)
  var delta = pctDelta(chartSource(p, metricId, false), chartSource(p, metricId, true))
  return { text: formatDelta(delta), tone: toneOf(delta, HIGHER_IS_WORSE[metricId] === true) }
}

function toneOf(delta, higherIsWorse) {
  if (delta === null || !isFinite(delta) || Math.round(delta) === 0) return "flat"
  return (higherIsWorse ? delta > 0 : delta < 0) ? "down" : "up"
}

function rangeText(series) {
  if (!series || !series.length) return ""
  var first = formatDay(series[0] && series[0].date)
  var last = formatDay(series[series.length - 1] && series[series.length - 1].date)
  if (!first || !last) return ""
  return first === last ? first : first + " – " + last
}

function chartRanges(payload, metricId) {
  var p = asPayload(payload)
  var prev = (prevBarsFor(p, metricId) || []).slice()
  prev.sort(function(a, b) {
    return String(a && a.date || "").localeCompare(String(b && b.date || ""))
  })
  return { current: rangeText(barsFor(p, metricId)), previous: rangeText(prev) }
}

// Short axis labels: £12k, 1.2k, 3.5%.
function axisValue(metricId, value, symbol) {
  if (typeof value !== "number" || !isFinite(value)) return ""
  var kind = metricById(metricId).valueKind
  if (kind === "percent") {
    var pct = value * 100
    return (pct >= 10 ? String(Math.round(pct)) : trimZero(pct.toFixed(1))) + "%"
  }
  var abs = Math.abs(value)
  var text
  if (abs >= 1e6) text = trimZero((value / 1e6).toFixed(1)) + "M"
  else if (abs >= 1e3) text = trimZero((value / 1e3).toFixed(abs >= 1e4 ? 0 : 1)) + "k"
  else text = String(Math.round(value))
  return kind === "currency" ? (symbol || "£") + text : text
}

function trimZero(s) {
  return String(s).replace(/\.0$/, "")
}

// Rounds the axis top up to a tidy step for `ticks` gridlines.
function niceCeil(value, ticks) {
  if (!(value > 0)) return ticks
  var raw = (value * 1.05) / ticks
  var exp = Math.floor(Math.log(raw) / Math.LN10)
  var fraction = raw / Math.pow(10, exp)
  var steps = [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]
  var nice = 10
  for (var i = 0; i < steps.length; i++) {
    if (fraction <= steps[i]) { nice = steps[i]; break }
  }
  return nice * Math.pow(10, exp) * ticks
}

function metricClickable(payload, id) {
  var p = asPayload(payload)
  if (!p.ok) return false
  if (KPI_ORDER.indexOf(id) < 0) return false
  return barsFor(p, id).length > 0
}

function nextMetric(payload, current, dir) {
  var step = dir === 0 || dir === undefined ? 1 : dir
  var idx = 0
  for (var i = 0; i < KPI_ORDER.length; i++) {
    if (KPI_ORDER[i] === current) { idx = i; break }
  }
  var n = KPI_ORDER.length
  for (var j = 0; j < n; j++) {
    idx = (idx + step + n) % n
    if (metricClickable(payload, KPI_ORDER[idx])) return KPI_ORDER[idx]
  }
  return current
}

function formatSeriesValue(id, value, cur) {
  if (typeof value !== "number" || !isFinite(value)) return ""
  if (id === "revenue" || id === "spend" || id === "refunds" || id === "aov")
    return formatRevenue(value, cur)
  if (id === "orders" || id === "sessions") return formatInt(value)
  if (id === "cvr" || id === "cos") return formatPct(value)
  return ""
}

function versusText(formatted) {
  if (!formatted) return ""
  return "vs " + formatted
}

function todayPoint(detail, id) {
  if (!detail || !detail.date) return null
  if (id === "revenue") return detail.revenue
  if (id === "orders") return detail.orders
  if (id === "sessions") return detail.sessions
  if (id === "spend") return detail.spend
  if (id === "cvr") return detail.cvr
  if (id === "aov") return detail.orders ? detail.revenue / detail.orders : null
  if (id === "cos") {
    if (!detail.revenue || detail.spend === null || detail.spend === undefined) return null
    return detail.spend / detail.revenue
  }
  if (id === "refunds") return Normalize.finiteOrNull(detail.refunds)
  return null
}

function withToday(series, detail, id) {
  var value = todayPoint(detail, id)
  var base = series ? series.slice() : []
  if (value === null || !isFinite(value) || !detail || !detail.date) return base
  if (base.length && base[base.length - 1] && base[base.length - 1].date === detail.date) return base
  base.push({ date: detail.date, value: value })
  return base
}

function showsToday(payload) {
  var p = asPayload(payload)
  if (p.period.days !== 1) return false
  var today = String(p.today.calendarDate || "")
  if (today === "" || String(p.today.date || "") !== today) return false
  var bars = p.bars || []
  if (!bars.length) return false
  return String(bars[bars.length - 1] && bars[bars.length - 1].date || "") === today
}

function pointOnDate(series, date) {
  if (!date) return null
  var rows = series || []
  for (var i = 0; i < rows.length; i++) {
    if (!rows[i] || rows[i].date !== date) continue
    var v = rows[i].value
    return typeof v === "number" && isFinite(v) ? v : null
  }
  return null
}

// Last 7 days against the previous 7. The chart uses this. Card headlines do not.
function comparisonValue(p, id, previous) {
  var revenue = seriesSum(previous ? prevBarsFor(p, "revenue") : barsFor(p, "revenue"))
  var orders = seriesSum(previous ? prevBarsFor(p, "orders") : barsFor(p, "orders"))
  var sessions = seriesSum(previous ? prevBarsFor(p, "sessions") : barsFor(p, "sessions"))
  var spend = seriesSum(previous ? prevBarsFor(p, "spend") : barsFor(p, "spend"))
  var refunds = seriesSum(previous ? prevBarsFor(p, "refunds") : barsFor(p, "refunds"))
  if (id === "aov") return ratio(revenue, orders)
  if (id === "cos") return ratio(spend, revenue)
  if (id === "cvr") return ratio(orders, sessions)
  if (id === "revenue") return revenue
  if (id === "orders") return orders
  if (id === "sessions") return sessions
  if (id === "spend") return spend
  if (id === "refunds") return refunds
  return null
}

function kpiCells(payload, metricId) {
  var p = asPayload(payload)
  if (!p.ok) return []
  if (showsToday(p)) return todayKpiCells(p, metricId)
  return periodKpiCells(p, metricId)
}

function periodKpiCells(payload, metricId) {
  var p = asPayload(payload)
  var cur = currency(p)
  var specs = [
    ["revenue", "Revenue"],
    ["cos", "Cost of sales"],
    ["sessions", "Sessions"],
    ["spend", "Ad spend"]
  ]
  var out = []
  for (var i = 0; i < specs.length; i++) {
    var id = specs[i][0]
    var current = periodValue(p, id, false)
    var previous = periodValue(p, id, true)
    var delta = pctDelta(current, previous)
    out.push({
      id: id,
      label: specs[i][1],
      value: current === null ? "—" : formatSeriesValue(id, current, cur),
      compare: previous === null ? "" : versusText(formatSeriesValue(id, previous, cur)),
      spark: sparkValues(barsFor(p, id)),
      priorSpark: sparkValues(compareBarsFor(p, id), true),
      delta: formatDelta(delta),
      tone: toneOf(delta, HIGHER_IS_WORSE[id] === true),
      selected: false,
      clickable: false
    })
  }
  return out
}

function todayKpiCells(payload, metricId) {
  var p = asPayload(payload)
  if (!p.ok) return []
  var cur = currency(p)
  var d = p.today
  var specs = [
    ["revenue", "Revenue", formatRevenue(d.revenue, cur)],
    ["cos", "Cost of sales", dashIfEmpty(d.cos)],
    ["sessions", "Sessions", formatInt(d.sessions)],
    ["spend", "Ad spend", formatMoney(d.spend, cur)]
  ]
  var ago = DateRange.addDays(String(d.date || ""), -7)
  var out = []
  for (var i = 0; i < specs.length; i++) {
    var spec = specs[i]
    var current = todayPoint(d, spec[0])
    var previous = pointOnDate(prevBarsFor(p, spec[0]), ago)
    if (previous === null && d.prev && typeof d.prev === "object") {
      var fallback = d.prev[spec[0]]
      if (typeof fallback === "number" && isFinite(fallback)) previous = fallback
    }
    var delta = pctDelta(current, previous)
    var compare = previous === null ? "" : versusText(formatSeriesValue(spec[0], previous, cur))
    out.push({
      id: spec[0],
      label: spec[1],
      value: spec[2],
      compare: compare,
      spark: sparkValues(barsFor(p, spec[0])),
      priorSpark: sparkValues(compareBarsFor(p, spec[0]), true),
      delta: formatDelta(delta),
      tone: toneOf(delta, HIGHER_IS_WORSE[spec[0]] === true),
      selected: false,
      clickable: false
    })
  }
  return out
}

function pctDelta(current, previous) {
  if (previous === null || previous === undefined || !isFinite(previous)) return null
  if (Math.abs(previous) < 1e-9) return null
  if (!isFinite(current)) return null
  return ((current - previous) / previous) * 100
}

function formatDelta(delta) {
  if (delta === null || !isFinite(delta)) return ""
  var rounded = Math.round(delta)
  if (rounded === 0) return "0%"
  return (rounded > 0 ? "+" : "") + rounded + "%"
}

// keepGaps leaves missing points as null so a line can skip them.
function sparkValues(series, keepGaps) {
  if (!series || !series.length) return []
  var out = []
  for (var i = 0; i < series.length; i++) {
    var v = series[i] && series[i].value
    out.push(typeof v === "number" && isFinite(v) ? v : (keepGaps ? null : 0))
  }
  return out
}

function chartTitle(payload, metricId) {
  return "Daily " + metricById(metricId).label
}

function sanitizeDays(raw) {
  if (!raw || !raw.length) return []
  var out = []
  for (var i = 0; i < raw.length; i++) {
    var row = raw[i] || {}
    var date = plain(row.date, 10)
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) continue
    out.push({
      date: date,
      installs: Math.max(0, Math.round(finite(row.installs) || 0)),
      uninstalls: Math.max(0, Math.round(finite(row.uninstalls) || 0)),
      errors: Math.max(0, Math.round(finite(row.errors) || 0))
    })
  }
  return out
}

function countLabel(n, singular, plural) {
  var rounded = Math.round(finite(n) || 0)
  return commaInt(rounded) + " " + (rounded === 1 ? singular : plural)
}

function monitorDelta(value, previous, higherIsWorse) {
  var current = Math.round(finite(value) || 0)
  var prior = Math.round(finite(previous) || 0)
  var delta = pctDelta(current, prior)
  var tone = toneOf(delta, higherIsWorse === true)
  // A zero baseline has no percent, but the count still moved.
  if (tone === "flat" && current !== prior) {
    var rose = current > prior
    tone = (higherIsWorse === true ? !rose : rose) ? "up" : "down"
  }
  return {
    tone: tone,
    delta: formatDelta(delta),
    compare: versusText(commaInt(prior))
  }
}

function monitorCard(id, label, value, delta, tone, section, unit, compare) {
  return {
    id: id,
    section: section,
    label: label,
    value: value,
    unit: unit || "",
    delta: delta || "",
    compare: compare || "",
    spark: [],
    priorSpark: [],
    tone: tone || "flat",
    selected: false,
    clickable: true
  }
}

function usageCard(id, label, used, limit, windowKind, section, change) {
  var has = typeof used === "number" && isFinite(used)
  var note = ""
  if (!change && has && typeof limit === "number" && isFinite(limit))
    note = "of " + commaInt(Math.round(limit)) + (windowKind === "today" ? " today" : "")
  return {
    id: id,
    section: section,
    label: label,
    value: has ? commaInt(Math.round(used)) : "\u2014",
    delta: change ? change.delta : "",
    compare: change ? change.compare : note,
    spark: [],
    priorSpark: [],
    tone: change ? change.tone : "flat",
    selected: false,
    clickable: true
  }
}

// Apps and Scraping figures for the right-hand column. Raw counts come from monitor-status.
function monitorSections(raw) {
  var data = raw && typeof raw === "object" ? raw : {}
  var apps = data.apps || {}
  var scraping = data.scraping || {}
  var shops = finite(apps.shops) || 0
  var installs = finite(apps.installs) || 0
  var shopDelta = monitorDelta(shops, apps.shopsThen, false)
  var uninstallDelta = monitorDelta(apps.uninstalls, apps.uninstallsPrev, true)
  var errorDelta = monitorDelta(apps.errors, apps.errorsPrev, true)
  var failures = Math.round(finite(scraping.failures) || 0)
  var failureDelta = monitorDelta(failures, scraping.failuresPrev, true)
  var ebayDelta = monitorDelta(scraping.ebayUsed, scraping.ebayPrev, true)
  var checkerFailures = scraping.checkerFailures
  var checkerKnown = typeof checkerFailures === "number" && isFinite(checkerFailures)
  var checkerCount = checkerKnown ? Math.round(checkerFailures) : null
  var checkerLast = plain(scraping.checkerLastRun, 32)
  var checkerNote = checkerLast.length >= 16 ? "last " + checkerLast.slice(11, 16) : ""
  var scraped = finite(scraping.scraped)
  return {
    ok: data.ok === true,
    error: plain(data.error, 180),
    appsPill: countLabel(installs, "install", "installs"),
    appsRange: "last 7 days",
    days: sanitizeDays(apps.days),
    scrapingPill: isFinite(scraped) ? countLabel(scraped, "URL", "URLs") : "",
    scrapingRange: "last 7 days",
    apps: [
      monitorCard("liveShops", "Active shops",
        commaInt(Math.round(shops)),
        shopDelta.delta, shopDelta.tone, "apps", shops === 1 ? "shop" : "shops", shopDelta.compare),
      monitorCard("apps", "Apps", commaInt(Math.round(finite(apps.monitored) || 0)), "Monitored", "flat", "apps"),
      monitorCard("uninstalls", "Uninstalls", commaInt(Math.round(finite(apps.uninstalls) || 0)),
        uninstallDelta.delta, uninstallDelta.tone, "apps", "", uninstallDelta.compare),
      monitorCard("errors", "Errors", commaInt(Math.round(finite(apps.errors) || 0)),
        errorDelta.delta, errorDelta.tone, "apps", "", errorDelta.compare)
    ],
    scraping: [
      monitorCard("failures", "Failures", String(failures),
        failureDelta.delta, failureDelta.tone, "scraping", "", failureDelta.compare),
      monitorCard("checker", "Checker", checkerCount == null ? "\u2014" : String(checkerCount),
        "", checkerCount ? "down" : "flat", "scraping", "", checkerNote),
      usageCard("ebay", "eBay API", scraping.ebayUsed, scraping.ebayLimit, scraping.ebayWindow || "today", "scraping", ebayDelta),
      usageCard("bee", "ScrapingBee", scraping.beeUsed, scraping.beeLimit, scraping.beeWindow || "cycle", "scraping")
    ]
  }
}

function monitorUrl(id) {
  if (id === "liveShops") return "https://monitor.day.technology/apps#liveShops"
  if (id === "apps") return "https://monitor.day.technology/apps#apps"
  if (id === "uninstalls") return "https://monitor.day.technology/apps#uninstalls"
  if (id === "errors") return "https://monitor.day.technology/apps#errors"
  if (id === "failures") return "https://monitor.day.technology/scraping#open-failures"
  if (id === "checker") return "https://monitor.day.technology/scraping#open-checker"
  if (id === "ebay") return "https://monitor.day.technology/scraping#open-ebay"
  if (id === "bee") return "https://monitor.day.technology/scraping#open-bee"
  return "https://monitor.day.technology/scraping"
}

