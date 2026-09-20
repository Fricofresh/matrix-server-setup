#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ ! -f "$ROOT_DIR/.env" ]; then
  echo "Missing .env file. Copy .env.example to .env first."
  exit 1
fi

"$ROOT_DIR/scripts/bootstrap.sh"
"$ROOT_DIR/scripts/validate-config.sh"

echo "Bootstrap completed. Run: make up"
