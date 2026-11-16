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

# Compose resolves relative paths inside included files against the included
# file's directory, not the project root. Ensure each enabled bridge mounts
# the runtime directory that bootstrap populates.
compose_config="$(bridge_compose config)"
while IFS= read -r name; do
  [[ -n "$name" ]] || continue
  expected="$ROOT_DIR/bridges/$name"
  if ! grep -Fq "source: $expected" <<<"$compose_config"; then
    echo "Compose mount for bridge-$name does not point at $expected." >&2
    echo "Files in compose-files/ must use '../bridges/$name:/data'." >&2
    exit 1
  fi
done < <(bridge_enabled_names)

echo "Compose file is valid."
