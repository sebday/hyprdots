# Watch

EvoShell bar widget for TV and Films stored on the home Google Drive.

The panel lists `gdrive-home:Videos/TV` and `gdrive-home:Videos/Films`. Clicking a title starts a localhost rclone HTTP server and opens the file in mpv.

## Install

EvoShell discovers `modules/watch/manifest.json` at startup. Add `{ "id": "evo.watch" }` to a bar layout section and run `evo system restart`.

## Bar

| Click | Action |
|---|---|
| Left | Toggle the Watch panel |
| Right | Refresh |

## IPC

```bash
evo ipc shell toggle evo.watch
evo ipc evo.watch refresh
```

## Helper

```bash
bin/watch-status list
bin/watch-status play 'Videos/TV/Show/episode.mkv'
```
