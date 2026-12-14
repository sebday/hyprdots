# Cloudflare

![Bar panel](preview.png)

Bar widget for Cloudflare account resources, usage meters, and zones. The panel is one column. It opens on the account overview. The zones icon at the top right opens the zone list, the same way the other resource tiles open their lists. Zones are ordered by the latest day of traffic and then that day's requests. Clicking a zone replaces the panel with that zone: traffic, security settings (SSL mode, minimum TLS, Always HTTPS, HSTS, DNSSEC, SPF, DMARC), and an uptime check for each hostname. Clicking a tile lists every resource of that type, busiest first, and a row opens that resource. The account logo opens https://monitor.day.technology/. Proxied hosts are checked automatically; DNS-only hosts, often mail or verification records, are checked when clicked. The refresh button re-checks everything. Esc steps back from a resource to its list, then back to the overview, then closes the panel.

This module ships with evoshell. The plugin id is `evo.cloudflare`.

## Requirements

- `curl` and `bash` on `PATH`
- `pass` for API token storage (optional if you only use the bar after manual setup)

## Auth

The bar loads a Cloudflare API token from:

```bash
pass insert apps/cloudflare/read-all
```

Use a token with read access to Workers, Pages, R2, D1, Queues, KV, and Zones. Cache purge actions need the Cache Purge permission on the relevant zone.

## Settings

Widget options live on the bar layout entry in `shell.json`:

```json
{
  "id": "evo.cloudflare",
  "refreshIntervalSec": 60,
  "analyticsIntervalSec": 900,
  "deployRows": 8,
  "overviewDeployRows": 3,
  "errorRatePercent": 1,
  "workerRequestsPerDay": 0,
  "r2StorageGb": 0,
  "d1RowsReadPerDay": 0,
  "projectsRoot": ""
}
```

Set usage limits above zero to show Workers requests, R2 storage, and D1 rows read as meters. `projectsRoot` overrides the default scan of `~/projects`, `~/src`, `~/dev`, and `~/code` for local Wrangler project paths.

## IPC

```bash
evo ipc shell toggle evo.cloudflare
evo ipc evo.cloudflare refresh
```

Removing the module does not delete:

- `pass` entry `apps/cloudflare/read-all`

Network: https://api.cloudflare.com, plus one HTTPS request to each hostname shown in the uptime checks.
