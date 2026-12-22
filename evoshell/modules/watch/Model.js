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
      tv: asList(json.tv),
      films: asList(json.films),
      tvCount: Number(json.tvCount) || 0,
      filmCount: Number(json.filmCount) || 0
    }
  } catch (e) {
    return emptyData("Watch library unavailable")
  }
}

function asList(value) {
  if (!value) return []
  if (Array.isArray(value)) return value
  var n = Number(value.length)
  if (!isFinite(n) || n < 0) return []
  var out = []
  for (var i = 0; i < n; i++) out.push(value[i])
  return out
}

function shows(data) {
  return asList(data && data.tv)
}

function films(data) {
  return asList(data && data.films)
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

function entries(node) {
  return asList(node && node.entries)
}

function pathParts(path) {
  var raw = String(path || "").split("/")
  var out = []
  for (var i = 0; i < raw.length; i++) {
    if (raw[i]) out.push(raw[i])
  }
  return out
}

function nodeByPath(data, path) {
  var parts = pathParts(path)
  var node = {
    name: "TV",
    kind: "dir",
    path: "Videos/TV",
    entries: shows(data)
  }
  for (var i = 0; i < parts.length; i++) {
    var list = entries(node)
    var found = null
    for (var j = 0; j < list.length; j++) {
      if (list[j] && list[j].kind === "dir" && String(list[j].name || "") === parts[i]) {
        found = list[j]
        break
      }
    }
    if (!found) return null
    node = found
  }
  return node
}

function parentPath(path) {
  var parts = pathParts(path)
  parts.pop()
  return parts.join("/")
}

function collectFiles(node, out) {
  var list = entries(node)
  var files = out || []
  for (var i = 0; i < list.length; i++) {
    var entry = list[i]
    if (!entry) continue
    if (entry.kind === "file") files.push(entry)
    else if (entry.kind === "dir") collectFiles(entry, files)
  }
  return files
}

function folderDetail(node) {
  var files = collectFiles(node).length
  return files + (files === 1 ? " episode" : " episodes")
}

function entryMatches(entry, query) {
  if (matchesQuery(entry && entry.name, query)) return true
  if (!entry || entry.kind !== "dir") return false
  var kids = entries(entry)
  for (var i = 0; i < kids.length; i++) {
    if (kids[i] && kids[i].kind === "dir" && matchesQuery(kids[i].name, query))
      return true
  }
  var files = collectFiles(entry)
  for (var j = 0; j < files.length; j++) {
    if (matchesQuery(files[j] && files[j].name, query)) return true
  }
  return false
}

function filterShows(data, query) {
  var list = shows(data)
  var q = queryText(query)
  if (!q) return list
  var out = []
  for (var i = 0; i < list.length; i++) {
    if (entryMatches(list[i], q)) out.push(list[i])
  }
  return out
}

function filterEntries(node, query) {
  var list = entries(node)
  var q = queryText(query)
  if (!q) return list
  if (node && matchesQuery(node.name, q)) return list
  var out = []
  var seen = ({})
  for (var i = 0; i < list.length; i++) {
    var entry = list[i]
    if (!entry) continue
    if (entry.kind === "dir" && entryMatches(entry, q)) {
      out.push(entry)
      continue
    }
    if (entry.kind === "file" && matchesQuery(entry.name, q)) {
      seen[String(entry.path || "")] = true
      out.push(entry)
    }
  }
  var files = collectFiles(node)
  for (var j = 0; j < files.length; j++) {
    var file = files[j]
    var path = String(file && file.path || "")
    if (!file || seen[path] || !matchesQuery(file.name, q)) continue
    seen[path] = true
    out.push(file)
  }
  return out
}

function firstEpisode(node) {
  var list = collectFiles(node)
  return list.length ? list[0] : null
}

function filePaths(node) {
  var files = collectFiles(node)
  var out = []
  for (var i = 0; i < files.length; i++) {
    var path = String(files[i] && files[i].path || "")
    if (path) out.push(path)
  }
  return out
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
