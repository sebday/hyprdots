# GitHub

![Bar panel](preview.png)

EvoShell bar widget for GitHub contributions: today's count, 30-day stats, an activity heatmap, and local dirty repos under folders you choose.

## Install

EvoShell discovers `modules/github/manifest.json` at startup. Add `{ "id": "evo.github" }` to a bar layout section in `shell.json` and run `evo system restart`.

## Requirements

- `gh`, `jq`, `git` and `bash`
- GitHub auth via `gh` (`gh` comes from mise)
- `grok` (or another supported agent) for the commit buttons

## Auth

The widget calls `gh api graphql`. `gh` is the mise shim when it is on `PATH` and logged in, otherwise the installed binary under the mise data directory.

```bash
gh auth login
```

## Settings

Inline on the `evo.github` bar entry:

| Key | Default | What it does |
|---|---|---|
| `refreshMinutes` | `15` | Background refresh interval for contributions and repos |
| `repoRoots` | unset | Folders to scan for dirty git repos (`~/` is expanded) |
| `agent` | `grok` | Agent for Commit: `grok`, `claude`, `codex` or `opencode` |

```json
{
  "id": "evo.github",
  "repoRoots": [
    { "path": "~/projects", "label": "projects" },
    { "path": "~/work", "label": "work" }
  ]
}
```

## Local repos

Without `repoRoots`, the panel detects `~/projects`, `~/Projects`, `~/work` and `~/Work` and asks which to scan. Saving writes `repoRoots` to the bar entry through `shell.updateEntryInline` (stored in `shell.json`).

Repos with local changes or unpushed commits appear in the panel. A dirty repo row ends with a commit icon after the status pill. The rest of the row is not clickable. Commit runs one headless agent turn (`bin/agent-prompt`) that reviews, stages and commits without pushing. Each dirty repo can start its own commit, so several repos can commit at once. While a repo is committing, that row icon spins and the other dirty rows stay available. `Commit all` spins the header icon and works through the remaining dirty repos one after another. `Push all` works through the unpushed repos one after another. Finish and failure results arrive as desktop notifications. The default `grok` commit agent uses the `composer-2.5` pin.

## IPC

```bash
evo ipc evo.github toggle
evo ipc evo.github refresh
evo ipc shell toggle evo.github
```

| Call | Action |
|---|---|
| `open` / `show` | Open the panel |
| `close` / `hide` | Close the panel |
| `toggle` | Toggle the panel |
| `detach` | Detach the panel into a tiled window |
| `refresh` | Refresh contributions and repos |

## Helpers

```bash
bin/github-status [--refresh]
bin/repo-dirty-status [--refresh] --roots '[{"path":"~/projects"}]'
bin/repo-settings detect
```

## Data

- `$EVOSHELL_CACHE/github/github.json`, `$EVOSHELL_CACHE/github/repo-dirty.json`

Network: https://api.github.com/graphql via `gh`.
