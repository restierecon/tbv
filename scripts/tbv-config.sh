#!/bin/bash

tbv_config_file() { printf '%s\n' "${TBV_CONFIG:-$HOME/.tbv/config}"; }

tbv_conf() {
  local f key
  f=$(tbv_config_file)
  [ -f "$f" ] || return 0
  key=$(printf '%s' "$1" | sed 's/[][\.*^$/]/\\&/g')
  tr -d '\r' < "$f" | sed -n "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*//p" | tail -1 | sed 's/[[:space:]]#.*$//; s/[[:space:]]*$//'
}

tbv_conf_values() {
  local f prefix
  f=$(tbv_config_file)
  [ -f "$f" ] || return 0
  prefix=$(printf '%s' "$1" | sed 's/[][\.*^$/]/\\&/g')
  tr -d '\r' < "$f" | sed -n "s/^[[:space:]]*${prefix}[^=]*=[[:space:]]*//p" | sed 's/[[:space:]]#.*$//; s/[[:space:]]*$//' | grep -v '^$' || true
}

tbv_tier_model() {
  local tool="$1" tier="$2" v default_var
  [ "$tier" = "inherit" ] && { printf 'inherit\n'; return; }
  v=$(tbv_conf "model.$tier.$tool")
  [ -n "$v" ] || v=$(tbv_conf "model.$tier")
  if [ -z "$v" ]; then
    default_var="${tool}_tier_${tier}"
    v="${!default_var:-}"
  fi
  printf '%s\n' "$v"
}

tbv_conf_set() {
  local f key value tmp
  f=$(tbv_config_file) key="$1" value="$2"
  mkdir -p "$(dirname "$f")"
  tmp=$(mktemp)
  if [ -f "$f" ]; then
    awk -v k="$key" -v v="$value" '
      { line = $0; sub(/\r$/, "", line); probe = line; sub(/^[ \t]+/, "", probe) }
      index(probe, k) == 1 && substr(probe, length(k) + 1) ~ /^[ \t]*=/ { if (!done) print k "=" v; done = 1; next }
      { print }
      END { if (!done) print k "=" v }
    ' "$f" > "$tmp"
  else
    printf '%s=%s\n' "$key" "$value" > "$tmp"
  fi
  cat "$tmp" > "$f"
  rm -f "$tmp"
}
