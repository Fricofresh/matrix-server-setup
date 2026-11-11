#!/usr/bin/env bash
# Generated with AI
set -Eeuo pipefail
umask 077

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"
TEMPLATE_DIR="$ROOT_DIR/config/templates"
OUT_DIR="$ROOT_DIR/config/generated"
WELLKNOWN_DIR="$OUT_DIR/well-known/matrix"

SYNAPSE_HOMESERVER_PATH="$ROOT_DIR/synapse-data/homeserver.yaml"
LOG_CONFIG_PATH="$ROOT_DIR/synapse-data/log.config"
SIGNING_KEY_PATH="$ROOT_DIR/synapse-data/signing.key"
TURN_SERVER_CONFIG_PATH="$ROOT_DIR/coturn/turnserver.conf"
ELEMENT_CONFIG_PATH="$ROOT_DIR/element/element-config.json"
KETESA_CONFIG_PATH="$ROOT_DIR/ketesa/ketesa-config.json"
WELLKNOWN_SERVER_PATH="$ROOT_DIR/nginx/well-known/matrix/server"
WELLKNOWN_CLIENT_PATH="$ROOT_DIR/nginx/well-known/matrix/client"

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

mkdir -p "$WELLKNOWN_DIR"
chmod 700 "$OUT_DIR"
chmod 755 "$OUT_DIR/well-known" "$WELLKNOWN_DIR"

case "${COTURN_ENABLED:-false}" in
  [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss] | [Oo][Nn] | 1) COTURN_ENABLED="true" ;;
  *) COTURN_ENABLED="false" ;;
esac

RENDER_KEYS=(
  DOMAIN
  POSTGRES_PASSWORD
  TURN_SHARED_SECRET
  SYNAPSE_MACAROON_SECRET
  SYNAPSE_FORM_SECRET
  SYNAPSE_REGISTRATION_SECRET
)

# SERVER_IP is only expanded into turnserver.conf, so it is required and
# rendered only when Coturn (STUN/TURN) is enabled. Keeping it out of the key
# list lets the rest of the config render without a SERVER_IP value.
if [[ "$COTURN_ENABLED" == "true" ]]; then
  RENDER_KEYS+=(
    SERVER_IP
  )
fi

for key in "${RENDER_KEYS[@]}"; do
  if [[ "$key" == "TURN_SHARED_SECRET" && "$COTURN_ENABLED" != "true" ]]; then
    continue
  fi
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
    value="${!key-}"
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
  local seed key_id algorithm existing_id existing_seed tmp

  if [[ -s "$path" ]]; then
    # Synapse expects "<algorithm> <key id> <seed>". Older versions of this
    # script wrote only "<algorithm> <seed>", so repair that format in place
    # while keeping the existing seed (the actual server identity).
    read -r algorithm existing_id existing_seed <"$path" || true
    if [[ "$algorithm" == "ed25519" && -n "$existing_id" && -z "$existing_seed" ]]; then
      key_id="a_$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
      tmp="${path}.tmp"
      printf 'ed25519 %s %s\n' "$key_id" "$existing_id" >"$tmp"
      chmod 600 "$tmp"
      mv -f "$tmp" "$path"
    fi
    return
  fi

  seed="$(dd if=/dev/urandom bs=32 count=1 2>/dev/null | base64 | tr -d '\n=')"
  key_id="a_$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
  printf 'ed25519 %s %s\n' "$key_id" "$seed" >"$path"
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

# Copy a generated file to the path that is bind-mounted into a container.
# Unlike `cp --update=none`, this keeps the runtime configuration in sync with
# the generated configuration. The signing key is handled separately because
# it is the server identity and must never be regenerated accidentally.
install_file() {
  local src="$1"
  local dest="$2"
  local mode="$3"
  local owner="${4:-}"

  mkdir -p "$(dirname "$dest")"
  # Docker creates a directory when a bind-mounted file does not exist yet.
  if [[ -d "$dest" ]]; then
    rm -rf "$dest"
  fi
  install -m "$mode" "$src" "$dest"
  if [[ -n "$owner" && "${EUID}" -eq 0 ]]; then
    chown "$owner" "$dest"
  fi
}

# Keep the TURN settings in homeserver.yaml in sync with COTURN_ENABLED.
set_homeserver_turn() {
  local file="$1"
  local tmp="${file}.tmp"

  awk -v keep="$COTURN_ENABLED" '
    /^# BEGIN COTURN$/ { in_block = 1; next }
    /^# END COTURN$/ { in_block = 0; next }
    !in_block || keep == "true"
  ' "$file" >"$tmp"

  chmod 600 "$tmp"
  mv -f "$tmp" "$file"
}

render_template "$TEMPLATE_DIR/homeserver.yaml.template" "$OUT_DIR/homeserver.yaml"
set_homeserver_turn "$OUT_DIR/homeserver.yaml"
render_template "$TEMPLATE_DIR/log.config.template" "$OUT_DIR/log.config"
if [[ "$COTURN_ENABLED" == "true" ]]; then
  render_template "$TEMPLATE_DIR/turnserver.conf.template" "$OUT_DIR/turnserver.conf"
else
  # Drop a stale config from a previous enabled run.
  rm -f "$OUT_DIR/turnserver.conf"
fi
render_template "$TEMPLATE_DIR/element-config.json.template" "$OUT_DIR/element-config.json"
render_template "$TEMPLATE_DIR/ketesa-config.json.template" "$OUT_DIR/ketesa-config.json"

render_template "$TEMPLATE_DIR/well-known-server.json.template" "$WELLKNOWN_DIR/server"
render_template "$TEMPLATE_DIR/well-known-client.json.template" "$WELLKNOWN_DIR/client"

# The runtime signing key is the server identity. Preserve it even when
# config/generated is deleted and regenerated.
if [[ -s "$SIGNING_KEY_PATH" ]]; then
  install -m 600 "$SIGNING_KEY_PATH" "$OUT_DIR/signing.key"
fi
generate_signing_key "$OUT_DIR/signing.key"

# Secret-bearing files: readable only by their owner.
secret_files=(
  "$OUT_DIR/homeserver.yaml"
  "$OUT_DIR/log.config"
  "$OUT_DIR/signing.key"
)
if [[ "$COTURN_ENABLED" == "true" ]]; then
  secret_files+=("$OUT_DIR/turnserver.conf")
fi

secret_files+=("$WELLKNOWN_DIR/server" "$WELLKNOWN_DIR/client")

chmod 600 "${secret_files[@]}"

# Public files: safe to serve and readable by the containers.
chmod 644 \
  "$OUT_DIR/element-config.json" \
  "$OUT_DIR/ketesa-config.json"

chmod 644 \
  "$WELLKNOWN_DIR/server" \
  "$WELLKNOWN_DIR/client"

set_synapse_owner \
  "$OUT_DIR/homeserver.yaml" \
  "$OUT_DIR/log.config" \
  "$OUT_DIR/signing.key"

if [[ "$COTURN_ENABLED" == "true" ]]; then
  set_coturn_owner "$OUT_DIR/turnserver.conf"
fi

if [[ "${EUID}" -ne 0 ]]; then
  if [[ "$COTURN_ENABLED" == "true" ]]; then
    echo "Warning: run as root so the Synapse and Coturn configs can be owned by their container users." >&2
  else
    echo "Warning: run as root so the Synapse config can be owned by its container user." >&2
  fi
fi

install_file "$OUT_DIR/homeserver.yaml" "$SYNAPSE_HOMESERVER_PATH" 600 "991:991"
install_file "$OUT_DIR/log.config" "$LOG_CONFIG_PATH" 600 "991:991"
install_file "$OUT_DIR/signing.key" "$SIGNING_KEY_PATH" 600 "991:991"
if [[ "$COTURN_ENABLED" == "true" && -f "$OUT_DIR/turnserver.conf" ]]; then
  install_file "$OUT_DIR/turnserver.conf" "$TURN_SERVER_CONFIG_PATH" 600 "65534:65534"
fi
install_file "$OUT_DIR/element-config.json" "$ELEMENT_CONFIG_PATH" 644
install_file "$OUT_DIR/ketesa-config.json" "$KETESA_CONFIG_PATH" 644
install_file "$WELLKNOWN_DIR/server" "$WELLKNOWN_SERVER_PATH" 644
install_file "$WELLKNOWN_DIR/client" "$WELLKNOWN_CLIENT_PATH" 644

# The nginx worker runs as a non-root user, so the mounted directories must be
# traversable even though the files themselves are public.
chmod 755 "$ROOT_DIR/element" "$ROOT_DIR/ketesa"
chmod 755 "$ROOT_DIR/nginx/well-known" "$(dirname "$WELLKNOWN_SERVER_PATH")"

# Render and install the optional bridge configs, then update the managed
# appservice block in both the generated and runtime homeserver.yaml.
"$ROOT_DIR/scripts/bridges.sh" configure

echo "Generated config files in $OUT_DIR and copied them to the runtime paths."
