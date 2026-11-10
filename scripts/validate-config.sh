#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"
OUT_DIR="$ROOT_DIR/config/generated"

fail() {
  echo "Configuration validation failed: $*" >&2
  exit 1
}

[[ -f "$ENV_FILE" ]] || fail "missing .env. Run ./setup.sh bootstrap first."

set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

case "${COTURN_ENABLED:-false}" in
  [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss] | [Oo][Nn] | 1) COTURN_ENABLED="true" ;;
  *) COTURN_ENABLED="false" ;;
esac

case "${NPM_ENABLED:-false}" in
  [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss] | [Oo][Nn] | 1) NPM_ENABLED="true" ;;
  *) NPM_ENABLED="false" ;;
esac

required_vars=(
  DOMAIN
  POSTGRES_PASSWORD
  SYNAPSE_MACAROON_SECRET
  SYNAPSE_FORM_SECRET
  SYNAPSE_REGISTRATION_SECRET
)
if [[ "$NPM_ENABLED" == "true" ]]; then
  # NPM requires an external MySQL/MariaDB database; no database container is
  # bundled in this stack.
  required_vars+=(NPM_DB_HOST NPM_DB_PASSWORD)
fi
if [[ "$COTURN_ENABLED" == "true" ]]; then
  # SERVER_IP is expanded into external-ip= in turnserver.conf and must be the
  # public IPv4 address reachable by TURN clients.
  required_vars+=(SERVER_IP TURN_SHARED_SECRET)
fi

for var in "${required_vars[@]}"; do
  [[ -n "${!var:-}" ]] || fail "missing required variable: $var"
  [[ "${!var}" != "change-me" ]] || fail "$var still has the placeholder value"
done

[[ "$DOMAIN" != "example.com" ]] || fail "DOMAIN is still set to example.com"

# SERVER_IP is optional when Coturn is disabled, but if it is set it should be
# a usable address; when Coturn is enabled it feeds external-ip= directly.
if [[ -n "${SERVER_IP:-}" ]]; then
  if [[ ! "$SERVER_IP" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]]; then
    fail "SERVER_IP '$SERVER_IP' is not a valid IPv4 address"
  fi
  for octet in "${BASH_REMATCH[@]:1}"; do
    (( 10#$octet <= 255 )) || fail "SERVER_IP '$SERVER_IP' is not a valid IPv4 address"
  done
  second_octet="${SERVER_IP#*.}"
  second_octet="${second_octet%%.*}"
  second_octet=$((10#${second_octet}))
  case "$SERVER_IP" in
    0.* | 10.* | 127.* | 169.254.* | 192.168.*) private_ip="true" ;;
    172.*)
      (( second_octet >= 16 && second_octet <= 31 )) && private_ip="true"
      ;;
    100.*)
      (( second_octet >= 64 && second_octet <= 127 )) && private_ip="true"
      ;;
  esac
  if [[ "${private_ip:-false}" == "true" ]]; then
    if [[ "$COTURN_ENABLED" == "true" ]]; then
      echo "Warning: SERVER_IP '$SERVER_IP' does not look like a public IPv4 address. Coturn's external-ip= should be the public IP reachable by TURN clients." >&2
    else
      echo "Note: SERVER_IP '$SERVER_IP' is a private address; it is only used as a documentation hint while Coturn is disabled." >&2
    fi
  fi
fi

env_perms="$(stat -c '%a' "$ENV_FILE")"
if (( (8#$env_perms & 077) != 0 )); then
  fail ".env is readable by other users (mode $env_perms). Run: chmod 600 .env"
fi

generated_files=(
  "$OUT_DIR/homeserver.yaml"
  "$OUT_DIR/log.config"
  "$OUT_DIR/signing.key"
  "$OUT_DIR/element-config.json"
  "$OUT_DIR/ketesa-config.json"
  "$OUT_DIR/well-known/matrix/server"
  "$OUT_DIR/well-known/matrix/client"
)
if [[ "$COTURN_ENABLED" == "true" ]]; then
  generated_files+=("$OUT_DIR/turnserver.conf")
fi

for path in "${generated_files[@]}"; do
  [[ -f "$path" ]] || fail "missing generated file: $path (run ./setup.sh bootstrap)"
done

# Synapse requires exactly "<algorithm> <key id> <seed>" on the signing key
# line. Fail early instead of letting Synapse crash at startup.
signing_key_fields=()
read -r -a signing_key_fields <"$OUT_DIR/signing.key" || true
if [[ ${#signing_key_fields[@]} -ne 3 ||
  "${signing_key_fields[0]}" != "ed25519" ||
  -z "${signing_key_fields[1]}" ||
  -z "${signing_key_fields[2]}" ]]; then
  fail "signing.key has an invalid format (expected 'ed25519 <key id> <seed>'; run ./setup.sh bootstrap)"
fi

for key in signing_key_path macaroon_secret_key form_secret registration_shared_secret; do
  grep -q "^${key}:" "$OUT_DIR/homeserver.yaml" || fail "homeserver.yaml is missing $key"
done

if [[ "$COTURN_ENABLED" == "true" ]]; then
  grep -q "^turn_uris:" "$OUT_DIR/homeserver.yaml" || fail "homeserver.yaml is missing TURN configuration"
  [[ -s "$OUT_DIR/turnserver.conf" ]] || fail "turnserver.conf is empty"
else
  if grep -q "^turn_uris:" "$OUT_DIR/homeserver.yaml"; then
    fail "homeserver.yaml still contains TURN configuration but COTURN_ENABLED is false (run ./setup.sh bootstrap)"
  fi
fi

# bootstrap copies the generated files to the paths that are actually mounted
# into the containers. Validate those copies too, otherwise a stale runtime
# file can make a healthy-looking validation pass.
check_runtime_copy() {
  local generated="$1"
  local runtime="$2"

  [[ -f "$runtime" ]] || fail "missing runtime file: $runtime (run ./setup.sh bootstrap)"
  cmp -s "$generated" "$runtime" || fail "runtime file is out of date: $runtime (run ./setup.sh bootstrap)"
}

check_runtime_copy "$OUT_DIR/homeserver.yaml" "$ROOT_DIR/synapse-data/homeserver.yaml"
check_runtime_copy "$OUT_DIR/log.config" "$ROOT_DIR/synapse-data/log.config"
check_runtime_copy "$OUT_DIR/signing.key" "$ROOT_DIR/synapse-data/signing.key"
check_runtime_copy "$OUT_DIR/element-config.json" "$ROOT_DIR/element/element-config.json"
check_runtime_copy "$OUT_DIR/ketesa-config.json" "$ROOT_DIR/ketesa/ketesa-config.json"
check_runtime_copy "$OUT_DIR/well-known/matrix/server" "$ROOT_DIR/nginx/well-known/matrix/server"
check_runtime_copy "$OUT_DIR/well-known/matrix/client" "$ROOT_DIR/nginx/well-known/matrix/client"
if [[ "$COTURN_ENABLED" == "true" ]]; then
  check_runtime_copy "$OUT_DIR/turnserver.conf" "$ROOT_DIR/coturn/turnserver.conf"
fi

# The containers that serve the public files run as non-root users, so the
# files must be world-readable and the well-known directories traversable.
for path in \
  "$ROOT_DIR/element/element-config.json" \
  "$ROOT_DIR/ketesa/ketesa-config.json" \
  "$ROOT_DIR/nginx/well-known/matrix/server" \
  "$ROOT_DIR/nginx/well-known/matrix/client"; do
  mode="$(stat -c '%a' "$path")"
  (( (8#$mode & 004) != 0 )) || fail "$path is not world-readable (mode $mode; run ./setup.sh bootstrap as root)"
done

for path in "$ROOT_DIR/nginx/well-known" "$ROOT_DIR/nginx/well-known/matrix"; do
  mode="$(stat -c '%a' "$path")"
  (( (8#$mode & 001) != 0 )) || fail "$path is not world-executable (mode $mode; run ./setup.sh bootstrap as root)"
done

if [[ "$COTURN_ENABLED" == "true" ]]; then
  coturn_mode="$(stat -c '%a' "$ROOT_DIR/coturn/turnserver.conf")"
  coturn_owner="$(stat -c '%u' "$ROOT_DIR/coturn/turnserver.conf")"
  if [[ "$coturn_owner" != "65534" ]] && (( (8#$coturn_mode & 004) == 0 )); then
    fail "coturn/turnserver.conf is not readable by the Coturn user (owner $coturn_owner, mode $coturn_mode; run ./setup.sh bootstrap as root)"
  fi
fi

json_files=(
  "$OUT_DIR/element-config.json"
  "$OUT_DIR/ketesa-config.json"
  "$OUT_DIR/well-known/matrix/server"
  "$OUT_DIR/well-known/matrix/client"
)

if command -v jq >/dev/null 2>&1; then
  for path in "${json_files[@]}"; do
    jq empty "$path" >/dev/null 2>&1 || fail "invalid JSON: $path"
  done
elif command -v python3 >/dev/null 2>&1; then
  python3 - "${json_files[@]}" <<'PY'
import json
import sys

for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as handle:
        json.load(handle)
PY
else
  echo "Warning: jq and python3 not found; skipping JSON validation." >&2
fi

if command -v python3 >/dev/null 2>&1; then
  python3 - "$OUT_DIR/homeserver.yaml" <<'PY'
import sys

try:
    import yaml
except ImportError:
    sys.exit(0)

with open(sys.argv[1], encoding="utf-8") as handle:
    yaml.safe_load(handle)
PY
else
  echo "Warning: python3 not found; skipping YAML validation." >&2
fi

echo "Configuration validation passed."
