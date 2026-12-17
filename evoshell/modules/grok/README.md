# Grok

EvoShell bar widget for included Grok usage and the billing cycle: the weekly included pool, Grok and Composer tokens, and the days left in the billing cycle. Under the gauge, one chart shows the last 30 days. The bars are that day's total tokens. Today is the orange bar. Completed days are cached, and today is measured again on refresh. When Cursor's event log has no requests for today, that bar uses the tokens recorded in local Grok sessions. The billing tile is days left until the usage reset shown on the billing page, and the grok tile is the percent of the weekly pool still left. Below that chart, a Gemini header sits above Gemini days left, Gemini, and Claude. Gemini days left counts to the weekly reset, not the Grok billing date. A second chart under those boxes is Gemini tokens per day for the same 30 days, from local Antigravity transcripts. Hover a box for when it resets, and a bar for that day's share. The bar tooltip says when today is heavy or Fast is on. The header and middle-click open https://grok.com/dashboard/billing in a new Brave window. Grok usage still comes from the Cursor session on this machine.

## Install

EvoShell discovers `modules/grok/manifest.json` at startup. Add `{ "id": "evo.grok" }` to a bar layout section and run `evo system restart`.

## Requirements

- `curl`, `jq` and `/usr/bin/python3`
- Cursor CLI or the Cursor IDE signed in on this machine
- `agy` at `~/.local/bin/agy` or on `PATH`, signed in, for the Gemini quota boxes

## Auth

Uses the session Cursor already stores on this machine:

1. Cursor CLI: `~/.config/cursor/auth.json`, or the keyring item `cursor-credentials` when that file says `storedIn` is `os-secret-store`
2. Cursor IDE: `~/.config/Cursor/User/globalStorage/state.vscdb`

IDE tokens stored as `cursor-safe-storage:v1:` are decrypted with the `application=cursor` libsecret password (`v11`) or the `v10` fallback. The session cookie goes to `curl` on stdin, never in argv.

## How it collects

`bin/cursor-usage-collect [--force] [--limits-only]` fetches usage and prints one agent usage record (schema 1, plus billing cycle fields). It caches for 5 minutes in `$EVOSHELL_CACHE/cursor/record.json`.

`bin/cursor-usage [--force]` runs the collector, publishes the record to `$EVOSHELL_STATE/cursor/usage.json`, and prints the panel payload. The panel calls it on load, when opened, every `refreshIntervalSec`, and with `--force` on right-click or IPC `refresh`. No systemd timer is needed.

## Bar

| Click | Action |
|---|---|
| Left | Toggle the panel |
| Middle | Open the Grok billing dashboard |
| Right | Refresh now |

## Settings

| Key | Default | What it does |
|---|---|---|
| `refreshIntervalSec` | `300` | Refresh interval (30–3600) |

## IPC

```bash
evo ipc evo.grok toggle
evo ipc evo.grok refresh
```

## Data

- `$EVOSHELL_CACHE/cursor/record.json`
- `$EVOSHELL_STATE/cursor/usage.json`

Network: https://cursor.com/api/usage-summary, https://cursor.com/api/dashboard/get-current-period-usage for the weekly included percent, and https://cursor.com/api/dashboard/get-aggregated-usage-events. Gemini quota is `agy usage --json`.
