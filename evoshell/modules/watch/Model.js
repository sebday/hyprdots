.pragma library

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

function emptyData(error) {
  return {
    ok: false,
    error: String(error || ""),
    tv: [],
    films: [],
    tvCount: 0,
    filmCount: 0
  }
}

function parsePayload(raw) {
  var text = String(raw || "").trim()
  if (!text) return emptyData("Watch library unavailable")
  try {
    var json = JSON.parse(text)
    if (!json || typeof json !== "object") return emptyData("Watch library unavailable")
    return {
      ok: json.ok === true,
      error: String(json.error || ""),
      tv: Array.isArray(json.tv) ? json.tv : [],
      films: Array.isArray(json.films) ? json.films : [],
      tvCount: Number(json.tvCount) || 0,
      filmCount: Number(json.filmCount) || 0
    }
  } catch (e) {
    return emptyData("Watch library unavailable")
  }
}

function shows(data) {
  return data && Array.isArray(data.tv) ? data.tv : []
}

function films(data) {
  return data && Array.isArray(data.films) ? data.films : []
}

function showByName(data, name) {
  var list = shows(data)
  var want = String(name || "")
  for (var i = 0; i < list.length; i++) {
    if (String(list[i].name || "") === want) return list[i]
  }
  return null
}

function episodes(show) {
  return show && Array.isArray(show.episodes) ? show.episodes : []
}

function barTooltip(data, loading) {
  if (loading) return "Watch"
  if (data && data.error) return plain(data.error)
  var tv = Number(data && data.tvCount) || 0
  var films = Number(data && data.filmCount) || 0
  if (tv === 0 && films === 0) return "Watch · library empty"
  return "Watch · " + tv + " TV · " + films + " films"
}

function heroMeta(data, loading, section, showName) {
  if (loading) return "Loading library"
  if (data && data.ok !== true) return plain(data.error || "Unavailable")
  if (section === "show") return plain(showName || "TV")
  if (section === "films") return (Number(data.filmCount) || 0) + " films"
  return (Number(data.tvCount) || 0) + " TV · " + (Number(data.filmCount) || 0) + " films"
}
