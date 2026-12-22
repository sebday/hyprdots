# Dashboard

![Dashboard](preview.png)

Dashboard window for Shopify stores, monitor Apps and Scraping, AI usage, and Cloudflare. Stores sit on the left. Apps, Scraping, AI, and Cloudflare sit on the right. The usual tiled window is pinned to workspace 10.

This module ships with evoshell. Open it with Super+Alt+S, or:

```bash
evo ipc shell toggle evo.shopify
```

The window title is Dashboard.

## Requirements

- `jq` and `curl` on `PATH`
- `pass show evoshell/daymarketing-data/api-token`

### Worker API

```json
"shopify": {
  "apiUrl": "https://data.day.marketing",
  "pollIntervalMinutes": 5,
  "timezone": "Europe/London",
  "stores": [
    { "key": "DIY", "title": "DIY" },
    { "key": "TGS", "title": "TGS" }
  ]
}
```

`apiUrl` points at the Worker and must be `https://`. Auth is bearer-only from `pass show evoshell/daymarketing-data/api-token`.

On each refresh `shopify-status` posts `/v1/sync/today` (1-day Shopify/Ads/GA4, at most every 4 minutes), then reads `GET /v1/sites/:site/kpi/summary`. Stores come from `GET /v1/sites` when `stores` is omitted.

Each store shows Revenue, Cost of sales, Sessions, and Ad spend. The chart under those boxes is daily revenue for the last 7 days. DIY is cyan, TGS is blue, and IN is bright green.

Apps, Scraping, AI, and Cloudflare are labelled last 7 days. Apps and Scraping boxes open the matching monitor.day.technology section. The Cloudflare glance reads `~/.cache/evoshell/cloudflare/status.json`.

## Panel

| Key | Action |
|---|---|
| `q` / `esc` | Close |
| `r` | Refresh |
| Tab / Shift+Tab | Next / previous store |
| `n` / `p` | Next / previous store |

The panel runs `bin/shopify-status` for data and `bin/panel-config` for the poll interval and theme colours. Both go through `bin/panel-run`, which caps output and kills the command when the panel closes.

Removing the module does not delete:

- `~/.cache/evoshell/shopify/bar/`
- `~/.cache/evoshell/shopify/icons/`
- `pass` entry `evoshell/daymarketing-data/api-token`

Network: the configured HTTPS worker origin.
