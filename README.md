# EvoShell

My Hyprland desktop shell, themes, and native [Blood](https://github.com/anomalyco/blood) (`v0.0.21`) desktop apps.

Personal Arch/Hyprland/terminal/editor dotfiles and machine bootstrapper live in [sebday/dotfiles](https://github.com/sebday/dotfiles).

Massive thanks to [Vaxry](https://blog.vaxry.net/) for reigniting my long-time love for [tinkering](https://sebday.dev/2025/07/18-desktop-appreciation/) with my desktop.

Thank you to [DHH](https://world.hey.com/dhh) for Omarchy with loads of cool ideas to copy.

Thank you to [Bjarne](https://github.com/bjarneo) for some gorgeous themes.

## Ecosystem

| Repo | Role | Stack |
| --- | --- | --- |
| **[sebday/evoshell](https://github.com/sebday/evoshell)** *(this repo)* | Desktop shell, bar, popouts, themes, Dashboard (`evodash`), Evoplayer UI panel (`evoplayer-panel`) | Blood `0.0.21` (`pkg/ui` + `wgpu-native`) + themes/scripts |
| **[sebday/evoplayer](https://github.com/sebday/evoplayer)** | Headless local music daemon, CLI, 10-band EQ/DSP, `bsqlite` FTS5 library, MPRIS2 bridge | Blood `0.0.21` (pure headless) |
| **[sebday/evosync](https://github.com/sebday/evosync)** | Headless two-way Google Drive sync daemon & CLI | Blood `0.0.21` (pure headless) |
| **[sebday/evotop](https://github.com/sebday/evotop)** | Native multi-host GPU system monitor (`btop` replacement) | Blood `0.0.21` (`pkg/ui` + `wgpu-native`) |
| **[sebday/dotfiles](https://github.com/sebday/dotfiles)** | Personal Arch/Hyprland/Ghostty/Bash configs & machine installer | Lua / Bash / Arch |

## Layout

```
evoshell-blood/     Native Blood v0.0.21 desktop workspace (13 packages)
  bar/              Wayland layer-shell status bar & 14 popouts (evobar)
  overlays/         Single-process overlays, launchers, 4-output wallpaper, OSD, notifications & polkit (evo-overlays)
  lock/             Native ext-session-lock-v1 + libpam + blurred-wallpaper lock screen (evo-lock)
  evodash/          Shopify, Monitor, AI & Cloudflare dashboard (evodash)
  evoplayer/        Native GPU music player panel (evoplayer-panel)
  evotop/           Native GPU multi-host system monitor panel (evotop-panel)
  core/             Shell daemon & Unix IPC router (evodaemon)
  evoctl/           Native Blood IPC CLI (evoctl)
  bridges/          Tiny C bridges (notify, polkit, tray, ext-idle-notify)
  theme/            Live colors.toml + theme.json token loader shared across all UI apps
  charts/           Reusable canvas charts & sparklines
  config/           shell.json / ui.json / hypr-looks.json loaders
  proc/             Bounded subprocess execution
  sys/              Linux / Wayland / Hyprland / inotify / libcurl shims
evoshell/           Desktop themes, runtime helper scripts (bin/), systemd units, webtheme
scripts/            install, link-runtime, link-evoplayer, link-evosync, link-evotop
docs/               Blood migration plan & architecture notes
```

## Install

### Requirements

- [Blood](https://github.com/anomalyco/blood) `v0.0.21+` on `PATH`
- Clang 19+, `jq`, `pass`, Hyprland
- `wgpu-native` v29 installed in `/usr/local` and a Vulkan driver for GPU apps (`evobar`, `evodash`, `evoplayer-panel`)
- `BLOOD_CC` wrapper (`~/.local/libexec/blood-cc`) when building `pkg/ui` targets

### Link & build

From a checkout at `$HOME/Projects/evoshell`:

```bash
bash scripts/install
```

`scripts/install` links `evoshell/` runtime helpers, built `evoshell-blood/.build/*` binaries (`evobar`, `evo-overlays`, `evo-lock`, `evodash`, `evoplayer-panel`, `evodaemon`, `evoctl`, and C desktop bridges), `~/.themes`, systemd units, and companion repos (`evoplayer`, `evosync`, `evotop`, `trading`).

The previous Quickshell/QML implementation is preserved on the [`quickshell`](https://github.com/sebday/evoshell/tree/quickshell) branch.

To build and test the Blood workspace:

```bash
cd evoshell-blood
export BLOOD_CC="$HOME/.local/libexec/blood-cc"
blood check
blood test
blood build --release --lto thin bar.main -o .build/evobar
blood build --release --lto thin evodash.main -o .build/evodash
blood build --release --lto thin evoplayer.main -o .build/evoplayer-panel
```

## Brave

In `brave://settings/` search for "fonts" and set the default to *Caskaydia*.
In `brave://settings/appearance` set the theme to *GTK*.

The [webtheme](evoshell/modules/webtheme/README.md) extension themes websites in Brave to the system colours.

## Themed websites, X, Obsidian & more

[![Themed websites, X, Obsidian & more](evoshell/themes/shared/screenshots/themed-apps.jpg)](evoshell/themes/shared/screenshots/themed-apps.jpg)

## Themes

### Blood
[![screenshot](evoshell/themes/blood/preview.png)](evoshell/themes/blood/preview.png)

### Catppuccin
[![screenshot](evoshell/themes/catppuccin/preview.png)](evoshell/themes/catppuccin/preview.png)

### Darkula
[![screenshot](evoshell/themes/darkula/preview.png)](evoshell/themes/darkula/preview.png)

### Everforest
[![screenshot](evoshell/themes/everforest/preview.png)](evoshell/themes/everforest/preview.png)

### Gruvbox
[![screenshot](evoshell/themes/gruvbox/preview.png)](evoshell/themes/gruvbox/preview.png)

### Lumon
[![screenshot](evoshell/themes/lumon/preview.png)](evoshell/themes/lumon/preview.png)

### Matte Black
[![screenshot](evoshell/themes/matte-black/preview.png)](evoshell/themes/matte-black/preview.png)

### Miasma
[![screenshot](evoshell/themes/miasma/preview.png)](evoshell/themes/miasma/preview.png)

### Nord
[![screenshot](evoshell/themes/nord/preview.png)](evoshell/themes/nord/preview.png)

### Osaka Jade
[![screenshot](evoshell/themes/osaka-jade/preview.png)](evoshell/themes/osaka-jade/preview.png)

### Rosé Pine
[![screenshot](evoshell/themes/rose-pine/preview.png)](evoshell/themes/rose-pine/preview.png)

### Rose Pink
[![screenshot](evoshell/themes/rose-pink/preview.png)](evoshell/themes/rose-pink/preview.png)

## Windows mode
[![screenshot](evoshell/themes/shared/screenshots/windows-mode.png)](evoshell/themes/shared/screenshots/windows-mode.png)

## Configuration

`EVOSHELL_ROOT` is `evoshell/` in this checkout, recorded in `~/.config/evoshell/environment`.

| Layer | Path | Contents |
|-------|------|----------|
| Shell | `evoshell/shell.json` | Shared bar layout, notifications, idle, dashboards, Shopify, wallpaper |
| Machine | `$EVOSHELL_CONFIG/shell.json` (`~/.config/evoshell/shell.json`) | Per-machine overlay for bar placement, output, hidden bar modules, and other local shell settings |
| Settings | `$EVOSHELL_CONFIG/` (`~/.config/evoshell`) | `ui.json`, `font.json`, `hypr-looks.json` |
| State | `$EVOSHELL_STATE/` (`~/.local/state/evoshell`) | Session, `theme.json`, wallpaper, notification history, weather location |
| Cache | `$EVOSHELL_CACHE/` (`~/.cache/evoshell`) | Bar poller cache, menu thumbnails, chart history |
| Secrets | `pass` | API tokens under `evoshell/` and `apps/` |

`evo-layout` writes bar and notification placement to `~/.config/evoshell/shell.json`, and UI scale into `ui.json`. Settings in the launcher edit `hypr-looks.json` and `ui.json`, and bar module toggles write `bar.hidden` to the machine overlay. Hyprland loads `~/.config/hypr-local/monitors.lua` when that file exists. Do not put tokens in JSON.

## Dev

```bash
bash -n scripts/* evoshell/bin/*
(cd evoshell-blood && BLOOD_CC="$HOME/.local/libexec/blood-cc" blood test)
evo system restart
journalctl --user -t evoshell -f
```

Plugin ids, IPC, and reload rules are in [AGENTS.md](AGENTS.md).
