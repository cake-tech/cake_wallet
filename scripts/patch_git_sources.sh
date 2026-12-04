#!/bin/bash
set -euo pipefail

cargo_config="${CARGO_HOME:-$HOME/.cargo}/config.toml"
mkdir -p "$(dirname "$cargo_config")"
touch "$cargo_config"

if ! grep -Eq '^[[:space:]]*git-fetch-with-cli[[:space:]]*=' "$cargo_config"; then
  if grep -Eq '^\[net\][[:space:]]*$' "$cargo_config"; then
    tmp="$(mktemp)"
    awk '
      BEGIN { done = 0 }
      {
        print
        if (!done && $0 ~ /^\[net\][[:space:]]*$/) {
          print "git-fetch-with-cli = true"
          done = 1
        }
      }
    ' "$cargo_config" > "$tmp"
    mv "$tmp" "$cargo_config"
  else
    printf '\n[net]\ngit-fetch-with-cli = true\n' >> "$cargo_config"
  fi
fi

# Longer prefixes win over a generic https://github.com/ rewrite.
rewrite() {
  local from="$1"
  local to="$2"
  git config --global --unset-all "url.${to}.insteadOf" || true
  git config --global "url.${to}.insteadOf" "$from"
}

rewrite \
  "https://github.com/breez/boltz-client" \
  "https://github.com/MrCyjaneK/breez_boltz_client_archive"
