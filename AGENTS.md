# Agent guide

Desktop shell for Hyprland — native Blood workspace at repo root (`evobar`, `evo-overlays`, `evo-lock`, `evodash`, `evogithub`, `evoplayer`, `evotop`, `evotop-tui`, `evoctl`, + C desktop bridges), `evoshell/` themes/runtime assets/helper scripts, and shared Arch/Hyprland dotfiles (`.bashrc`, `.config/`, `.install/`, `scripts/link-dotfiles`). Zero Quickshell. Per-host overrides live in gitignored `hosts/` and private URLs/hosts live in `pass` (`evoshell/config/*`).

## Paths

```bash
EVOSHELL_ROOT="${EVOSHELL_ROOT:-$HOME/Projects/evoshell/evoshell}"
EVOSHELL_LIB="${EVOSHELL_LIB:-$HOME/.local/lib/evoshell/bin}"
EVOSHELL_BIN="${EVOSHELL_BIN:-$EVOSHELL_LIB}"
EVOSHELL_CONFIG="${EVOSHELL_CONFIG:-$HOME/.config/evoshell}"
EVOSHELL_STATE="${EVOSHELL_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/evoshell}"
EVOSHELL_CACHE="${EVOSHELL_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/evoshell}"
```

Resolved in [`evoshell/bin/evo-paths-lib`](evoshell/bin/evo-paths-lib) and `config/lib.blood`. Secrets and private config go through [`evoshell/bin/evo-secrets-lib`](evoshell/bin/evo-secrets-lib) (`pass` prefix `evoshell/`). Config layout is in [README.md](README.md). Hyprland config lives in `.config/hypr`.

## Layout

| Path | Role |
|------|------|
| `workspace.blood` | Root Blood workspace defining all shared libraries and binaries |
| `theme/` | Canonical GPU design tokens (`tokens.blood` — 6 whole-`pt` type tokens `8/9/11/13/16/18pt`, palette, FieldsetBox, buttons, sliders) |
| `evotui/` | Shared Blood TUI library (`palette`, `fieldset`, `widgets`, `watcher`) used by all 4 Blood TUIs |
| `charts/` | Shared GPU canvas charts (sparklines, split area charts, bar/line charts) |
| `config/`, `core/`, `ipc/`, `proc/`, `sys/` | Shared config/path helpers, NDJSON Unix-socket IPC, process spawning, `inotify`/socket/host shims |
| `bar/` | `evobar` status bar + floating/detachable popout panels (Steam, EvoSync, Watch, GitHub, Secmon, Network, Bluetooth, Display, Audio, Markets, Weather, Calendar, Now Playing) |
| `overlays/` | `evo-overlays` layer-shell daemon (Power, Dock, Clipboard + Noto Color Emoji, Runner + inline math, Settings/Themes/Wallpapers/Looks, OSD, Notifications, Polkit prompt, 4-output Wallpaper) |
| `lock/` | `evo-lock` (`ext-session-lock-v1` + Cairo + xkbcommon + `libpam` C shim) |
| `evodash/` | `evodash` native Blood terminal TUI dashboard (Shopify / Monitor / AI / Cloudflare; Ghostty `--class=evo.dash`; old GPU panel archived on `evodash-gui`) |
| `evogithub/` | `evogithub` native Blood GitHub TUI popout (Ghostty `--class=evo.github`; binary linked as `evogithub-tui`, wrapper as `evogithub`) |
| `evoplayer/` | `evoplayer` native Blood music player TUI (Ghostty `--class=evo.player`, talks to headless `evoplayer serve` over Unix socket; binary linked into `~/.local/lib/evoshell/libexec/evoplayer`) |
| `evotop/` | `evotop` multi-host telemetry daemon (`evotop serve`), CLI (`evotop`), and terminal UI (`evotop-tui`; Ghostty `--class=evo.top`) |
| `evoctl/` | `evoctl` Unix-socket IPC CLI (`$XDG_RUNTIME_DIR/evoshell/ipc.sock`) |
| `bridges/` | Lightweight C desktop bridges (`evo-idle-bridge`, `evo-notify-bridge`, `evo-polkit-bridge`, `evo-tray-bridge`) spawned by `evo-overlays` |
| `evoshell/` | Themes, systemd user units, helper scripts (`evoshell/bin/`), and module data/helpers (`evoshell/modules/`) |
| `.bashrc`, `.config/`, `.install/` | Shared bash/Hyprland/terminal/editor dotfiles and Arch workstation bootstrapper (`scripts/link-dotfiles`) |
| `hosts/` (gitignored) | Per-host/per-user static overlays applied via `scripts/apply-host` (private; never committed) |

### Keybindings & UI behavior

- `Super+Space` opens Thunar; `Super+Return` opens Ghostty; `Super+Alt+Return` opens Antigravity (`agy`).
- `Super+R` opens Runner (`evo.sys.runner`, with inline math).
- `Super+V` opens Clipboard & Emoji (`evo.sys.clipboard`).
- `Super+D` opens Dock (`evo.dock`); `Super+Escape` opens Power (`evo.power`); `Super+L` locks via `evo-lock`.
- `Super+Home` opens Settings (`evo.sys.menu` — Themes, Wallpapers, and Looks).
- `Super+Alt+D` toggles `evodash`; `Super+Alt+P` toggles `evoplayer`; `Super+Alt+T` toggles `evotop`.
- `Super+F5` restarts `evobar.service` and `evo-overlays.service` (`evo system restart`).
- Bar tray icons are always centered on screen. Visibility toggles for all 14 bar items and drag-to-reorder for the 9 center panels live in Settings → **Looks** (persisted to `~/.config/evoshell/shell.json` under `bar.order` / `bar.hidden` and picked up live by `evobar`).
- Dragging dead space on an open bar popout (~64px) detaches it into a tiled window on the current workspace.

## Building, IPC, and reload

All Blood binaries compile from the repo root with `BLOOD_CC`:

```bash
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood check
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood test
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood build --release --lto thin bar.main -o .build/evobar
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood build --release --lto thin overlays.main -o .build/evo-overlays
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood build --release --lto thin evodash.main -o .build/evodash
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood build --release --lto thin evogithub.main -o .build/evogithub
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood build --release --lto thin evoplayer.main -o .build/evoplayer
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood build --release --lto thin evotop.main -o .build/evotop
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood build --release --lto thin evotop_tui.main -o .build/evotop-tui
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood build --release --lto thin lock.main -o .build/evo-lock
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood build --release --lto thin evoctl.main -o .build/evoctl
```

Runtime IPC & service management:

```bash
evo ipc shell ping|status|reloadConfig|summon|hide|toggle <panel> [payloadJson]
evo ipc evo.sys.media.audio stepUp|stepDown|toggleMute
evo ipc evo.sys.polkit expect "<command>" "<reason>"
evo system restart
systemctl --user status evobar.service evo-overlays.service
journalctl --user -u evobar.service -u evo-overlays.service -f
```

| Change | Action |
|--------|--------|
| `bar/`, `theme/`, `charts/` | Rebuild affected binaries and `systemctl --user restart evobar.service` (or reopen panels) |
| `overlays/` | Rebuild `overlays.main` and `systemctl --user restart evo-overlays.service` |
| `~/.config/evoshell/shell.json`, `theme.json`, `hypr-looks.json` | Live (watched/polled) |
| `.config/hypr/` | `hyprctl reload` |

Do not commit `pass` secrets. This repo is a personal reinstall, so committed monitor names stay. Machine bar placement and bar panel order/visibility live in `~/.config/evoshell/shell.json`. Machine monitors live in `~/.config/hypr-local/monitors.lua`.

## Privilege escalation

Agent-launched root commands use the `evo-overlays` polkit password box (`evo-polkit-bridge`), not a terminal `sudo` prompt. Do not run `sudo` from a shell with no TTY.

```bash
cmd=(/usr/bin/true)
evo ipc evo.sys.polkit expect "${cmd[*]}" "Agent needs to run a privileged check"
pkexec --disable-internal-agent "${cmd[@]}"
```

The reason appears on the next matching prompt within a minute. Run one `pkexec` at a time.

## Companion Repos

- **Evoplayer** (`~/Projects/evoplayer`): Headless Blood music daemon (`evoplayer serve`), CLI (`~/.local/bin/evoplayer`), DSP/EQ, library DB, and MPRIS bridge (TUI now lives in `evoshell/evoplayer/`; old GPU panel archived on `evoplayer-gui`).
- **EvoSync** (`~/Projects/evosync`): Headless Blood Google Drive sync daemon (`evosync.service`) and CLI. After clone or pull, run `bash scripts/link-evosync`.

## Testing and commits

```bash
bash -n evoshell/bin/* scripts/*
BLOOD_CC="$HOME/.local/libexec/blood-cc" blood check && BLOOD_CC="$HOME/.local/libexec/blood-cc" blood test
evo ipc shell ping
```

Commit subjects are imperative sentence case, for example `Center bar tray icons and remove clipboard pins`. Default branch is `blood`.
