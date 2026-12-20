// pkexec's prompt, with its command line between a backtick and a quote. The
// line can hold quotes of its own, so it runs to the last one before " as".
var pkexecPrompt = /^Authentication is (?:needed|required) to run [`']([\s\S]+)[`'] as (?:the super user|user )/i

function promptProgram(message) {
    var match = String(message || "").match(pkexecPrompt)
    return match ? match[1] : ""
}

// pkexec's prompt cuts a command line longer than 80 bytes to its first 38
// and last 37, so one expected whole is cut the same way to match it. This
// counts characters, which are bytes for an ASCII command line.
function promptLine(line) {
    var text = String(line || "")
    return text.length > 80 ? text.slice(0, 38) + " ... " + text.slice(-37) : text
}

function matchesProgram(shown, want) {
    if (!shown || !want) return false
    if (want.charAt(0) === "/") return shown === want || shown === promptLine(want)
    var clean = want.replace(/^\.\//, "")
    var bare = "/" + clean
    if (shown.slice(-bare.length) === bare && shown.slice(0, shown.length - bare.length).indexOf(" ") === -1) return true
    if (shown.length !== 80 || shown.indexOf(" ... ") !== 38) return false
    var head = shown.slice(0, 38)
    var tail = shown.slice(-37)
    if (bare.length < 37 || tail !== bare.slice(-37)) return false
    var wantExe = "/" + clean.split(" ")[0]
    if (head.indexOf(" ") !== -1) return head.split(" ")[0].slice(-wantExe.length) === wantExe
    var lastSlash = head.lastIndexOf("/")
    return lastSlash !== -1 && wantExe.indexOf(head.slice(lastSlash)) === 0
}

// A label a command asked for its next prompt (evo.sys.polkit expect), when
// this prompt is that one: pkexec running the program it named, before the
// label went stale. Empty otherwise.
function expectedLabel(message, expected, nowMs) {
    if (!expected || !expected.label || nowMs > expected.until) return ""
    return matchesProgram(promptProgram(message), String(expected.program || "")) ? String(expected.label) : ""
}

function parseRequester(text) {
    var parts = String(text || "").trim().split("\t")
    if (parts.length < 2) return null
    var mark = parts[0]
    var name = parts[1].trim()
    if (!/^[a-z0-9-]+$/.test(mark) || name === "") return null
    return { mark: mark, name: name, light: parts[2] === "1" }
}

function singleLine(text) {
    return String(text || "").replace(/\s+/g, " ").trim()
}

function authorizationLabel(message, agentName) {
    var text = String(message || "")
    var match = text.match(pkexecPrompt)
    if (match) {
        var name = singleLine(agentName)
        if (name !== "")
            return "Authorize " + name + " to run command"
        return "Authorize running command"
    }
    var clean = singleLine(text)
    match = clean.match(/^Authentication is required to format (.+)$/i)
    if (match) return "Authorize formatting of " + match[1]
    return clean !== "" ? clean : "Authentication is needed..."
}

function luminance(color) {
    if (!color) return 0
    function channel(value) {
        var c = Number(value)
        if (!isFinite(c)) return 0
        return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b)
}

if (typeof module !== "undefined") {
    module.exports = {
        promptProgram: promptProgram,
        promptLine: promptLine,
        matchesProgram: matchesProgram,
        expectedLabel: expectedLabel,
        parseRequester: parseRequester,
        singleLine: singleLine,
        authorizationLabel: authorizationLabel,
        luminance: luminance
    }
}
