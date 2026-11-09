#!/usr/bin/env bash
# Generated with AI
set -Eeuo pipefail
umask 077

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"
TEMPLATE_DIR="$ROOT_DIR/config/templates"
OUT_DIR="$ROOT_DIR/config/generated"
WELLKNOWN_DIR="$OUT_DIR/well-known/matrix"

if [[ ! -f "$ENV_FILE" ]]; then
  if [[ ! -f "$ROOT_DIR/.env.example" ]]; then
    echo "Missing .env and .env.example. Cannot generate a configuration." >&2
    exit 1
  fi
  cp "$ROOT_DIR/.env.example" "$ENV_FILE"
  chmod 600 "$ENV_FILE"
fi

"$ROOT_DIR/scripts/ensure-env.sh" "$ENV_FILE"
chmod 600 "$ENV_FILE"

set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

mkdir -p "$OUT_DIR" "$WELLKNOWN_DIR"
chmod 700 "$OUT_DIR"
chmod 755 "$OUT_DIR/well-known" "$WELLKNOWN_DIR"

render_template() {
  local template="$1"
  local output="$2"
  python3 - "$template" "$output" <<'PY'
import os
import sys
from pathlib import Path
from string import Template

template_path = Path(sys.argv[1])
out_path = Path(sys.argv[2])

required = {
    "DOMAIN",
    "SERVER_IP",
    "POSTGRES_PASSWORD",
    "TURN_SHARED_SECRET",
    "SYNAPSE_MACAROON_SECRET",
    "SYNAPSE_FORM_SECRET",
    "SYNAPSE_REGISTRATION_SECRET",
}

missing = sorted(key for key in required if not os.environ.get(key))
if missing:
    sys.exit("Missing required environment variables: " + ", ".join(missing))

mapping = {key: os.environ[key] for key in required}
content = template_path.read_text(encoding="utf-8")

try:
    rendered = Template(content).substitute(mapping)
except KeyError as exc:
    sys.exit(f"{template_path}: unresolved placeholder {exc}")

tmp = out_path.with_name(out_path.name + ".tmp")
tmp.write_text(rendered, encoding="utf-8")
os.chmod(tmp, 0o600)
os.replace(tmp, out_path)
PY
}

generate_signing_key() {
  local path="$1"

  if [[ -s "$path" ]]; then
    return
  fi

  python3 - "$path" <<'PY'
import base64
import os
import sys
from pathlib import Path

seed = os.urandom(32)
key = base64.b64encode(seed).decode("ascii").rstrip("=")
Path(sys.argv[1]).write_text(f"ed25519 {key}\n", encoding="utf-8")
PY
}

set_synapse_owner() {
  if [[ "${EUID}" -eq 0 ]]; then
    chown 991:991 "$@"
  fi
}

render_template "$TEMPLATE_DIR/homeserver.yaml.template" "$OUT_DIR/homeserver.yaml"
render_template "$TEMPLATE_DIR/log.config.template" "$OUT_DIR/log.config"
render_template "$TEMPLATE_DIR/turnserver.conf.template" "$OUT_DIR/turnserver.conf"
render_template "$TEMPLATE_DIR/element-config.json.template" "$OUT_DIR/element-config.json"
render_template "$TEMPLATE_DIR/ketesa-config.json.template" "$OUT_DIR/ketesa-config.json"
render_template "$TEMPLATE_DIR/well-known-server.json.template" "$WELLKNOWN_DIR/server"
render_template "$TEMPLATE_DIR/well-known-client.json.template" "$WELLKNOWN_DIR/client"

generate_signing_key "$OUT_DIR/signing.key"

# Secret-bearing files: readable only by their owner.
chmod 600 \
  "$OUT_DIR/homeserver.yaml" \
  "$OUT_DIR/log.config" \
  "$OUT_DIR/turnserver.conf" \
  "$OUT_DIR/signing.key"

# Public files: safe to serve and readable by the containers.
chmod 644 \
  "$OUT_DIR/element-config.json" \
  "$OUT_DIR/ketesa-config.json" \
  "$WELLKNOWN_DIR/server" \
  "$WELLKNOWN_DIR/client"

set_synapse_owner \
  "$OUT_DIR/homeserver.yaml" \
  "$OUT_DIR/log.config" \
  "$OUT_DIR/signing.key"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Warning: run as root so the Synapse config can be owned by UID 991." >&2
fi

echo "Generated config files in $OUT_DIR"
