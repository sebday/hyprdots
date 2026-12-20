#!/usr/bin/env bash
# Check the polkit prompt parser and the process-tree lookup.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
model="$root/evoshell/modules/polkit/PolkitModel.js"
requester_py="$root/evoshell/modules/polkit/requester.py"

fail() {
    echo "polkit-test: $*" >&2
    exit 1
}

pass() {
    echo "ok  $*"
}

command -v node >/dev/null 2>&1 || fail "node is required"
command -v python3 >/dev/null 2>&1 || fail "python3 is required"

node - "$model" <<'JS'
const modelPath = process.argv[2]
const polkit = require(modelPath)

function assertEqual(actual, expected, message) {
  if (actual !== expected) {
    console.error("polkit-test: " + message)
    console.error("  expected: " + JSON.stringify(expected))
    console.error("  actual:   " + JSON.stringify(actual))
    process.exit(1)
  }
}

function assert(cond, message) {
  if (!cond) {
    console.error("polkit-test: " + message)
    process.exit(1)
  }
}

const pacman = "Authentication is needed to run `/usr/bin/pacman' as the super user"
assertEqual(polkit.authorizationLabel(pacman, ""), "Authorize running command", "unlabelled pkexec heading")
assertEqual(polkit.authorizationLabel(pacman, "Grok"), "Authorize Grok to run command", "agent pkexec heading")
assertEqual(polkit.promptProgram(pacman), "/usr/bin/pacman", "prompt names the program")
assertEqual(
  polkit.promptProgram("Authentication is needed to run `/usr/bin/sh -c echo it's' as the super user"),
  "/usr/bin/sh -c echo it's",
  "command line holding a quote is read to the closing quote"
)

const expected = { program: "/usr/bin/pacman", label: "Install Valkey", until: 1000 }
assertEqual(polkit.expectedLabel(pacman, expected, 500), "Install Valkey", "matching expect label is used")
assertEqual(polkit.expectedLabel("Authentication is required to change system settings", expected, 500), "", "prompt with no program keeps its own label")
assertEqual(polkit.expectedLabel(pacman, expected, 1001), "", "stale expect label is dropped")
assertEqual(polkit.expectedLabel(pacman, null, 500), "", "no expect keeps the default heading")

const longLine = "/usr/bin/pacman -S --noconfirm valkey redis-cli sidekiq-dashboard postgresql-libs"
const cutPrompt = "Authentication is needed to run `" + longLine.slice(0, 38) + " ... " + longLine.slice(-37) + "' as the super user"
assertEqual(
  polkit.expectedLabel(cutPrompt, { program: longLine, label: "Grok needs to install Valkey", until: 1000 }, 500),
  "Grok needs to install Valkey",
  "long command expected whole matches the truncated prompt"
)
assertEqual(
  polkit.expectedLabel("Authentication is needed to run `/usr/bin/pacman -S valkey' as the super user", { program: "pacman -S valkey", label: "Install Valkey", until: 1000 }, 500),
  "Install Valkey",
  "bare program name matches the resolved path"
)
assertEqual(
  polkit.expectedLabel("Authentication is needed to run `/usr/bin/unpacman -S valkey' as the super user", { program: "pacman -S valkey", label: "Install Valkey", until: 1000 }, 500),
  "",
  "bare program name does not match a different executable suffix"
)
assertEqual(
  polkit.expectedLabel("Authentication is needed to run `/usr/bin/echo /usr/bin/pacman -S valkey' as the super user", { program: "pacman -S valkey", label: "Install Valkey", until: 1000 }, 500),
  "",
  "bare program name does not match when it appears in arguments"
)

assertEqual(JSON.stringify(polkit.parseRequester("grok\tGrok\t1\n")), JSON.stringify({ mark: "grok", name: "Grok", light: true }), "parseRequester reads mark, name, and light flag")
assertEqual(polkit.parseRequester("../../x\tBad\t0"), null, "mark is a file name, never a path")
assertEqual(polkit.parseRequester(""), null, "empty requester output yields null")
assert(polkit.singleLine("a\nb  c") === "a b c", "singleLine collapses whitespace")
JS
pass "PolkitModel.js prompt parsing and expect matching"

uid=$(id -u)
proc_dir=$(mktemp -d)
trap 'rm -rf "$proc_dir"' EXIT

fake_process() { # pid ppid comm uid [arguments...]
    local pid=$1 ppid=$2 comm=$3 owner=$4
    shift 4
    mkdir -p "$proc_dir/$pid"
    printf '%s\n' "$comm" >"$proc_dir/$pid/comm"
    printf '%s (%s) S %s 0 0\n' "$pid" "$comm" "$ppid" >"$proc_dir/$pid/stat"
    printf 'Name:\t%s\nUid:\t%s\t0\t0\t0\n' "$comm" "$owner" >"$proc_dir/$pid/status"
    printf '%s\0' "$comm" "$@" >"$proc_dir/$pid/cmdline"
    : >"$proc_dir/$pid/environ"
}

requester() {
    EVOSHELL_PROC_ROOT="$proc_dir" python3 "$requester_py" "$1"
}

fake_process 100 1 grok "$uid"
fake_process 101 100 bash "$uid"
fake_process 102 101 pkexec "$uid" /usr/bin/true
[[ $(requester /usr/bin/true) == $'grok\tGrok\t1' ]] || fail "names Grok when pkexec runs under grok"
pass "names Grok when pkexec runs under grok"

rm -rf "${proc_dir:?}"/*
fake_process 100 1 agy "$uid"
fake_process 101 100 pkexec "$uid" /usr/bin/true
[[ $(requester /usr/bin/true) == $'agy\tAntigravity\t1' ]] || fail "names Antigravity when pkexec runs under agy"
pass "names Antigravity when pkexec runs under agy"

rm -rf "${proc_dir:?}"/*
fake_process 100 1 grok-build "$uid"
fake_process 101 100 pkexec "$uid" /usr/bin/true
[[ $(requester /usr/bin/true) == $'grok\tGrok\t1' ]] || fail "names Grok when pkexec runs under grok-build"
pass "names Grok when pkexec runs under grok-build"

rm -rf "${proc_dir:?}"/*
fake_process 100 1 ghostty "$uid"
fake_process 101 100 bash "$uid"
fake_process 102 101 pkexec "$uid" /usr/bin/true
[[ -z $(requester /usr/bin/true) ]] || fail "names no agent for a pkexec from a terminal"
pass "names no agent for a pkexec from a terminal"

rm -rf "${proc_dir:?}"/*
fake_process 100 1 grok "$uid"
fake_process 101 100 pkexec "$uid" /usr/bin/pacman -Syu
[[ -z $(requester "/usr/bin/rm -rf /srv") ]] || fail "names no agent when no pkexec runs the prompt command"
pass "names no agent when no pkexec runs the prompt command"

rm -rf "${proc_dir:?}"/*
fake_process 100 1 bash "$uid"
printf 'PATH=/usr/bin\0GROK_AGENT=1\0' >"$proc_dir/100/environ"
fake_process 101 100 pkexec "$uid" /usr/bin/true
[[ $(requester /usr/bin/true) == $'grok\tGrok\t1' ]] || fail "knows Grok from GROK_AGENT=1"
pass "knows Grok from GROK_AGENT=1"

rm -rf "${proc_dir:?}"/*
fake_process 100 1 bash "$uid"
printf 'ANTIGRAVITY_AGENT=1\0' >"$proc_dir/100/environ"
fake_process 101 100 pkexec "$uid" /usr/bin/true
[[ $(requester /usr/bin/true) == $'agy\tAntigravity\t1' ]] || fail "knows Antigravity from its environment"
pass "knows Antigravity from its environment"

rm -rf "${proc_dir:?}"/*
fake_process 100 1 node "$uid" /usr/bin/copilot --stdio
fake_process 101 100 pkexec "$uid" -- /usr/bin/true
[[ $(requester /usr/bin/true) == $'copilot\tCopilot\t0' ]] || fail "recognizes interpreter-wrapped agents and pkexec --"
pass "recognizes interpreter-wrapped agents and pkexec --"

rm -rf "${proc_dir:?}"/*
fake_process 100 1 grok "$uid"
fake_process 101 100 pkexec "$uid" /usr/bin/true
fake_process 200 1 agy "$uid"
fake_process 201 200 pkexec "$uid" /usr/bin/pacman -Syu
fake_process 300 1 grok 4242
fake_process 301 300 pkexec 4242 /usr/bin/pacman -Syu
[[ $(requester "/usr/bin/pacman -Syu") == $'agy\tAntigravity\t1' ]] || fail "picks this user's pkexec for the prompt command"
pass "picks this user's pkexec for the prompt command"

rm -rf "${proc_dir:?}"/*
fake_process 100 1 grok "$uid"
fake_process 101 100 pkexec "$uid" /usr/bin/true
fake_process 200 1 ghostty "$uid"
fake_process 201 200 pkexec "$uid" /usr/bin/true
[[ -z $(requester /usr/bin/true) ]] || fail "names no agent when two waiting pkexecs disagree"
pass "names no agent when two waiting pkexecs disagree"

echo "polkit-test: all checks passed"
