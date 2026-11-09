#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ ! -f "$ROOT_DIR/.env" ]]; then
  echo "Missing .env. Run ./setup.sh bootstrap first." >&2
  exit 1
fi

echo "Checking Docker Compose configuration..."
docker compose \
  --project-directory "$ROOT_DIR" \
  -f "$ROOT_DIR/docker-compose.yml" \
  config -q

echo "Compose file is valid."
