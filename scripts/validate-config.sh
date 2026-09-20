#!/usr/bin/env bash
set -Eeuo pipefail

if [ ! -f .env ]; then
  echo ".env file is missing. Copy .env.example to .env and fill in your values."
  exit 1
fi

set -a
source .env
set +a

for file in config/synapse/homeserver.yaml config/coturn/turnserver.conf; do
  if [ -f "$file" ]; then
    echo "Validation: $file exists"
  else
    echo "Missing file: $file"
    exit 1
  fi
done

echo "Environment looks valid."
echo "Run: docker compose up -d"
