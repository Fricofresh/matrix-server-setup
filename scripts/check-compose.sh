#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Checking Docker Compose configuration..."
docker compose -f "$ROOT_DIR/docker-compose.yml" config >/dev/null

echo "Compose file is valid."
