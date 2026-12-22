# Agent guide

Quickshell desktop shell for Hyprland. One long-running instance (`quickshell -n -p ~/Projects/hyprdots/evoshell`), supervised by `evo system start`, controlled via `evo ipc`.

## Paths

```bash
EVOSHELL_ROOT="${EVOSHELL_ROOT:-$HOME/Projects/hyprdots/evoshell}"
EVOSHELL_LIB="${EVOSHELL_LIB:-$HOME/.local/lib/evoshell/bin}"
EVOSHELL_BIN="${EVOSHELL_BIN:-$EVOSHELL_LIB}"
EVOSHELL_CONFIG="${EVOSHELL_CONFIG:-$HOME/.config/evoshell}"
EVOSHELL_STATE="${EVOSHELL_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/evoshell}"
EVOSHELL_CACHE="${EVOSHELL_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/evoshell}"
```

Resolved in [`evoshell/bin/evo-paths-lib`](evoshell/bin/evo-paths-lib) and [`evoshell/commons/Util.qml`](evoshell/commons/Util.qml). Secrets go through [`evoshell/bin/evo-secrets-lib`](evoshell/bin/evo-secrets-lib) (`pass` prefix `evoshell/`). Config layout is in [README.md](README.md). Hyprland config is [`.config/hypr`](.config/hypr). Keybindings live in [`.config/hypr/bindings.lua`](.config/hypr/bindings.lua).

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

Use `sudo` for privileged work in a visible terminal. Use `pkexec` only when there is no terminal for a password, such as a command launched by an agent.

When you run `pkexec`, give the password popup a reason in the same shell command:

```bash
cmd=(/usr/bin/true)
evo ipc evo.sys.polkit expect "${cmd[*]}" "Grok needs to run a privileged check"
pkexec "${cmd[@]}"
```

The reason appears only on the next matching prompt within a minute. Name yourself in the reason and keep it short. The command stays on its own line under the reason. Run one `pkexec` at a time.

## UI check

After a visual change: `evo system restart`, confirm `journalctl --user -t evoshell` has no new QML errors, exercise the changed surface, and screenshot with `omasnap`.

## Evoplayer

Player source is the separate evoplayer repo (`evoshell/vendor/evoplayer` symlink). After clone or pull, `bash evoshell/vendor/evoplayer/scripts/install` (or `bash ~/Projects/evoplayer/scripts/install`). Dashboard ids: `evo.panels.player`, `evo.panels.player.monitor`.

## CloudSync

Daemon source is the separate cloudsync repo next to hyprdots. After clone or pull, `bash scripts/link-cloudsync`. The bar panel calls `~/.local/bin/cloudsync`. Watch reads Drive through rclone and `~/.config/cloudsync/rclone.conf`.

## Testing and commits

```bash
bash -n evoshell/bin/* scripts/* .install/*
bash scripts/polkit-test.sh
evo ipc shell ping
```

Commit subjects are imperative sentence case, for example `Replace the docked side panel with a centered calculator`. Default branch is `master`.
