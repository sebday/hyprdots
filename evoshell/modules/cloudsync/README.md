# CloudSync

EvoShell bar widget for CloudSync, the rclone replacement for Insync.

The Go daemon and CLI live in `~/Projects/cloudsync`. This module is the bar panel.

## Install

EvoShell discovers `modules/cloudsync/manifest.json` at startup. Add `{ "id": "evo.cloudsync" }` to a bar layout section and run `evo system restart`.

Build the daemon with `make -C ~/Projects/cloudsync`.

## Bar

| Click | Action |
|---|---|
| Left | Toggle the status panel |
| Middle | Open `/mnt/googlehome` |
| Right | Refresh |

## IPC

```bash
evo ipc shell toggle evo.cloudsync
evo ipc evo.cloudsync refresh
```

## Helper

```bash
bin/cloudsync-status popup|account-cache|pause|resume|sync|connect|open|folders|set-folder

Folder settings include a location control. It sets the local path for that Drive folder, for example `Videos` at `/mnt/external/Videos`, and leaves the old folder in place. A relocated folder also gets a root control that links it back under the account folder.
```
