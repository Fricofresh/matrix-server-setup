#!/usr/bin/env bash
# Generated with AI

set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"
TEMPLATE_DIR="$ROOT_DIR/config/templates"
OUT_DIR="$ROOT_DIR/config/generated"

if [ ! -f "$ENV_FILE" ]; then
  echo "Missing .env file. Copy .env.example to .env and update the values first."
  exit 1
fi

"$ROOT_DIR/scripts/ensure-env.sh" "$ENV_FILE"

set -a
source "$ENV_FILE"
set +a

mkdir -p "$OUT_DIR"

render_template() {
  local template="$1"
  local output="$2"
  python3 - "$template" "$output" <<'PY'
import os
import sys
from string import Template

template_path = sys.argv[1]
out_path = sys.argv[2]

with open(template_path, 'r', encoding='utf-8') as fh:
    content = fh.read()

mapping = {
    key: value for key, value in os.environ.items()
}

rendered = Template(content).safe_substitute(mapping)

with open(out_path, 'w', encoding='utf-8') as fh:
    fh.write(rendered)
PY
}

render_template "$TEMPLATE_DIR/homeserver.yaml.template" "$OUT_DIR/homeserver.yaml"
render_template "$TEMPLATE_DIR/turnserver.conf.template" "$OUT_DIR/turnserver.conf"
render_template "$TEMPLATE_DIR/element-config.json.template" "$OUT_DIR/element-config.json"

echo "Generated config files in $OUT_DIR"
