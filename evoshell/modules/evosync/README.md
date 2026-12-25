# EvoSync

EvoShell bar widget for EvoSync.

The Go daemon and CLI live in the separate `evosync` repo next to hyprdots (`~/Projects/evosync` on the default layout). This module is the bar panel.

## Install

EvoShell discovers `modules/evosync/manifest.json` at startup. Add `{ "id": "evo.evosync" }` to a bar layout section and run `evo system restart`.

Hyprdots install clones and builds it with `bash scripts/link-evosync`.

## Bar

| Click | Action |
|---|---|
| Left | Toggle the status panel |
| Middle | Open the first account folder |
| Right | Refresh |

## IPC

```bash
evo ipc shell toggle evo.evosync
evo ipc evo.evosync refresh
```

## Helper

```bash
bin/evosync-status popup|account-cache|pause|resume|sync|add|remove|connect|open|folders|set-folder

Folder settings include a location control. It sets the local path for that Drive folder, for example `Videos` at `/mnt/external/Videos`, and leaves the old folder in place. A relocated folder also gets a root control that links it back under the account folder.
```
