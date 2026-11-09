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

RENDER_KEYS=(
  DOMAIN
  SERVER_IP
  POSTGRES_PASSWORD
  TURN_SHARED_SECRET
  SYNAPSE_MACAROON_SECRET
  SYNAPSE_FORM_SECRET
  SYNAPSE_REGISTRATION_SECRET
)

for key in "${RENDER_KEYS[@]}"; do
  if [[ -z "${!key-}" ]]; then
    echo "Missing required environment variable: $key" >&2
    exit 1
  fi
done

render_template() {
  local template="$1"
  local output="$2"
  local content
  local key
  local value
  local placeholder
  local allowed=" ${RENDER_KEYS[*]} "
  local tmp

  # Validate the placeholders declared by the template before substituting.
  # Checking the rendered output instead would reject legitimate secret values
  # that happen to contain "${".
  # shellcheck disable=SC2016 # ${...} is the template syntax, not a shell expansion
  while IFS= read -r placeholder; do
    [[ -n "$placeholder" ]] || continue
    placeholder="${placeholder#\$\{}"
    placeholder="${placeholder%\}}"
    if [[ "$allowed" != *" $placeholder "* ]]; then
      echo "$template: unknown placeholder \${$placeholder}" >&2
      exit 1
    fi
  done < <(grep -oE '\$\{[A-Za-z_][A-Za-z0-9_]*\}' "$template" || true)

  content="$(<"$template")"

  for key in "${RENDER_KEYS[@]}"; do
    value="${!key}"
    # Bash treats & and \ specially in ${var//pattern/replacement}.
    value="${value//\\/\\\\}"
    value="${value//&/\\&}"
    content="${content//\$\{$key\}/$value}"
  done

  tmp="${output}.tmp"
  printf '%s\n' "$content" >"$tmp"
  chmod 600 "$tmp"
  mv -f "$tmp" "$output"
}

generate_signing_key() {
  local path="$1"
  local seed

  if [[ -s "$path" ]]; then
    return
  fi

  seed="$(dd if=/dev/urandom bs=32 count=1 2>/dev/null | base64 | tr -d '\n=')"
  printf 'ed25519 %s\n' "$seed" >"$path"
}

set_synapse_owner() {
  if [[ "${EUID}" -eq 0 ]]; then
    chown 991:991 "$@"
  fi
}

# The official Coturn image runs as nobody:nogroup (65534:65534).
set_coturn_owner() {
  if [[ "${EUID}" -eq 0 ]]; then
    chown 65534:65534 "$@"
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

set_coturn_owner "$OUT_DIR/turnserver.conf"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Warning: run as root so the Synapse and Coturn configs can be owned by their container users." >&2
fi

echo "Generated config files in $OUT_DIR"
