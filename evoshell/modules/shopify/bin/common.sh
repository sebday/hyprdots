#!/usr/bin/env bash
# Shared config, worker HTTP, and cache helpers for evo.shopify.

_evo_paths_lib="${EVOSHELL_LIB:-$HOME/.local/lib/evoshell/bin}/evo-paths-lib"
if [[ -r "$_evo_paths_lib" ]]; then
  # shellcheck source=/dev/null
  source "$_evo_paths_lib"
fi
EVOSHELL_CONFIG="${EVOSHELL_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/evoshell}"
EVOSHELL_CACHE="${EVOSHELL_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/evoshell}"

for _secrets in \
    "${EVOSHELL_BIN:-}/evo-secrets-lib" \
    "${EVOSHELL_ROOT:-$HOME/Projects/evoshell/evoshell}/bin/evo-secrets-lib" \
    "${EVOSHELL_LIB:-$HOME/.local/lib/evoshell/bin}/evo-secrets-lib"; do
  if [[ -r "$_secrets" ]]; then
    # shellcheck source=/dev/null
    source "$_secrets"
    break
  fi
done
unset _secrets

EVO_BAR_CACHE_DIR="${EVO_BAR_CACHE_DIR:-${EVOSHELL_CACHE}/shopify/bar}"
EVO_THEME_DIR="${EVO_THEME_DIR:-$HOME/.themes/current}"

# Effective {shopify: ...} config. The panel passes the shell config in
# EVO_SHOPIFY_CONFIG; run by hand, read shell.json.
evo_shopify_config() {
  if [[ -n "${EVO_SHOPIFY_CONFIG:-}" ]]; then
    printf '%s' "$EVO_SHOPIFY_CONFIG"
    return 0
  fi
  local base="${EVOSHELL_ROOT:-$HOME/Projects/evoshell/evoshell}/shell.json"
  local user="${EVOSHELL_CONFIG:-$HOME/.config/evoshell}/shell.json"
  if [[ -f "$base" && -f "$user" ]]; then
    /usr/bin/jq -sc '{shopify: ((.[0].shopify // {}) * (.[1].shopify // {}))}' "$base" "$user" 2>/dev/null || echo '{}'
  elif [[ -f "$user" ]]; then
    /usr/bin/jq -c '{shopify: (.shopify // {})}' "$user" 2>/dev/null || echo '{}'
  elif [[ -f "$base" ]]; then
    /usr/bin/jq -c '{shopify: (.shopify // {})}' "$base" 2>/dev/null || echo '{}'
  else
    echo '{}'
  fi
}

evo_worker_api_token() {
  local token="${ECOMMERCE_API_TOKEN:-}"
  if [[ -z "$token" ]] && declare -F evo_secrets_get >/dev/null 2>&1; then
    token="$(evo_secrets_get ECOMMERCE_API_TOKEN 2>/dev/null || true)"
  fi
  token="${token%%$'\n'*}"
  token="${token%$'\r'}"
  [[ -n "$token" ]] || return 1
  case "$token" in *'"'*|*\\*) return 1 ;; esac
  printf '%s' "$token"
}

evo_worker_curl() {
  local url=$1 token max=1048576 resp
  token="$(evo_worker_api_token)" || return 1
  [[ $url == https://* ]] || return 1
  resp=$(
    printf '%s\n' "header = \"Authorization: Bearer ${token}\"" \
      | /usr/bin/curl -q -sS --fail --config - \
          --proto '=https' --proto-redir '=https' \
          --max-time 25 --connect-timeout 5 --max-filesize "$max" --noproxy '*' \
          -- "$url" \
      | /usr/bin/head -c $((max + 1))
  ) || return 1
  [ ${#resp} -le "$max" ] || return 1
  printf '%s' "$resp"
}

evo_worker_post() {
  local url=$1 token max=1048576 resp
  token="$(evo_worker_api_token)" || return 1
  [[ $url == https://* ]] || return 1
  resp=$(
    printf '%s\n' \
      "header = \"Authorization: Bearer ${token}\"" \
      'header = "Content-Type: application/json"' \
      | /usr/bin/curl -q -sS --fail --config - \
          --proto '=https' --proto-redir '=https' \
          --max-time 120 --connect-timeout 5 --max-filesize "$max" --noproxy '*' \
          -X POST -- "$url" \
      | /usr/bin/head -c $((max + 1))
  ) || return 1
  [ ${#resp} -le "$max" ] || return 1
  printf '%s' "$resp"
}

evo_bar_cache_path() {
  printf '%s/%s.json' "$EVO_BAR_CACHE_DIR" "$1"
}

evo_private_dir() {
  local dir="$1"
  mkdir -p -m 700 "$dir" || return 1
  [[ ! -L "$dir" ]] || return 1
  [[ -d "$dir" ]] || return 1
  [[ "$(stat -c %u "$dir")" == "$(id -u)" ]] || return 1
  find "$dir" -mindepth 1 -maxdepth 1 ! -type f -exec rm -rf -- {} + 2>/dev/null || true
  find "$dir" -mindepth 1 -maxdepth 1 -type f -exec chmod 600 -- {} + 2>/dev/null || true
}

evo_read_bounded() {
  local file="$1" max="${2:-262144}" size data
  [[ -e "$file" && ! -L "$file" ]] || return 1
  size=$(stat -c %s "$file" 2>/dev/null) || return 1
  [[ "$size" =~ ^[0-9]+$ ]] || return 1
  (( size <= max )) || return 1
  data=$(/usr/bin/dd if="$file" iflag=nofollow,nonblock,count_bytes,fullblock bs=1 count="$size" status=none) || return 1
  printf '%s' "$data"
}

evo_bar_cache_read_any() {
  local key="$1" path content
  path="$(evo_bar_cache_path "$key")"
  content="$(evo_read_bounded "$path")" || return 1
  [[ -n "${content//[[:space:]]/}" ]] || return 1
  printf '%s' "$content"
}

evo_bar_cache_write() {
  local key="$1" path tmp
  evo_private_dir "$EVO_BAR_CACHE_DIR" || return 1
  path="$(evo_bar_cache_path "$key")"
  umask 077
  tmp="$(/usr/bin/mktemp -p "$EVO_BAR_CACHE_DIR" .cache.XXXXXXXXXX)" || return 1
  cat >"$tmp" || { rm -f -- "$tmp"; return 1; }
  mv -f -T -- "$tmp" "$path"
}
