# Watch

EvoShell bar widget for TV and Films stored on the home Google Drive.

The panel lists `gdrive-home:Videos/TV` and `gdrive-home:Videos/Films`. Names are shown without the video file extension. Search filters the current TV, episode, or film list. Each row shows a thumbnail cached under `~/.cache/evo-watch/thumbs`. Clicking a film or episode starts a localhost rclone HTTP server, opens the file in mpv, and closes the panel. Clicking a TV folder opens its episode list. Right-clicking a TV folder queues every video in that folder into mpv and closes the panel. In the bar popup the list shows at most 10 rows and scrolls when there are more. When the panel is detached into a window, the TV and Films lists fill the remaining height and scroll inside that area.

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
bin/watch-status play-folder 'Videos/TV/Show'
bin/watch-status thumb 'Videos/Films/Film.mp4' 123456
```
