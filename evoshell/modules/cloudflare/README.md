# Cloudflare

Cloudflare status service and Dashboard glance. The bar icon and its panel are not mounted. `Service.qml` polls the monitor Cloudflare API and writes `~/.cache/evoshell/cloudflare/status.json`. The Dashboard glance reads that cache.

This module ships with evoshell. The plugin id is `evo.cloudflare`.

## Requirements

- `curl`, `jq`, and `bash` on `PATH`
- `pass` for the API token and account id

## Auth

```bash
pass insert apps/cloudflare/read-all
pass insert apps/cloudflare/account-id
```

Use a token with read access to Workers, Pages, R2, D1, Queues, KV, Zones, and billing. `cloudflare-status` reads the token and account id from pass, adds billing and Workers AI neurons when both are present, and writes `account.id` into the status JSON. If the account id is missing, billing enrichment is skipped and Dashboard links fall back to `https://dash.cloudflare.com/`.

The bearer token is passed to curl on stdin with `--config -`.

## Glance

The Dashboard Cloudflare heading opens `$MONITOR_URL/cloudflare` (when `MONITOR_URL` is configured). Neurons and period spend open the Cloudflare dashboard when `account.id` is cached. Other tiles open the matching monitor Cloudflare sections.

## IPC

```bash
evo ipc evo.cloudflare refresh
```

Removing the module does not delete:

- `pass` entry `apps/cloudflare/read-all`
- `pass` entry `apps/cloudflare/account-id`

Network: configured `MONITOR_URL` and https://api.cloudflare.com.
