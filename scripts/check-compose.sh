#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ ! -f "$ROOT_DIR/.env" ]]; then
  echo "Missing .env. Run ./setup.sh bootstrap first." >&2
  exit 1
fi

coturn_value="$(sed -n 's/^COTURN_ENABLED=//p' "$ROOT_DIR/.env" | tail -n 1 | tr -d '"'"'"'[:space:]' | tr '[:upper:]' '[:lower:]')"
npm_value="$(sed -n 's/^NPM_ENABLED=//p' "$ROOT_DIR/.env" | tail -n 1 | tr -d '"'"'"'[:space:]' | tr '[:upper:]' '[:lower:]')"

profile_args=()
compose_files=(-f "$ROOT_DIR/docker-compose.yml")
case "$coturn_value" in
  true | yes | on | 1) profile_args+=(--profile coturn) ;;
esac

case "$npm_value" in
  true | yes | on | 1) profile_args+=(--profile npm) ;;
  *)
    if [[ ! -f "$ROOT_DIR/docker-compose.override.yml" ]]; then
      echo "Missing docker-compose.override.yml. Run ./setup.sh bootstrap first." >&2
      exit 1
    fi
    compose_files+=(-f "$ROOT_DIR/docker-compose.override.yml")
    ;;
esac

echo "Checking Docker Compose configuration..."
docker compose \
  --project-directory "$ROOT_DIR" \
  "${compose_files[@]}" \
  "${profile_args[@]}" \
  config -q

echo "Compose file is valid."
