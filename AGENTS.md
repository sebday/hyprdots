# Agent guide

Desktop shell for Hyprland — 100% native Blood (`evoshell-blood/`: `evobar`, `evo-overlays`, `evo-lock`, `evodash`, `evoplayer-panel`, `evotop`, `evoctl`, + C desktop bridges) + `evoshell/` themes and helper scripts. Zero Quickshell. Personal dotfiles live in `~/Projects/dotfiles` (`sebday/dotfiles`).

## Paths

```bash
EVOSHELL_ROOT="${EVOSHELL_ROOT:-$HOME/Projects/evoshell/evoshell}"
EVOSHELL_LIB="${EVOSHELL_LIB:-$HOME/.local/lib/evoshell/bin}"
EVOSHELL_BIN="${EVOSHELL_BIN:-$EVOSHELL_LIB}"
EVOSHELL_CONFIG="${EVOSHELL_CONFIG:-$HOME/.config/evoshell}"
EVOSHELL_STATE="${EVOSHELL_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/evoshell}"
EVOSHELL_CACHE="${EVOSHELL_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/evoshell}"
```

Resolved in [`evoshell/bin/evo-paths-lib`](evoshell/bin/evo-paths-lib) and `evoshell-blood/config/lib.blood`. Secrets go through [`evoshell/bin/evo-secrets-lib`](evoshell/bin/evo-secrets-lib) (`pass` prefix `evoshell/`). Config layout is in [README.md](README.md). Hyprland config lives in `~/Projects/dotfiles/.config/hypr`.

## Layout

| Path | Role |
|------|------|
| `evoshell/shell.qml` | Plugin loading, summon/toggle/hide, dashboard loaders |
| `evoshell/pluginManifest.js` | Built-in ids. Discovered modules come from `evoshell/modules/*/manifest.json` |
| `evoshell/modules/<name>/` | Bar widgets, hover panels, services, overlays |
| `evoshell/commons/` | `Theme`, panels, charts. Colours, type, and spacing go through `Theme.*` |
| `evoshell/vendor/evoplayer/plugin/panel/` | Evoplayer dashboard |

Plugin ids use `evo.bar.*`, `evo.panels.*`, `evo.side.*`, and `evo.sys.*`. Super+Space opens Thunar. Super+Home opens the themes and wallpapers picker `evo.sys.menu`. Super+Prior opens Looks. Super+V opens `evo.sys.clipboard` (Clipboard, Emoji). Super+R opens the runner `evo.sys.runner`. IPC for `evo.sys.settings`, `evo.sys.themes`, and `evo.sys.wallpaper` is redirected to the system menu. `evo.side.clipboard` is redirected to `evo.sys.clipboard`.

Bar panel icons still reorder when dragged along the bar. Dragging an icon off the bar hides it on that machine. Dragging dead space on an open panel about 64px detaches that popup into a tiled window on the current workspace. Super+W, Escape, or the icon closes it. `detach` on the panel IPC target does the same handoff.

| Kind | Examples |
|------|----------|
| `service` | `evo.sys.media.audio`, `evo.sys.notifications`, `evo.sys.polkit` |
| `bar` | `evo.bar` |
| `menu` | `evo.sys.menu`, `evo.sys.clipboard`, `evo.sys.runner` |
| `panel` | `evo.osd` |
| `dashboard` | `evo.panels.player` |

## IPC and reload

```bash
evo ipc shell ping|reloadConfig|summon|hide|toggle <pluginId> [payloadJson]
evo ipc evo.sys.media.audio stepUp
evo ipc evo.sys.polkit expect "<command>" "<reason>"
evo system restart
journalctl --user -t evoshell -f
```

`reloadConfig` restarts the shell (same as Super+F5). Documented `evo ipc shell toggle evo.github` opens the bar widget through the bar host.

| Change | Action |
|--------|--------|
| `evoshell/shell.json`, `~/.config/evoshell/shell.json` | `evo system restart` or `evo ipc shell reloadConfig` |
| `theme.json`, `ui.json`, `hypr-looks.json` | live |
| `Theme.qml`, `pluginManifest.js`, new widget or dashboard | `evo system restart` |
| `.config/hypr/` | Hypr reload, then usually a shell restart |

Do not start extra Quickshell instances. Do not commit pass secrets. This repo is a personal reinstall, so committed monitor names stay. Machine bar placement lives in `~/.config/evoshell/shell.json`. Machine monitors live in `~/.config/hypr-local/monitors.lua`.

## Privilege escalation

Agent-launched root commands use the evoshell password box, not a terminal `sudo` prompt. Do not run `sudo` from a shell with no TTY.

```bash
cmd=(/usr/bin/true)
evo ipc evo.sys.polkit expect "${cmd[*]}" "Grok needs to run a privileged check"
pkexec --disable-internal-agent "${cmd[@]}"
```

The reason appears only on the next matching prompt within a minute. The command string must be exactly what pkexec shows. Name yourself in the reason and keep it short. The command stays on its own line under the reason. Run one `pkexec` at a time.

## UI check

After a visual change: `evo system restart`, confirm `journalctl --user -t evoshell` has no new QML errors, exercise the changed surface, and screenshot with `omasnap`.

## Evoplayer

The headless music daemon, CLI, DSP/EQ, library DB, and MPRIS bridge live in the separate `evoplayer` repo (`~/Projects/evoplayer`, linked via `evoshell/vendor/evoplayer`). The native Blood UI panel (`evoplayer-panel`) lives right here in `evoshell-blood/evoplayer/` and shares `evoshell-blood/theme`.

## EvoSync

Daemon source is the separate headless Blood `evosync` repo next to evoshell (`~/Projects/evosync`). After clone or pull, `bash scripts/link-evosync`. The bar popout calls `~/.local/bin/evosync`.

## Evotop

The headless multi-host telemetry daemon (`evotop serve` over `$XDG_RUNTIME_DIR/evotop.sock`) and CLI live in the separate `evotop` repo (`~/Projects/evotop`). The native Blood UI panel (`evotop-panel`) lives right here in `evoshell-blood/evotop/` and shares `evoshell-blood/theme` and `evoshell-blood/charts`.

## Testing and commits

```bash
bash -n evoshell/bin/* scripts/*
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood test # from evoshell-blood/
bash scripts/polkit-test.sh
evo ipc shell ping
```

Commit subjects are imperative sentence case, for example `Replace the docked side panel with a centered calculator`. Default branch is `blood`.
