#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

ENV_FILE="$1"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=scripts/bridges/common.sh
source "$ROOT_DIR/scripts/bridges/common.sh"

generate_secret() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 24
  else
    dd if=/dev/urandom bs=24 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n'
  fi
}

set_env() {
  local key="$1"
  local value="$2"
  local quoted
  local tmp

  # Single quotes are understood by both `source` and Docker Compose's .env
  # parser, unlike bash's %q output (e.g. `foo\ bar`), which Compose reads
  # literally. Reject the only characters that cannot be represented safely.
  if [[ "$value" == *"'"* || "$value" == *$'\n'* ]]; then
    echo "Value for $key must not contain single quotes or newlines." >&2
    return 1
  fi
  quoted="'$value'"

  tmp="$(mktemp "${ENV_FILE}.XXXXXX")"

  if ! ENV_KEY="$key" ENV_VALUE="$quoted" awk '
    BEGIN {
      key = ENVIRON["ENV_KEY"]
      value = ENVIRON["ENV_VALUE"]
      found = 0
    }
    index($0, key "=") == 1 {
      print key "=" value
      found = 1
      next
    }
    { print }
    END {
      if (!found) {
        print key "=" value
      }
    }
  ' "$ENV_FILE" >"$tmp"; then
    rm -f "$tmp"
    return 1
  fi

  chmod 600 "$tmp"
  mv -f "$tmp" "$ENV_FILE"
}

remove_env() {
  local key="$1"
  local tmp

  tmp="$(mktemp "${ENV_FILE}.XXXXXX")"

  if ! ENV_KEY="$key" awk '
    BEGIN { key = ENVIRON["ENV_KEY"] }
    index($0, key "=") != 1 { print }
  ' "$ENV_FILE" >"$tmp"; then
    rm -f "$tmp"
    return 1
  fi

  chmod 600 "$tmp"
  mv -f "$tmp" "$ENV_FILE"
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

is_valid_ipv4() {
  local ip="$1" octet
  [[ "$ip" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  for octet in "${BASH_REMATCH[@]:1}"; do
    (( 10#$octet <= 255 )) || return 1
  done
  return 0
}

is_public_ipv4() {
  local ip="$1" second="${1#*.}"
  is_valid_ipv4 "$ip" || return 1
  case "$ip" in
    0.* | 10.* | 127.* | 169.254.* | 192.168.*) return 1 ;;
  esac
  second="${second%%.*}"
  case "$second" in
    # 172.16.0.0/12 (private)
    16 | 17 | 18 | 19 | 20 | 21 | 22 | 23 | 24 | 25 | 26 | 27 | 28 | 29 | 30 | 31)
      [[ "${ip%%.*}" == 172 ]] && return 1
      ;;
    # 100.64.0.0/10 (carrier-grade NAT, RFC 6598)
    64 | 65 | 66 | 67 | 68 | 69 | 70 | 71 | 72 | 73 | 74 | 75 | 76 | 77 | 78 | 79 | \
    80 | 81 | 82 | 83 | 84 | 85 | 86 | 87 | 88 | 89 | 90 | 91 | 92 | 93 | 94 | 95 | \
    96 | 97 | 98 | 99 | 100 | 101 | 102 | 103 | 104 | 105 | 106 | 107 | 108 | 109 | \
    110 | 111 | 112 | 113 | 114 | 115 | 116 | 117 | 118 | 119 | 120 | 121 | 122 | \
    123 | 124 | 125 | 126 | 127)
      [[ "${ip%%.*}" == 100 ]] && return 1
      ;;
  esac
  return 0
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

# SERVER_IP is only consumed by Coturn (external-ip= in turnserver.conf) and
# referenced in the README while setting up the DNS A records. The rest of the
# stack is reached via domain names through the reverse proxy, so it is only
# required when Coturn (STUN/TURN) is enabled.
case "${COTURN_ENABLED:-false}" in
  [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss] | [Oo][Nn] | 1) coturn_on="true" ;;
  *) coturn_on="false" ;;
esac

case "${NPM_ENABLED:-false}" in
  [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss] | [Oo][Nn] | 1) npm_on="true" ;;
  *) npm_on="false" ;;
esac

# Older versions stored a COMPOSE_FILE list in .env. Remove it so Compose uses
# its normal lookup and auto-loads docker-compose.override.yml when present.
remove_env COMPOSE_FILE

if [[ -z "${SERVER_IP-}" ]]; then
  SERVER_IP=""
  server_ip_auto=""
  if command -v ip >/dev/null 2>&1; then
    SERVER_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "src") { print $(i + 1); exit }}')"
  fi
  if [[ -z "$SERVER_IP" ]]; then
    SERVER_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
  fi
  [[ -n "$SERVER_IP" ]] && server_ip_auto="1"

  if [[ -n "$SERVER_IP" ]] && ! is_public_ipv4 "$SERVER_IP"; then
    echo "Note: auto-detected SERVER_IP '$SERVER_IP' does not look like a public IPv4 address. On a server behind NAT this is the internal IP; TURN clients need the public one." >&2
  fi

  # Re-prompt when the detected address is unusable for TURN or nothing was
  # detected at all.
  if [[ -z "$SERVER_IP" ]] || {
    [[ "$coturn_on" == "true" ]] && ! is_public_ipv4 "$SERVER_IP"
  }; then
    if [[ -t 0 ]]; then
      server_ip_input=""
      read -r -p "Enter SERVER_IP (public IPv4 of this server): " server_ip_input || true
      if [[ -n "$server_ip_input" ]]; then
        SERVER_IP="$server_ip_input"
        server_ip_auto=""
      fi
    fi
  fi

  if [[ -z "$SERVER_IP" ]]; then
    if [[ "$coturn_on" == "true" ]]; then
      echo "SERVER_IP is required when COTURN_ENABLED=true. Set it in $ENV_FILE or run this script interactively." >&2
      exit 1
    fi
    echo "Note: SERVER_IP is not set. It is only needed for Coturn/TURN and the DNS A records described in the README." >&2
  else
    # Never silently feed an auto-detected private IP to Coturn: external-ip=
    # must be the public address that TURN clients reach.
    if [[ "$coturn_on" == "true" && -n "$server_ip_auto" ]] && ! is_public_ipv4 "$SERVER_IP"; then
      echo "SERVER_IP '$SERVER_IP' was auto-detected and is not a public IPv4 address. With COTURN_ENABLED=true, external-ip= must be the public IP; set SERVER_IP=<public ip> explicitly in $ENV_FILE and re-run." >&2
      exit 1
    fi
    set_env SERVER_IP "$SERVER_IP"
  fi
fi

if [[ -n "${SERVER_IP-}" ]] && ! is_valid_ipv4 "$SERVER_IP"; then
  echo "Warning: SERVER_IP '$SERVER_IP' is not a valid IPv4 address." >&2
  if [[ "$coturn_on" == "true" ]]; then
    echo "SERVER_IP is used verbatim as external-ip= in turnserver.conf and must be a valid IPv4 address." >&2
    exit 1
  fi
elif [[ "$coturn_on" == "true" && -n "${SERVER_IP-}" ]] && ! is_public_ipv4 "$SERVER_IP"; then
  echo "Warning: SERVER_IP '$SERVER_IP' does not look like a public IPv4 address. Coturn's external-ip= should be the public IP reachable by TURN clients." >&2
fi

# NPM requires an external MySQL/MariaDB database. It is only needed when the
# optional NPM profile is enabled, but the host must be configured explicitly
# so we never silently point NPM at a non-existent bundled service.
if [[ "$npm_on" == "true" && -z "${NPM_DB_HOST-}" ]]; then
  if [[ -t 0 ]]; then
    read -r -p "Enter NPM_DB_HOST (external MySQL/MariaDB host): " NPM_DB_HOST || true
  fi
  [[ -n "$NPM_DB_HOST" ]] || {
    echo "NPM_DB_HOST is required when NPM_ENABLED=true. Set it in $ENV_FILE or run this script interactively." >&2
    exit 1
  }
  set_env NPM_DB_HOST "$NPM_DB_HOST"
fi

for key in \
  POSTGRES_PASSWORD \
  NPM_DB_PASSWORD \
  SYNAPSE_MACAROON_SECRET \
  SYNAPSE_FORM_SECRET \
  SYNAPSE_REGISTRATION_SECRET; do
  prompt_or_generate "$key"
done

# TURN_SHARED_SECRET is only rendered into turnserver.conf when Coturn is
# enabled, so there is no need to generate an unused secret otherwise.
if [[ "$coturn_on" == "true" ]]; then
  prompt_or_generate TURN_SHARED_SECRET
fi

for entry in \
  "DEFAULT_TIMEZONE=UTC" \
  "COTURN_ENABLED=false" \
  "NPM_ENABLED=false" \
  "NPM_DB_PORT=3306" \
  "NPM_DB_USER=npm" \
  "NPM_DB_NAME=npm" \
  "ELEMENT_PORT=8081" \
  "KETESA_PORT=8082" \
  "WELLKNOWN_PORT=8083" \
  "SYNAPSE_VERSION=latest" \
  "POSTGRES_VERSION=latest" \
  "ELEMENT_VERSION=latest" \
  "NPM_VERSION=latest" \
  "COTURN_VERSION=latest" \
  "KETESA_VERSION=latest" \
  "NGINX_VERSION=alpine"; do
  key="${entry%%=*}"
  default="${entry#*=}"
  [[ -n "${!key-}" ]] || set_env "$key" "$default"
done

# Bridge enable flags and image versions. Missing values default to disabled
# and "latest"; the guided setup writes explicit values.
for name in "${BRIDGE_NAMES[@]}"; do
  upper="$(bridge_upper "$name")"
  enabled_key="BRIDGE_${upper}_ENABLED"
  version_key="BRIDGE_${upper}_VERSION"
  [[ -n "${!enabled_key-}" ]] || set_env "$enabled_key" false
  [[ -n "${!version_key-}" ]] || set_env "$version_key" latest
done

# Telegram is the only bridge that needs credentials before it can start.
[[ -n "${BRIDGE_TELEGRAM_API_ID-}" ]] || set_env BRIDGE_TELEGRAM_API_ID ""
[[ -n "${BRIDGE_TELEGRAM_API_HASH-}" ]] || set_env BRIDGE_TELEGRAM_API_HASH ""

if bridge_flag_enabled BRIDGE_TELEGRAM_ENABLED; then
  telegram_api_id="${BRIDGE_TELEGRAM_API_ID-}"
  if [[ ! "$telegram_api_id" =~ ^[0-9]+$ ]]; then
    telegram_api_id=""
    if [[ -t 0 ]]; then
      read -r -p "Enter BRIDGE_TELEGRAM_API_ID (numeric, from https://my.telegram.org/apps): " telegram_api_id || true
    fi
    [[ "$telegram_api_id" =~ ^[0-9]+$ ]] || {
      echo "BRIDGE_TELEGRAM_API_ID is required and must be numeric when the Telegram bridge is enabled. Set it in $ENV_FILE or run this script interactively." >&2
      exit 1
    }
    set_env BRIDGE_TELEGRAM_API_ID "$telegram_api_id"
  fi

  telegram_api_hash="${BRIDGE_TELEGRAM_API_HASH-}"
  if [[ -z "$telegram_api_hash" || "$telegram_api_hash" == "change-me" ]]; then
    telegram_api_hash=""
    if [[ -t 0 ]]; then
      read -r -s -p "Enter BRIDGE_TELEGRAM_API_HASH: " telegram_api_hash || true
      echo
    fi
    [[ -n "$telegram_api_hash" ]] || {
      echo "BRIDGE_TELEGRAM_API_HASH is required when the Telegram bridge is enabled. Set it in $ENV_FILE or run this script interactively." >&2
      exit 1
    }
    set_env BRIDGE_TELEGRAM_API_HASH "$telegram_api_hash"
  fi
fi

# Automatic double puppeting uses one shared appservice. Generate its tokens
# when at least one bridge is enabled.
if [[ -n "$(bridge_enabled_names)" ]]; then
  for token_key in BRIDGE_DOUBLEPUPPET_AS_TOKEN BRIDGE_DOUBLEPUPPET_HS_TOKEN; do
    current="${!token_key-}"
    if [[ -z "$current" || "$current" == "change-me" ]]; then
      current="$(generate_secret)"
      set_env "$token_key" "$current"
    fi
  done
fi

# Appservice tokens are only generated for enabled bridges. os.environ values
# are not updated by set_env(), so read the enable flags back from the file.
for name in "${BRIDGE_NAMES[@]}"; do
  if ! bridge_is_enabled "$name"; then
    continue
  fi
  upper="$(bridge_upper "$name")"
  for token_key in "BRIDGE_${upper}_AS_TOKEN" "BRIDGE_${upper}_HS_TOKEN"; do
    current="${!token_key-}"
    if [[ -z "$current" || "$current" == "change-me" ]]; then
      current="$(generate_secret)"
      set_env "$token_key" "$current"
    fi
  done
done

chmod 600 "$ENV_FILE"

echo "Environment variables verified."
