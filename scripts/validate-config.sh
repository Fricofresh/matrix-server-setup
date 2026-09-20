#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"
OUT_DIR="$ROOT_DIR/config/generated"

if [ ! -f "$ENV_FILE" ]; then
  echo "Missing .env. Copy .env.example to .env before validating."
  exit 1
fi

set -a
source "$ENV_FILE"
set +a

required_vars=(DOMAIN SERVER_IP POSTGRES_PASSWORD NPM_DB_PASSWORD NPM_DB_ROOT_PASSWORD TURN_SHARED_SECRET)
for var in "${required_vars[@]}"; do
  if [ -z "${!var:-}" ]; then
    echo "Missing required variable: $var"
    exit 1
  fi
done

for path in "$OUT_DIR/homeserver.yaml" "$OUT_DIR/turnserver.conf" "$OUT_DIR/element-config.json"; do
  if [ ! -f "$path" ]; then
    echo "Missing generated file: $path"
    echo "Run: make bootstrap"
    exit 1
  fi
done

echo "Configuration validation passed."
