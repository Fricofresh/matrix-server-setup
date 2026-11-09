#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

ENV_FILE="$1"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required to manage .env values. Please install it." >&2
  exit 1
fi

generate_secret() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 24
  else
    python3 -c 'import secrets; print(secrets.token_hex(24))'
  fi
}

set_env() {
  local key="$1"
  local value="$2"

  python3 - "$ENV_FILE" "$key" "$value" <<'PY'
import os
import shlex
import sys
from pathlib import Path

path, key, value = sys.argv[1:]
path = Path(path)
lines = path.read_text().splitlines()
replacement = f"{key}={shlex.quote(value)}"
found = False

for i, line in enumerate(lines):
    if line.startswith(f"{key}="):
        lines[i] = replacement
        found = True

if not found:
    lines.append(replacement)

tmp = path.with_name(path.name + ".tmp")
tmp.write_text("\n".join(lines) + "\n")
os.chmod(tmp, 0o600)
os.replace(tmp, path)
PY
}

prompt_or_generate() {
  local key="$1"
  local current="${!key-}"
  local value=""

  if [[ -n "$current" && "$current" != "change-me" ]]; then
    if ! grep -q "^${key}=" "$ENV_FILE"; then
      set_env "$key" "$current"
    fi
    return
  fi

  if [[ -t 0 ]]; then
    read -r -s -p "Enter $key (leave blank to generate): " value || true
    echo
  fi

  [[ -n "$value" ]] || value="$(generate_secret)"
  set_env "$key" "$value"
}

if [[ ! -f "$ENV_FILE" ]]; then
  touch "$ENV_FILE"
  chmod 600 "$ENV_FILE"
fi

set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

if [[ -z "${DOMAIN-}" || "$DOMAIN" == "example.com" ]]; then
  DOMAIN=""
  if [[ -t 0 ]]; then
    read -r -p "Enter DOMAIN: " DOMAIN || true
  fi
  [[ -n "$DOMAIN" ]] || {
    echo "DOMAIN is required. Set it in $ENV_FILE or run this script interactively." >&2
    exit 1
  }
  set_env DOMAIN "$DOMAIN"
fi

if [[ -z "${SERVER_IP-}" ]]; then
  if command -v ip >/dev/null 2>&1; then
    SERVER_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "src") { print $(i + 1); exit }}')"
  fi
  if [[ -z "${SERVER_IP-}" ]]; then
    SERVER_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
  fi
  if [[ -z "${SERVER_IP-}" && -t 0 ]]; then
    read -r -p "Enter SERVER_IP: " SERVER_IP || true
  fi
  [[ -n "${SERVER_IP-}" ]] || {
    echo "SERVER_IP is required. Set it in $ENV_FILE or run this script interactively." >&2
    exit 1
  }
  set_env SERVER_IP "$SERVER_IP"
fi

for key in \
  POSTGRES_PASSWORD \
  NPM_DB_PASSWORD \
  NPM_DB_ROOT_PASSWORD \
  TURN_SHARED_SECRET \
  SYNAPSE_MACAROON_SECRET \
  SYNAPSE_FORM_SECRET \
  SYNAPSE_REGISTRATION_SECRET; do
  prompt_or_generate "$key"
done

for entry in \
  "DEFAULT_TIMEZONE=UTC" \
  "SYNAPSE_VERSION=latest" \
  "POSTGRES_VERSION=latest" \
  "ELEMENT_VERSION=latest" \
  "NPM_VERSION=latest" \
  "MARIADB_VERSION=latest" \
  "COTURN_VERSION=latest" \
  "KETESA_VERSION=latest" \
  "NGINX_VERSION=alpine"; do
  key="${entry%%=*}"
  default="${entry#*=}"
  [[ -n "${!key-}" ]] || set_env "$key" "$default"
done

chmod 600 "$ENV_FILE"

echo "Environment variables verified."
