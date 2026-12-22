# Hyprland on Arch

My Arch & Hyprland desktop with themes.

Created so I can easily reinstall Arch to my exact liking with a quad monitor setup and [software](https://raw.githubusercontent.com/sebday/hyprdots/refs/heads/master/.install/packages.txt) for a full desktop.

Massive thanks to [Vaxry](https://blog.vaxry.net/) for reigniting my long-time love for [tinkering](https://sebday.dev/2025/07/18-desktop-appreciation/) with my desktop.

Thank you to [DHH](https://world.hey.com/dhh) for Omarchy with loads of cool ideas to copy.

Thank you to [Bjarne](https://github.com/bjarneo) for some gorgeous themes.

## What's here

- Hyprland config (`.config/hypr`)
- Evoshell, the Quickshell desktop shell, in `evoshell/`
- App dotfiles (Ghostty, Brave flags, and related configs)

## Install

```bash
wget -qO- sebday.dev/installer | bash
```

That clones this repo to `$HOME/Projects/hyprdots` and runs `scripts/install`. From a checkout:

```bash
bash scripts/install
```

Evoshell needs Hyprland, quickshell, jq, and pass. Desktop packages are in [`.install/packages.txt`](.install/packages.txt). `gh` is installed with mise, not pacman. Install also clones and builds [cloudsync](https://github.com/sebday/cloudsync) next to this repo.

## Brave

In `brave://settings/` search for "fonts" and set the default to *Caskaydia*.
In `brave://settings/appearance` set the theme to *GTK*.

The [webtheme](evoshell/modules/webtheme/README.md) extension themes websites in Brave to the system colours.

## Themed websites, X, Obsidian & more

[![Themed websites, X, Obsidian & more](evoshell/themes/shared/screenshots/themed-apps.jpg)](evoshell/themes/shared/screenshots/themed-apps.jpg)

## Themes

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

`evo-layout` writes bar and notification placement to `~/.config/evoshell/shell.json`, and UI scale into `ui.json`. Settings in the launcher edit `hypr-looks.json` and `ui.json`, and bar module toggles write `bar.hidden` to the machine overlay. Dragging a bar icon off the bar hides it the same way. Hyprland loads `~/.config/hypr-local/monitors.lua` when that file exists. Do not put tokens in JSON.

## Dev

```bash
EVOSHELL_BIN=$PWD/evoshell/bin
evo system restart
journalctl --user -t evoshell -f
```

Plugin ids, IPC, and reload rules are in [AGENTS.md](AGENTS.md).
