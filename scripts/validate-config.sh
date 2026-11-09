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

required_vars=(
  DOMAIN
  SERVER_IP
  POSTGRES_PASSWORD
  NPM_DB_PASSWORD
  NPM_DB_ROOT_PASSWORD
  TURN_SHARED_SECRET
  SYNAPSE_MACAROON_SECRET
  SYNAPSE_FORM_SECRET
  SYNAPSE_REGISTRATION_SECRET
)

for var in "${required_vars[@]}"; do
  [[ -n "${!var:-}" ]] || fail "missing required variable: $var"
  [[ "${!var}" != "change-me" ]] || fail "$var still has the placeholder value"
done

[[ "$DOMAIN" != "example.com" ]] || fail "DOMAIN is still set to example.com"

env_perms="$(stat -c '%a' "$ENV_FILE")"
if (( (8#$env_perms & 077) != 0 )); then
  fail ".env is readable by other users (mode $env_perms). Run: chmod 600 .env"
fi

generated_files=(
  "$OUT_DIR/homeserver.yaml"
  "$OUT_DIR/log.config"
  "$OUT_DIR/turnserver.conf"
  "$OUT_DIR/signing.key"
  "$OUT_DIR/element-config.json"
  "$OUT_DIR/ketesa-config.json"
  "$OUT_DIR/well-known/matrix/server"
  "$OUT_DIR/well-known/matrix/client"
)

for path in "${generated_files[@]}"; do
  [[ -f "$path" ]] || fail "missing generated file: $path (run ./setup.sh bootstrap)"
done

for key in signing_key macaroon_secret_key form_secret registration_shared_secret; do
  grep -q "^${key}:" "$OUT_DIR/homeserver.yaml" || fail "homeserver.yaml is missing $key"
done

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
