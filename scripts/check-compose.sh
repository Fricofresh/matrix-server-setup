#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"

# shellcheck source=scripts/bridges/common.sh
source "$ROOT_DIR/scripts/bridges/common.sh"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing .env. Run ./setup.sh bootstrap first." >&2
  exit 1
fi

set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

if ! bridge_flag_enabled NPM_ENABLED && [[ ! -f "$ROOT_DIR/docker-compose.override.yml" ]]; then
  echo "Missing docker-compose.override.yml. Run ./setup.sh bootstrap first." >&2
  exit 1
fi

echo "Checking Docker Compose configuration..."
bridge_compose config -q

echo "Compose file is valid."
