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

function displayName(value) {
  return String(value || "").replace(/\.(mkv|mp4|avi|m4v|mpg|mpeg|mov|webm|wmv)$/i, "")
}

function queryText(query) {
  return String(query || "").trim().toLowerCase()
}

function matchesQuery(value, query) {
  var q = queryText(query)
  if (!q) return true
  var raw = String(value || "").toLowerCase()
  var shown = displayName(value).toLowerCase()
  return raw.indexOf(q) !== -1 || shown.indexOf(q) !== -1
}

function filterFilms(data, query) {
  var list = films(data)
  var q = queryText(query)
  if (!q) return list
  var out = []
  for (var i = 0; i < list.length; i++) {
    if (matchesQuery(list[i] && list[i].name, q)) out.push(list[i])
  }
  return out
}

function filterShows(data, query) {
  var list = shows(data)
  var q = queryText(query)
  if (!q) return list
  var out = []
  for (var i = 0; i < list.length; i++) {
    var show = list[i]
    if (matchesQuery(show && show.name, q)) {
      out.push(show)
      continue
    }
    var eps = episodes(show)
    for (var j = 0; j < eps.length; j++) {
      if (matchesQuery(eps[j] && eps[j].name, q)) {
        out.push(show)
        break
      }
    }
  }
  return out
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

function filterEpisodes(show, query) {
  var list = episodes(show)
  var q = queryText(query)
  if (!q) return list
  if (show && matchesQuery(show.name, q)) return list
  var out = []
  for (var i = 0; i < list.length; i++) {
    if (matchesQuery(list[i] && list[i].name, q)) out.push(list[i])
  }
  return out
}

function firstEpisode(show) {
  var list = episodes(show)
  return list.length ? list[0] : null
}

function barTooltip(data, loading) {
  if (loading) return "Watch"
  if (data && data.error) return plain(data.error)
  var tv = Number(data && data.tvCount) || 0
  var films = Number(data && data.filmCount) || 0
  if (tv === 0 && films === 0) return "Watch · library empty"
  return "Watch · " + tv + " TV · " + films + " films"
}

function heroMeta(data, loading, section, showName, query, matchCount) {
  if (loading) return "Loading library"
  if (data && data.ok !== true) return plain(data.error || "Unavailable")
  if (queryText(query)) {
    var n = Number(matchCount) || 0
    return n + (n === 1 ? " match" : " matches")
  }
  if (section === "show") return plain(showName || "TV")
  if (section === "films") return (Number(data.filmCount) || 0) + " films"
  return (Number(data.tvCount) || 0) + " TV · " + (Number(data.filmCount) || 0) + " films"
}
