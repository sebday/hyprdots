---
name: Evoshell and Evosync to Blood full migration
overview: "Incremental migration from Quickshell (35 QML modules, ~39k lines) and the last Go daemon (evosync) to a unified Blood v0.0.21 stack—starting with the Shopify Dashboard as Phase 1, reusing proven Blood evoplayer patterns, low-VRAM wgpu-native, and pkg/verify proofs on every stateful subsystem."
todos:
  - id: phase-0-toolchain
    content: "Unify on Blood v0.0.21 across evoplayer and evoshell, rebuild wgpu-native v29 with MemoryUsage hints, and optimize evoplayer-panel StreamTick redraws"
    status: pending
  - id: phase-1-shopify-dashboard
    content: "Build shared Blood workspace crates (theme, config, proc, charts) and port the Shopify Dashboard (evo.shopify + AI usage + monitor + Cloudflare glance) to a standalone Blood window on workspace 10"
    status: pending
  - id: phase-2-core-daemon
    content: "Build verified evoshell core daemon: Hyprland IPC, PanelRouter state machine, Unix JSON IPC server, and native evo CLI"
    status: pending
  - id: phase-3-bar-system
    content: "Implement single-process multi-surface bar and core system modules (clock, workspaces, audio/osd, network/wifi, bluetooth, battery, monitors, direct evoplayer now-playing, settings, wallpaper)"
    status: pending
  - id: phase-4-overlays
    content: "Port interactive overlays and launchers (runner, menu, power, dock, taskbar, calculator, clipboard, notifications) with isolated Linux Wayland/D-Bus shims"
    status: pending
  - id: phase-5-privileged
    content: "Port lock (ext-session-lock + PAM), polkit agent, and SNI tray (reusing evoplayer's C libdbus bridge pattern) with model-checked security invariants"
    status: pending
  - id: phase-6-remaining-modules
    content: "Port remaining domain widgets and dashboards (weather, stocks, steam, github, watch, secmon, webtheme, cloudflare) using curl/OpenSSL FFI for HTTPS"
    status: pending
  - id: phase-7-evosync-go
    content: "Rewrite evosync (last remaining Go daemon) and its shell module to Blood with verified sync/conflict state machines"
    status: pending
  - id: phase-8-cutover
    content: "Verify final RSS/VRAM/latency targets against the 2026-12-24 baseline, switch evoshell.service and evo CLI, soak, and remove Quickshell and Go"
    status: pending
isProject: false
---

# Formal migration plan: Evoshell + Evosync to Blood

Replace Quickshell/QML ([`/home/seb/Projects/hyprdots/evoshell`](/home/seb/Projects/hyprdots/evoshell): 35 modules, 141 QML files, ~39k lines) and the last remaining Go daemon ([`/home/seb/Projects/evosync`](/home/seb/Projects/evosync)) with Blood—building directly on the completed Blood [`evoplayer`](/home/seb/Projects/evoplayer) migration.

## Why incremental (Shopify Dashboard first), not big-bang "all at once"

1. **Immediate payoff on your biggest panel, zero daily-driver risk:** `evo.shopify` ("Dashboard", ~3,774 lines—the largest QML module in `evoshell`) is a standalone tiled window on workspace 10 (`Super+Alt+S`), identical in shape to `evoplayer-panel`. It needs **no** Wayland layer-shell, D-Bus, PAM, or right-click menus—only left-click, keyboard shortcuts, `curl`+`pass`, and `v.canvas` charts, all of which Blood `pkg/ui` already handles cleanly today.
2. **Eliminates both startup dashboards from Quickshell immediately:** `shell.json` launches `["evo.shopify", "evo.panels.player"]` at boot. `evoplayer` is already out of Quickshell; moving `evo.shopify` in Phase 1 removes the heaviest remaining dashboard and its periodic `cursor-usage` bash forks from `evoshell.service` right away.
3. **Proves the shared Blood foundation under real daily use:** Phase 1 builds reusable `theme`, `config`, `proc`, `charts`, and `ipc` crates that Phases 2–7 build directly on, rather than debugging 39k lines of QML + 6 Wayland/D-Bus FFI protocols all at once before anything is usable.
4. **Continuous rollback:** Quickshell keeps running the bar, lock screen, polkit, and notifications until each later phase clears its `pkg/verify` and parity gates.

## Integrations & lessons carried over from Blood [`evoplayer`](/home/seb/Projects/evoplayer)

`evoplayer` (branch `blood`, commit `6744779`) already proved the core Blood desktop stack on this machine—reuse its exact patterns and fix its two measured pain points upfront:

- **One pinned Blood toolchain (`v0.0.21`):** [`evoplayer/scripts/install`](/home/seb/Projects/evoplayer/scripts/install) currently pins `v0.0.19`. Upgrade `evoplayer` to `v0.0.21` in Phase 0 so `evoplayer`, `evoshell-blood`, and `evosync-blood` share one compiler and can share packages (`theme`, `ipc`, `proc`, `config`).
- **Proven `pkg/verify` structure:** Mirror `evoplayer`'s per-package `verify_tests.blood` layout (`config`, `daemon`, `ipc`, `jobs`, `library`, `playback`—using `verify.Model`, `verify.Named`, `verify.Temporal` + `Fairness.Weak`, `verify.breaks`, and `verify.property` shrinking).
- **Live theme reactivity:** Reuse `evoplayer`'s `colors.toml` / `theme.json` live theme reload + Canvas repaint pattern (`643ddca`) across `evodash` and `evoshell`.
- **Standalone C `libdbus` bridge pattern:** Reuse `evoplayer/mpris/bridge.c` (`clang -O2 $(pkg-config --cflags --libs dbus-1)` speaking local Unix JSON IPC) for Phase 5's Polkit agent, SNI tray, and `org.freedesktop.Notifications` rather than fighting complex in-process D-Bus FFI callbacks.
- **Native `bsqlite` for caches:** `evoplayer` (`eeea834`) already proved `pkg/bsqlite` works cleanly with zero `sqlite3` CLI forks—use it for clipboard history, notification history, and dashboard/sync caches where helpful.
- **Standalone launcher/toggle pattern:** Follow `evoshell/bin/evo-blood-player` (`Super+Alt+E`) for `evodash` (`Super+Alt+S`) during Phase 1, then fold window/panel orchestration into the unified `evo` CLI in Phase 2.
- **Direct Blood `now-playing` integration:** Phase 3's `now-playing` bar widget & popup talk straight to `evoplayer`'s Unix JSON socket (`6 ms` latency) instead of going through QML/MPRIS.
- **Two measured lessons to fix in Phase 0:**
  1. **VRAM (`248 MiB` on `evoplayer-panel`):** Prebuilt `wgpu-native` v29 reserves 128 MiB device + 64 MiB host blocks per process. Rebuilding `wgpu-native` with `wgt::MemoryHints::MemoryUsage` immediately drops VRAM for `evoplayer-panel`, `evodash`, and `evoshell`.
  2. **UI redraw CPU (`29.1%` on `evoplayer-panel` during playback vs `0.8%` paused):** Full-frame redraws on every `Msg.StreamTick` burn CPU. Use `v.col_rev` / `v.row_rev` subtree memoization (and cap high-frequency tick redraws) as a standard rule in both `evoplayer-panel` and every new Blood UI window.

## Pre-migration baseline (measured 2026-12-24 00:50Z, 4-monitor RX 7600)

Measured over a 10s settled steady-state window + 15-run IPC latency benchmark after cleaning `owe-render`, rebuilding `quickshell 0.3.2-1.1` on Qt 6.12.1, fixing `wl-paste`, and cutting `evoplayer` over to Blood:

| Component | RSS | PSS | GPU VRAM (+ GTT) | Threads | FDs | Steady-State CPU / Wakeups | CLI / IPC Latency (med / p95) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Quickshell (`evoshell`)** | 538.4 MB | 472.6 MB | 537.0 MiB (+ 8.1 MiB) | 71 | 81 | 1.4% CPU, 71.8 CS/s | `evo ipc shell ping`: 55.5 ms / 60.9 ms |
| **`wl-paste`** *(fixed)* | 2.0 MB | 0.2 MB | 0 | 1 | 4 | 0.0% CPU, 0.0 CS/s | — |
| **`evoshell.service` cgroup** | 1.0 GiB (2.2 GiB peak, 12 KiB swap) | — | — | 97 tasks | — | ~1.9 s startup-to-polkit | — |
| **Blood `evoplayer` daemon** *(playing)* | 31.0 MB (+ 2.7 MB mpris) | 28.9 MB | 0 | 1 | 12 | 5.9% CPU, 40.1 CS/s | `evoplayer status`: **6.0 ms / 10.5 ms** *(was 181 ms Go)* |
| **Blood `evoplayer-panel`** *(playing, prebuilt `wgpu`)* | 116.7 MB | 65.9 MB | 247.9 MiB (+ 6.0 MiB) | 10 | 20 | 18.6–29.1% CPU (viz), 112 CS/s | — |
| **Go `evosync` daemon** *(last Go daemon)* | 67.8 MB | 67.8 MB | 0 | 15 | 10 | 20.8% CPU, 29.8 CS/s | — |
| **`hyprctl` reference** | — | — | — | — | — | — | `activeworkspace`: 6.0 ms / 7.1 ms |

**Migration performance targets:**
- Blood `evoshell` (bar + popups + overlays): **< 80 MB RSS**, **< 60 MiB VRAM** (with `MemoryHints::MemoryUsage`), **< 1% idle CPU**, **< 10 ms** `evo ipc shell ping`, **< 300 ms** startup-to-bar.
- Blood `evodash` (Shopify/Monitor/AI/Cloudflare): **< 60 MB RSS**, **< 60 MiB VRAM**, **< 0.5% idle CPU**.
- Blood `evoplayer-panel`: **< 5% CPU** while playing with viz active, **< 80 MiB VRAM**.
- Blood `evosync`: **< 25 MB RSS**, **< 2% idle CPU**.

## Target architecture

```mermaid
flowchart TB
  cli["evo CLI (Blood)"]
  hypr["Hyprland (.socket / .socket2)"]
  dbus["C libdbus bridges (Polkit / SNI Tray / Notify / MPRIS)"]
  subgraph shell ["evoshell (single Blood layer-shell process)"]
    core["Verified Core (PanelRouter, HyprState, Bar, Lock, Notify, Config)"]
    ipc["Unix JSON IPC ($XDG_RUNTIME_DIR/evoshell.sock)"]
    ui["Blood pkg/ui + Window.open_layer + ffi_linux"]
  end
  dash["evodash (Blood workspace-10 tiled app: Shopify + Monitor + AI + CF)"]
  player["evoplayer (Blood daemon + panel)"]
  sync["evosync (Blood daemon)"]
  cli --> ipc
  hypr <--> core
  dbus <--> core
  ipc <--> core
  core <--> ui
  core <--> player
  core <--> sync
  dash --> sync
```

### Workspace layout (`/home/seb/Projects/hyprdots/evoshell-blood`)

- `core`: pure state machines (`panel_router`, `bar`, `clock`, `hypr_state`, `notify`, `lock_fsm`, `polkit_fsm`, `dashboard_fsm`, `config`) — zero FFI, zero UI, `test_deps: [verify]`.
- `ipc`: newline-delimited JSON Unix socket protocol + client (`evo ipc` compatible).
- `proc`: `curl` + `pass` + bounded subprocess runner (replaces `panel-run`, `common.sh`, `shopify-status`, `monitor-status`, `cursor-usage` shells).
- `theme`: live loader for [`evoshell/themes/current`](/home/seb/Projects/hyprdots/evoshell/themes/current) (`colors.toml` + `theme.json`) mapped to `ui.Style` palettes.
- `charts`: reusable `Sparkline` + `ComboChart` + KPI cards over `v.canvas` / `v.tris` (shared by `evodash`, `stocks`, `secmon`, `cloudflare`).
- `hypr`: Hyprland command socket + `.socket2.sock` event stream driven by `Window.watch_fd` / `std.sys.Poll`.
- `ffi_linux`: small isolated C shims + C `libdbus` bridges for Linux desktop protocols `pkg/ui` does not yet expose:
  - Wayland `wl_output.name` binding (target `"HDMI-A-1"` by connector name instead of fragile registry index `u32`).
  - Transparent overlay click-catcher shield for layer-shell outside-click dismissal ([issue #784](https://github.com/anomalyco/blood/issues/784)).
  - `ext-session-lock-v1` + `libpam` for screen lock.
  - `wlr-data-control-v1` for clipboard history and `zwlr-foreign-toplevel-management-v1` for taskbar.
  - `libdbus` bridges (following `evoplayer/mpris/bridge.c`) for Polkit agent, StatusNotifierWatcher/Item tray, and `org.freedesktop.Notifications`.
  - Right/middle pointer button forwarding if still absent in `pkg/ui` on Linux.
- `dashboard`: standalone tiled Blood UI binary (`evodash`, uses `ui.app.Runner` + `ui` + `charts` + `theme` + `proc`).
- `shell`: single-process layer-shell UI binary (`evoshell`, drives `ui.Window.open_layer` + `ui.Session` directly until `ui.app.WindowSpec` exposes `WaylandOptions`).
- `cli`: native `evo` binary replacing bash glue in [`evoshell/bin/evo`](/home/seb/Projects/hyprdots/evoshell/bin/evo), [`_ipc`](/home/seb/Projects/hyprdots/evoshell/bin/_ipc), and [`_system`](/home/seb/Projects/hyprdots/evoshell/bin/_system).

**Security / crypto rule:** Never use unaudited Blood `pkg/tls`, `pkg/http/tls`, or `std.crypto`. Route all HTTPS (`shopify`, `monitor.day.technology`, `cloudflare`, `weather`, `stocks`, `github`, `evosync`, `evoplayer`) through `curl` or audited `libcurl`/OpenSSL FFI, and read secrets via `pass`.

## Verification strategy (`pkg/verify`)

Every phase adds **both** Property-Based Testing (generated inputs + automatic shrinking) and Model Checking (exhaustive state-space proofs + conformance + mutation gates) in per-package `verify_tests.blood` files before cutover.

### 1. Property-based testing with shrinking (`std.Tape` + `ShrinkCursor`)
- **`verify.property`:** Generate arbitrary inputs over `std.Tape` (`t.draw<T>()`, `t.int_span`, `t.ascii`, `t.utf8`, `t.bytes`, `t.vec`, `t.assume`, `t.show`) with `trials: 200+` and `shrink_replays: 512`. Failures automatically shrink to minimal ShortLex counterexamples and print `bt1_` replay tokens; pin discovered bug tokens in `regress: [...]`.
- **`verify.compare` (differential PBT):** Shrink divergences between Blood implementations and reference oracles (or current `shopify/Model.js` / Go `evosync` outputs during migration).
- **Seeded action walks (`Spec.walk`):** Runner-level `test "..." (seed: u64, mut t: std.Tape)` tests driving random action sequences with `blood test --replay <token>`.

### 2. Model checking (`verify.spec`)
- **Safety & deadlock freedom (`Spec.explore`):** Exhaustively explore finite `Model<S, A>` + `Named<A>` state graphs with `deadlock: true`. Only `Proof.Proved` passes (`Bounded`, `Sampled`, and `Unknown` fail the gate). Keep model states strictly finite.
- **Liveness (`Spec.liveness`):** Implement `verify.Temporal` with explicit `Fairness` assumptions (`AlwaysEventually` / `LeadsTo`).
- **Implementation conformance (`Spec.conform` / `Spec.refine` / `Spec.refine_out`):** Replay every reachable model edge against real Blood controllers (`Sut` + `Snapshot`) with `provide` fakes (`std.sys.Clock.Fixed`/`Clock.Test`, `SimFs`, fake IPC/Process).
- **Mutation gates (`verify.breaks` + `verify.assert_all_break`):** Plant concrete bugs in every model, run `Spec.try_explore(...).verdict` (never asserting `Spec.explore`), and require `Violated` with the expected `FailureId`.
- **Headless UI checks:** Pair core models with `ui.FakeShell` + `ui.Scene` smoke/keyboard-navigation tests.

| Subsystem | Model checking (`explore` + `liveness` + `refine`) | Property-based testing + shrinking (`verify.property` / `compare`) | Required mutants (`verify.breaks`) |
| --- | --- | --- | --- |
| **Shopify Dashboard** | Single-flight refresh & 4-min `/v1/sync/today` throttle; stale token responses discarded; store cycling/focus invariants; fair liveness from `Loading` -> `Ready`/`Error` | Generated KPI numbers/currency/percent/comma formatting (`verify.compare` vs `Model.js`), 7-day chart scaling & NaN/negative guards, Worker/AI/Cloudflare JSON fuzzing, hex color sanitization | Overlapping syncs allowed; stale response overwrites newer refresh; out-of-bounds `storeIdx` |
| **PanelRouter** | ≤1 exclusive overlay open (`evo.dock`, `evo.power`, `evo.sys.menu`, `evo.sys.clipboard`, `evo.sys.runner`); `hide`/`Esc` always closes; `toggle` involutive; keyboard focus `None` when closed | Random action walks (`Spec.walk`), canonical ID aliasing, payload JSON round-trip | Two exclusive overlays open at once; focus stuck `Exclusive` after close |
| **Bar & Clock** | `Mapped` reserves height 28 + exclusive zone 28; `Hidden` reserves 0; `Start`/`Stop`/`Tick` deadlock-free; fair `Tick` liveness | Generated `(Timestamp, offset_secs)` -> `ddd d HH:mm` across timezones, midnight, leap years; bar section layout math | Exclusive zone stays 28 after `Stop`; empty clock label |
| **Hyprland State** | Active workspace belongs to a known monitor; output hotplug/disconnect never leaves orphaned bar or dangling focus | Fuzzed `.socket2.sock` streams (arbitrary/truncated UTF-8) never panic | Monitor removal leaves bar targeting removed output |
| **Lock + Idle + PAM** | Lock refuses to arm without valid PAM session; all outputs get lock surfaces; overlays suppressed while locked; failed auth never unlocks; valid auth eventually unlocks; single `sleep-lock` guard | Password byte zeroing & timeout math | Unlock on auth failure; panel opens over active lock |
| **Polkit Agent** | ≤1 active prompt; cookie/PID/command always matches queued `pkexec` request; cancel clears credentials | Generated action/message/cookie sanitization | Stale cookie approves a newer `pkexec` request |
| **Notifications** | Queue bounded; expired notices leave visible stack under fair ticks; DND suppresses popups while preserving history | Urgency/duration clamping, markup stripping, replacement IDs | Expired notification stuck forever |
| **IPC & Config** | `shell.json` overlay merge preserves defaults; IPC framing never drops or reorders replies | Generated `shell.json` overlays & IPC JSON round-trips, malformed frame rejection | Partial user config wipes bar layout |
| **Evosync** | No concurrent sync on same account/folder; conflict never silently overwrites newer local/remote edit; cancel returns to idle | Path normalization, ignore-rule matching, state serialization, `verify.compare` vs Go | Concurrent sync starts; conflict drops local edit |

## Phased migration

Run `blood test`, `blood check`, and `blood lint` at the end of every phase.

### Phase 0: Unified `v0.0.21` toolchain, low-VRAM `wgpu-native`, and `evoplayer` polish
- Download `blood-0.0.21-linux-x86_64.tar.gz` to `~/.blood/toolchains/v0.0.21` and switch `~/.blood/default` to `v0.0.21`.
- Upgrade [`evoplayer`](/home/seb/Projects/evoplayer) from `v0.0.19` to `v0.0.21` (update `scripts/install`, fix any `v0.0.20`/`v0.0.21` breaking changes, pass all 6 `verify_tests.blood` suites).
- Keep Clang 23.1.7, `lld`, and [`/home/seb/.local/libexec/blood-cc`](/home/seb/.local/libexec/blood-cc) (`-fno-gnu-inline-asm` filter).
- Build `wgpu-native` v29 from source with `memory_hints: wgt::MemoryHints::MemoryUsage` and install to `/usr/local/lib/libwgpu_native.so` + `/usr/local/include/webgpu/`.
- Wrap unchanged `evoplayer-panel` subtrees in `v.col_rev`/`v.row_rev` (and cap viz `StreamTick` redraws) to cut playback CPU from 29% down to < 5%.
- Gate: `evoplayer` builds & passes `blood test` on `v0.0.21`; `evoplayer-panel` VRAM drops from 248 MiB to < 80 MiB and playback CPU drops to < 5%.

### Phase 1: Shopify Dashboard (`evodash` — first daily-driver win)
- Create `/home/seb/Projects/hyprdots/evoshell-blood` workspace (`workspace.blood`) with `core`, `config`, `proc`, `theme`, `charts`, and `dashboard`.
- Port [`evoshell/modules/shopify`](/home/seb/Projects/hyprdots/evoshell/modules/shopify) (3,774 lines QML/JS + 5 scripts) into native Blood `evodash` (`ui.app.Runner`, titled `"Dashboard"`, workspace 10):
  - **Left column (Stores):** `TGS` & `IN` (or dynamic `GET /v1/sites`), `/v1/sync/today` (4-minute throttle) + `GET /v1/dashboard` via `curl` with bearer token from `pass show apps/daymarketing-data/api-token`; Revenue, Cost of sales, Sessions, Ad spend `StatCard`s + 7-day `ComboChart` / `Sparkline` in `v.canvas`; click store title to focus/unfocus; `Tab`/`Shift+Tab`/`n`/`p` cycle stores; `r` refresh; `q`/`Esc` close.
  - **Right column:** Apps & Scraping (`monitor.day.technology`, left-click opens matching section), AI Usage (Grok/Gemini/Claude tokens, 7-day bar chart, and 5h/weekly quota countdowns—replacing `grok/bin/cursor-usage` forks), and Cloudflare Glance (reads `~/.cache/evoshell/cloudflare/status.json`).
  - **Live theme sync:** Watch `~/.themes/current` / `theme.json` using `evoplayer`'s reactive palette pattern.
- Cutover Phase 1 immediately:
  - Point `Super+Alt+S` and startup dashboard launch from Quickshell `evo.shopify` to `evodash`; remove `"evo.shopify"` from `shell.json` `openOnStart`.
- Gate: `dashboard` `verify_tests.blood` (`Spec.explore` `Proof.Proved` + `liveness` + `refine` + `verify.breaks` + `verify.property` + `ui.FakeShell`) passes; RSS < 60 MB, VRAM < 60 MiB, idle CPU < 0.5%.

### Phase 2: Verified core daemon, Hyprland IPC, and `evo` CLI
- Port [`ShellConfig.qml`](/home/seb/Projects/hyprdots/evoshell/ShellConfig.qml) (`shell.json` merge) and [`PanelRouter.qml`](/home/seb/Projects/hyprdots/evoshell/PanelRouter.qml) routing rules into `core`.
- Implement Hyprland command + `.socket2.sock` event client in `hypr` using `Window.watch_fd` / `std.sys.Poll`.
- Implement Unix JSON IPC server (`$XDG_RUNTIME_DIR/evoshell-blood.sock`) supporting `shell.{ping,summon,hide,toggle}` and direct module targets matching [`evoshell/bin/_ipc`](/home/seb/Projects/hyprdots/evoshell/bin/_ipc).
- Implement native `evo` CLI (`player`, `system`, `ipc`, `notify`).
- Gate: `PanelRouter`, `HyprState`, `Config`, and `IPC` models all `Proof.Proved` with conformance + mutation gates; `evo ipc shell ping` < 10 ms.

### Phase 3: Single-process multi-surface bar and core system modules
- Stand up single-process `evoshell` using `Window.open_layer` + `ui.Session` + `Window.watch_fd` + connector-name `wl_output.name` C shim (`HDMI-A-1`).
- Port `bar` (1,404 lines) + core widgets/panels:
  - `clock` (1,205), `workspaces` (Hyprland IPC), `audio` (151) + `osd` (283), `battery` (475), `network` (938, reading `/proc/net/dev` directly) + `wifi` (1,267), `bluetooth` (1,097), `monitors` (3,284), `now-playing` (1,692 — talks directly to Blood `evoplayer` Unix socket), `wallpaper` (still images + fade), `settings` (864).
- Gate: Live bar + popups work on `HDMI-A-1` beside Quickshell; `Bar`/`Clock` models `Proof.Proved`; VRAM < 60 MiB.

### Phase 4: Interactive overlays, launchers, and notifications
- Add `ffi_linux` shims for outside-click dismiss shield ([issue #784](https://github.com/anomalyco/blood/issues/784)), `wlr-data-control`, `zwlr-foreign-toplevel-management`, and C `libdbus` `org.freedesktop.Notifications` bridge.
- Port `runner` (1,422), `menu` (2,046), `power` (218), `dock` (729), `taskbar` (587), `calculator` (368), `clipboard` (30) + `clipboard-menu` (1,002), and `notifications` (647).
- Gate: Overlay + Notification models `Proof.Proved` with mutation gates; `ui.FakeShell` keyboard navigation tests pass.

### Phase 5: Privileged and D-Bus shell services
- Port `lock` (1,071) using `ext-session-lock-v1` + `libpam` C shim across all 4 outputs, with built-in idle timeout (`idle.lock: 1200`) and single-instance lid/sleep-lock handling (replacing the bash `sleep-lock` scripts).
- Port `polkit` (858) and `tray` (921) using standalone C `libdbus` bridges (`evoplayer/mpris/bridge.c` pattern), verified against [`scripts/polkit-test.sh`](/home/seb/Projects/hyprdots/scripts/polkit-test.sh).
- Gate: Lock + Polkit models `Proof.Proved` with mutation gates; live 4-monitor lock/unlock and `pkexec` prompts pass.

### Phase 6: Remaining domain widgets and dashboards
- Port remaining active modules (all HTTPS via `proc` `curl`/OpenSSL FFI, reusing `charts`):
  - `weather` (2,050), `stocks` (786), `steam` (632), `github` (1,508), `watch` (950), `secmon` (1,367 — event-driven single fetch, fixing the 4× boot burst), `webtheme` (1,798), `cloudflare` (3,521).
- Drop disabled `grok` module (1,255 lines; AI usage already lives natively in Phase 1's `evodash`).

### Phase 7: Remove last Go daemon (`evosync`)
- Rewrite [`/home/seb/Projects/evosync`](/home/seb/Projects/evosync) (~17 Go files: `rclone` / Google Drive sync daemon, watcher, status, CLI) in Blood on the same `v0.0.21` toolchain, reusing `ipc`, `proc`, `config`, and `curl`/OpenSSL FFI.
- Port `evoshell/modules/evosync` (1,633 lines) to talk to Blood `evosync`.
- Gate: `Evosync` sync/conflict models `Proof.Proved` + `verify.compare` vs Go + mutation gates; RSS < 25 MB, idle CPU < 2%.

### Phase 8: Final parity, cutover, and Quickshell + Go removal
- Measure full Blood desktop (`evoshell` + `evodash` + `evoplayer` + `evosync`) against the 2026-12-24 baseline across RSS, VRAM, idle CPU, startup time, and IPC latency.
- Switch `evoshell.service` (`evo system start`) and `evo ipc` to the Blood binary on `$XDG_RUNTIME_DIR/evoshell.sock`, update Hyprland rules in [`.config/hypr`](/home/seb/Projects/hyprdots/.config/hypr), and soak.
- Remove Quickshell QML sources, drop `quickshell` from [`.install/packages.txt`](/home/seb/Projects/hyprdots/.install/packages.txt), and remove Go `evosync` (zero Quickshell and zero Go remaining).

## Key risks and mitigations

- **Plan persistence:** `evoshell/bin/clean` empties `~/.cursor/plans`—copy this plan into `/home/seb/Projects/hyprdots/docs/blood-migration.md` before running `clean`.
- **Blood pre-alpha churn:** Keep all repos pinned to one exact compiler (`v0.0.21`) and upgrade deliberately in one coordinated commit when upstream `pkg/ui` lands right-click, IME, `ui.app` layer-shell, or issue #784.
- **Linux UI gaps (`pkg/ui`):** Isolate every Wayland/D-Bus shim in `ffi_linux` so shims delete cleanly as Blood adds native support; keep all secondary actions reachable via left-click + keyboard until right/middle click lands.
- **GPU VRAM across multiple windows:** Custom `wgpu-native` (`MemoryHints::MemoryUsage`) in Phase 0 + single-process multi-surface `evoshell` prevents VRAM multiplication across `evoshell`, `evodash`, and `evoplayer-panel`.
