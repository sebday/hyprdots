# Stocks

![Bar panel](preview.png)

Bar widget for Kraken BTC and Trading 212 SPCX. Each market is its own bar icon: live price, P/L, a 30-day candlestick chart, and three headlines at the bottom of the panel.

Prices refresh every 5 minutes, including the figure on the bar. Headlines refresh once a day. Click a market header to open TradingView (BTC) or Trading 212 (SPCX). The BTC panel shows the secmon node height and sync progress in the top right.

## Two icons

Place one layout entry per market in `shell.json`:

```json
{ "id": "evo.stocks", "market": "btc" },
{ "id": "evo.stocks", "market": "spcx" }
```

## Headlines

`bin/market-news` asks for three headlines and caches them for 24 hours. It runs `grok -p` on `grok-4.7[fast=true]` at high effort. Shell and file edits are disallowed; web search stays on.

This module ships with evoshell. The plugin id is `evo.stocks`. Widget ids are `evo.stocks.btc` and `evo.stocks.spcx`.

## Requirements

- `curl`, `jq`, and `bash` on `PATH`
- Kraken API key with read access to balances and trades
- Trading 212 API key for the SPCX position

## Auth

Store credentials in `pass`:

```bash
pass insert evoshell/kraken/panel-key
pass insert evoshell/kraken/panel-secret
pass insert evoshell/trading212/api-key
pass insert evoshell/trading212/api-secret
```

## IPC

```bash
evo ipc evo.stocks.btc toggle
evo ipc evo.stocks.spcx toggle
evo ipc evo.stocks.btc refresh
evo ipc evo.stocks.spcx refresh
```

Removing the module does not delete:

- `~/.cache/evoshell/stocks/`
- `pass` entries under `evoshell/kraken/` and `evoshell/trading212/`

Network: https://api.kraken.com, https://query1.finance.yahoo.com, https://live.trading212.com, https://monitor.day.technology/api/security, and the default agent's API for the daily headlines.
