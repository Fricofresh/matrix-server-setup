#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"
OUT_DIR="$ROOT_DIR/config/generated"

# shellcheck source=scripts/bridges/common.sh
source "$ROOT_DIR/scripts/bridges/common.sh"

fail() {
  echo "Configuration validation failed: $*" >&2
  exit 1
}

[[ -f "$ENV_FILE" ]] || fail "missing .env. Run ./setup.sh bootstrap first."

set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

case "${COTURN_ENABLED:-false}" in
  [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss] | [Oo][Nn] | 1) COTURN_ENABLED="true" ;;
  *) COTURN_ENABLED="false" ;;
esac

case "${NPM_ENABLED:-false}" in
  [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss] | [Oo][Nn] | 1) NPM_ENABLED="true" ;;
  *) NPM_ENABLED="false" ;;
esac

if [[ -d /usr/share/zoneinfo && -n "${DEFAULT_TIMEZONE:-}" && ! -e "/usr/share/zoneinfo/$DEFAULT_TIMEZONE" ]]; then
  echo "Warning: DEFAULT_TIMEZONE '$DEFAULT_TIMEZONE' was not found in /usr/share/zoneinfo; containers may fall back to UTC." >&2
fi

bridge_enabled=()
while IFS= read -r bridge_name; do
  [[ -n "$bridge_name" ]] && bridge_enabled+=("$bridge_name")
done < <(bridge_enabled_names)

doublepuppet_enabled=false
if bridge_flag_enabled BRIDGE_DOUBLEPUPPET_ENABLED; then
  doublepuppet_enabled=true
fi

required_vars=(
  DOMAIN
  POSTGRES_PASSWORD
  SYNAPSE_MACAROON_SECRET
  SYNAPSE_FORM_SECRET
  SYNAPSE_REGISTRATION_SECRET
)
if [[ "$NPM_ENABLED" == "true" ]]; then
  # NPM requires an external MySQL/MariaDB database; no database container is
  # bundled in this stack.
  required_vars+=(NPM_DB_HOST NPM_DB_PASSWORD)
fi
if [[ "$COTURN_ENABLED" == "true" ]]; then
  # SERVER_IP is expanded into external-ip= in turnserver.conf and must be the
  # public IPv4 address reachable by TURN clients.
  required_vars+=(SERVER_IP TURN_SHARED_SECRET)
fi
for bridge_name in "${bridge_enabled[@]}"; do
  bridge_upper_name="$(bridge_upper "$bridge_name")"
  required_vars+=(
    "BRIDGE_${bridge_upper_name}_AS_TOKEN"
    "BRIDGE_${bridge_upper_name}_HS_TOKEN"
    "BRIDGE_${bridge_upper_name}_PICKLE_KEY"
  )
  if [[ "$bridge_name" == "telegram" ]]; then
    required_vars+=(BRIDGE_TELEGRAM_API_ID BRIDGE_TELEGRAM_API_HASH)
  fi
done
if ((${#bridge_enabled[@]} > 0)) && [[ "$doublepuppet_enabled" == "true" ]]; then
  required_vars+=(BRIDGE_DOUBLEPUPPET_AS_TOKEN BRIDGE_DOUBLEPUPPET_HS_TOKEN)
fi

for var in "${required_vars[@]}"; do
  [[ -n "${!var:-}" ]] || fail "missing required variable: $var"
  [[ "${!var}" != "change-me" ]] || fail "$var still has the placeholder value"
done

[[ "$DOMAIN" != "example.com" ]] || fail "DOMAIN is still set to example.com"
is_valid_domain "$DOMAIN" ||
  fail "DOMAIN '$DOMAIN' is not a valid base domain (expected a bare hostname such as example.com)"

while IFS= read -r admin_mxid; do
  [[ -n "$admin_mxid" ]] || continue
  is_valid_matrix_user_id "$admin_mxid" ||
    fail "BRIDGE_ADMIN_USERS entry '$admin_mxid' is not a valid Matrix user ID"
  [[ "${admin_mxid#*:}" == "$DOMAIN" ]] ||
    fail "BRIDGE_ADMIN_USERS entry '$admin_mxid' must be on $DOMAIN"
done < <(bridge_admin_users)

if bridge_is_enabled telegram; then
  [[ "$BRIDGE_TELEGRAM_API_ID" =~ ^[0-9]+$ ]] || fail "BRIDGE_TELEGRAM_API_ID must be numeric when the Telegram bridge is enabled"
fi

# SERVER_IP is optional when Coturn is disabled, but if it is set it should be
# a usable address; when Coturn is enabled it feeds external-ip= directly.
if [[ -n "${SERVER_IP:-}" ]]; then
  if [[ ! "$SERVER_IP" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]]; then
    fail "SERVER_IP '$SERVER_IP' is not a valid IPv4 address"
  fi
  for octet in "${BASH_REMATCH[@]:1}"; do
    (( 10#$octet <= 255 )) || fail "SERVER_IP '$SERVER_IP' is not a valid IPv4 address"
  done
  second_octet="${SERVER_IP#*.}"
  second_octet="${second_octet%%.*}"
  second_octet=$((10#${second_octet}))
  private_ip="false"
  case "$SERVER_IP" in
    0.* | 10.* | 127.* | 169.254.* | 192.168.*) private_ip="true" ;;
    172.*)
      (( second_octet >= 16 && second_octet <= 31 )) && private_ip="true"
      ;;
    100.*)
      (( second_octet >= 64 && second_octet <= 127 )) && private_ip="true"
      ;;
  esac
  if [[ "${private_ip:-false}" == "true" ]]; then
    if [[ "$COTURN_ENABLED" == "true" ]]; then
      echo "Warning: SERVER_IP '$SERVER_IP' does not look like a public IPv4 address. Coturn's external-ip= should be the public IP reachable by TURN clients." >&2
    else
      echo "Note: SERVER_IP '$SERVER_IP' is a private address; it is only used as a documentation hint while Coturn is disabled." >&2
    fi
  fi
fi

env_perms="$(stat -c '%a' "$ENV_FILE")"
if (( (8#$env_perms & 077) != 0 )); then
  fail ".env is readable by other users (mode $env_perms). Run: chmod 600 .env"
fi

generated_files=(
  "$OUT_DIR/homeserver.yaml"
  "$OUT_DIR/log.config"
  "$OUT_DIR/signing.key"
  "$OUT_DIR/element-config.json"
  "$OUT_DIR/ketesa-config.json"
  "$OUT_DIR/well-known/matrix/server"
  "$OUT_DIR/well-known/matrix/client"
)
if [[ "$COTURN_ENABLED" == "true" ]]; then
  generated_files+=("$OUT_DIR/turnserver.conf")
fi
for bridge_name in "${bridge_enabled[@]}"; do
  generated_files+=(
    "$OUT_DIR/bridges/$bridge_name/config.yaml"
    "$OUT_DIR/bridges/$bridge_name/registration.yaml"
  )
done
if ((${#bridge_enabled[@]} > 0)) && [[ "$doublepuppet_enabled" == "true" ]]; then
  generated_files+=("$OUT_DIR/bridges/doublepuppet-registration.yaml")
fi

for path in "${generated_files[@]}"; do
  [[ -f "$path" ]] || fail "missing generated file: $path (run ./setup.sh bootstrap)"
done

# Synapse requires exactly "<algorithm> <key id> <seed>" on the signing key
# line. Fail early instead of letting Synapse crash at startup.
signing_key_fields=()
read -r -a signing_key_fields <"$OUT_DIR/signing.key" || true
if [[ ${#signing_key_fields[@]} -ne 3 ||
  "${signing_key_fields[0]}" != "ed25519" ||
  -z "${signing_key_fields[1]}" ||
  -z "${signing_key_fields[2]}" ]]; then
  fail "signing.key has an invalid format (expected 'ed25519 <key id> <seed>'; run ./setup.sh bootstrap)"
fi

for key in signing_key_path macaroon_secret_key form_secret registration_shared_secret; do
  grep -q "^${key}:" "$OUT_DIR/homeserver.yaml" || fail "homeserver.yaml is missing $key"
done

if [[ "$COTURN_ENABLED" == "true" ]]; then
  grep -q "^turn_uris:" "$OUT_DIR/homeserver.yaml" || fail "homeserver.yaml is missing TURN configuration"
  [[ -s "$OUT_DIR/turnserver.conf" ]] || fail "turnserver.conf is empty"
else
  if grep -q "^turn_uris:" "$OUT_DIR/homeserver.yaml"; then
    fail "homeserver.yaml still contains TURN configuration but COTURN_ENABLED is false (run ./setup.sh bootstrap)"
  fi
fi

domain_regex="${DOMAIN//./\\.}"
for bridge_name in "${bridge_enabled[@]}"; do
  bridge_upper_name="$(bridge_upper "$bridge_name")"
  bridge_port="${BRIDGE_PORTS[$bridge_name]}"
  bridge_bot="${BRIDGE_BOTS[$bridge_name]}"
  bridge_as_key="BRIDGE_${bridge_upper_name}_AS_TOKEN"
  bridge_hs_key="BRIDGE_${bridge_upper_name}_HS_TOKEN"
  config_path="$OUT_DIR/bridges/$bridge_name/config.yaml"
  registration_path="$OUT_DIR/bridges/$bridge_name/registration.yaml"

  grep -q "/data/bridges/${bridge_name}-registration.yaml" "$OUT_DIR/homeserver.yaml" ||
    fail "homeserver.yaml is missing the $bridge_name appservice registration"
  grep -q "^    id: ${bridge_name}$" "$config_path" ||
    fail "$bridge_name config has the wrong appservice id"
  grep -q '^    address: http://synapse:8008$' "$config_path" ||
    fail "$bridge_name config does not point at the Synapse container"
  grep -q "^    domain: \"${DOMAIN}\"$" "$config_path" ||
    fail "$bridge_name config has the wrong homeserver domain"
  grep -q '^    type: sqlite3-fk-wal$' "$config_path" ||
    fail "$bridge_name config does not use SQLite"
  case "${BRIDGE_E2BE_ENABLED:-false}" in
    [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss] | [Oo][Nn] | 1) e2be="true" ;;
    *) e2be="false" ;;
  esac
  grep -q "^    allow: ${e2be}$" "$config_path" ||
    fail "$bridge_name config does not enable encryption (allow: ${e2be})"
  grep -q '^    appservice: true$' "$config_path" ||
    fail "$bridge_name config does not use appservice-mode encryption"
  grep -Fq "regex: ^@${bridge_bot}:${domain_regex}$" "$registration_path" ||
    fail "$bridge_name registration is missing the bridge bot user namespace"
  grep -q '^org.matrix.msc3202: true$' "$registration_path" ||
    fail "$bridge_name registration is missing org.matrix.msc3202 (needed for appservice-mode encryption)"
  grep -q '^    msc3202_transaction_extensions: true$' "$OUT_DIR/homeserver.yaml" ||
    fail "homeserver.yaml is missing msc3202_transaction_extensions (needed for appservice-mode encryption)"
  grep -q '^    msc2409_to_device_messages_enabled: true$' "$OUT_DIR/homeserver.yaml" ||
    fail "homeserver.yaml is missing msc2409_to_device_messages_enabled (needed for appservice-mode encryption)"
  grep -q "^    as_token: \"${!bridge_as_key}\"$" "$config_path" ||
    fail "$bridge_name config has the wrong as_token"
  grep -q "^    hs_token: \"${!bridge_hs_key}\"$" "$config_path" ||
    fail "$bridge_name config has the wrong hs_token"
  bridge_pickle_key="BRIDGE_${bridge_upper_name}_PICKLE_KEY"
  grep -Fq "pickle_key: \"${!bridge_pickle_key}\"" "$config_path" ||
    fail "$bridge_name config has the wrong encryption pickle key"
  grep -q "^    username_template: \"${bridge_name}_{{.}}\"$" "$config_path" ||
    fail "$bridge_name config has the wrong username_template"
  grep -q "^id: ${bridge_name}$" "$registration_path" ||
    fail "$bridge_name registration has the wrong id"
  grep -q "^url: http://bridge-${bridge_name}:${bridge_port}$" "$registration_path" ||
    fail "$bridge_name registration has the wrong URL"
  grep -q "^sender_localpart: ${bridge_bot}$" "$registration_path" ||
    fail "$bridge_name registration has the wrong sender_localpart"
  grep -Fq "regex: ^@${bridge_name}_.*:${domain_regex}$" "$registration_path" ||
    fail "$bridge_name registration has the wrong user namespace"
  grep -Fq "regex: ^#${bridge_name}_.*:${domain_regex}$" "$registration_path" ||
    fail "$bridge_name registration has the wrong alias namespace"
  if [[ "$doublepuppet_enabled" == "true" ]]; then
    grep -Fq "\"as_token:${BRIDGE_DOUBLEPUPPET_AS_TOKEN}\"" "$config_path" ||
      fail "$bridge_name config does not use the shared double-puppeting appservice"
  else
    if grep -q '^double_puppet:' "$config_path"; then
      fail "$bridge_name config still enables automatic double puppeting (run ./setup.sh bootstrap)"
    fi
  fi
  while IFS= read -r admin_mxid; do
    [[ -n "$admin_mxid" ]] || continue
    grep -Fq "        \"${admin_mxid}\": admin" "$config_path" ||
      fail "$bridge_name config is missing the admin permission for $admin_mxid"
  done < <(bridge_admin_users)
done

if ((${#bridge_enabled[@]} > 0)) && [[ "$doublepuppet_enabled" == "true" ]]; then
  doublepuppet_registration="$OUT_DIR/bridges/doublepuppet-registration.yaml"
  grep -q '/data/bridges/doublepuppet-registration.yaml' "$OUT_DIR/homeserver.yaml" ||
    fail "homeserver.yaml is missing the double-puppeting appservice registration"
  grep -q '^id: doublepuppet$' "$doublepuppet_registration" ||
    fail "doublepuppet registration has the wrong id"
  grep -q '^url:$' "$doublepuppet_registration" ||
    fail "doublepuppet registration must have an explicit null url"
  grep -q "^as_token: \"${BRIDGE_DOUBLEPUPPET_AS_TOKEN}\"$" "$doublepuppet_registration" ||
    fail "doublepuppet registration has the wrong as_token"
  grep -q "^hs_token: \"${BRIDGE_DOUBLEPUPPET_HS_TOKEN}\"$" "$doublepuppet_registration" ||
    fail "doublepuppet registration has the wrong hs_token"
  grep -q '^sender_localpart: doublepuppet$' "$doublepuppet_registration" ||
    fail "doublepuppet registration has the wrong sender_localpart"
  grep -Fq "regex: ^@.*:${domain_regex}$" "$doublepuppet_registration" ||
    fail "doublepuppet registration has the wrong user namespace"
  grep -q 'exclusive: false' "$doublepuppet_registration" ||
    fail "doublepuppet registration must not use an exclusive namespace"
else
  if grep -q '/data/bridges/doublepuppet-registration.yaml' "$OUT_DIR/homeserver.yaml"; then
    fail "homeserver.yaml still references the double-puppeting appservice but no bridges are enabled or automatic double puppeting is disabled (run ./setup.sh bootstrap)"
  fi
fi

for bridge_name in "${BRIDGE_NAMES[@]}"; do
  if ! bridge_is_enabled "$bridge_name"; then
    if grep -q "/data/bridges/${bridge_name}-registration.yaml" "$OUT_DIR/homeserver.yaml"; then
      fail "homeserver.yaml still references disabled bridge '$bridge_name' (run ./setup.sh bootstrap)"
    fi
  fi
done

# bootstrap copies the generated files to the paths that are actually mounted
# into the containers. Validate those copies too, otherwise a stale runtime
# file can make a healthy-looking validation pass.
check_runtime_copy() {
  local generated="$1"
  local runtime="$2"

  [[ -f "$runtime" ]] || fail "missing runtime file: $runtime (run ./setup.sh bootstrap)"
  cmp -s "$generated" "$runtime" || fail "runtime file is out of date: $runtime (run ./setup.sh bootstrap)"
}

check_runtime_copy "$OUT_DIR/homeserver.yaml" "$ROOT_DIR/synapse-data/homeserver.yaml"
check_runtime_copy "$OUT_DIR/log.config" "$ROOT_DIR/synapse-data/log.config"
check_runtime_copy "$OUT_DIR/signing.key" "$ROOT_DIR/synapse-data/signing.key"
check_runtime_copy "$OUT_DIR/element-config.json" "$ROOT_DIR/element/element-config.json"
check_runtime_copy "$OUT_DIR/ketesa-config.json" "$ROOT_DIR/ketesa/ketesa-config.json"
check_runtime_copy "$OUT_DIR/well-known/matrix/server" "$ROOT_DIR/nginx/well-known/matrix/server"
check_runtime_copy "$OUT_DIR/well-known/matrix/client" "$ROOT_DIR/nginx/well-known/matrix/client"
if [[ "$COTURN_ENABLED" == "true" ]]; then
  check_runtime_copy "$OUT_DIR/turnserver.conf" "$ROOT_DIR/coturn/turnserver.conf"
fi
for bridge_name in "${bridge_enabled[@]}"; do
  # The bridge itself may upgrade its config on startup, so only require the
  # runtime config to exist. The registration is never rewritten at runtime.
  [[ -f "$ROOT_DIR/bridges/$bridge_name/config.yaml" ]] ||
    fail "missing runtime file: $ROOT_DIR/bridges/$bridge_name/config.yaml (run ./setup.sh bootstrap)"
  [[ -f "$ROOT_DIR/bridges/$bridge_name/registration.yaml" ]] ||
    fail "missing runtime file: $ROOT_DIR/bridges/$bridge_name/registration.yaml (run ./setup.sh bootstrap)"
  check_runtime_copy \
    "$OUT_DIR/bridges/$bridge_name/registration.yaml" \
    "$ROOT_DIR/synapse-data/bridges/$bridge_name-registration.yaml"
done
if ((${#bridge_enabled[@]} > 0)) && [[ "$doublepuppet_enabled" == "true" ]]; then
  check_runtime_copy \
    "$OUT_DIR/bridges/doublepuppet-registration.yaml" \
    "$ROOT_DIR/synapse-data/bridges/doublepuppet-registration.yaml"
fi

# The containers that serve the public files run as non-root users, so the
# files must be world-readable and the well-known directories traversable.
for path in \
  "$ROOT_DIR/element/element-config.json" \
  "$ROOT_DIR/ketesa/ketesa-config.json" \
  "$ROOT_DIR/nginx/well-known/matrix/server" \
  "$ROOT_DIR/nginx/well-known/matrix/client"; do
  mode="$(stat -c '%a' "$path")"
  (( (8#$mode & 004) != 0 )) || fail "$path is not world-readable (mode $mode; run ./setup.sh bootstrap as root)"
done

for path in "$ROOT_DIR/nginx/well-known" "$ROOT_DIR/nginx/well-known/matrix"; do
  mode="$(stat -c '%a' "$path")"
  (( (8#$mode & 001) != 0 )) || fail "$path is not world-executable (mode $mode; run ./setup.sh bootstrap as root)"
done

if [[ "$COTURN_ENABLED" == "true" ]]; then
  coturn_mode="$(stat -c '%a' "$ROOT_DIR/coturn/turnserver.conf")"
  coturn_owner="$(stat -c '%u' "$ROOT_DIR/coturn/turnserver.conf")"
  if [[ "$coturn_owner" != "65534" ]] && (( (8#$coturn_mode & 004) == 0 )); then
    fail "coturn/turnserver.conf is not readable by the Coturn user (owner $coturn_owner, mode $coturn_mode; run ./setup.sh bootstrap as root)"
  fi
fi

for bridge_name in "${bridge_enabled[@]}"; do
  bridge_config="$ROOT_DIR/bridges/$bridge_name/config.yaml"
  bridge_mode="$(stat -c '%a' "$bridge_config")"
  bridge_owner="$(stat -c '%u' "$bridge_config")"
  if [[ "$bridge_owner" != "1337" ]] && (( (8#$bridge_mode & 004) == 0 )); then
    fail "bridges/$bridge_name/config.yaml is not readable by the bridge user (owner $bridge_owner, mode $bridge_mode; run ./setup.sh bootstrap as root)"
  fi

  bridge_registration="$ROOT_DIR/synapse-data/bridges/$bridge_name-registration.yaml"
  bridge_mode="$(stat -c '%a' "$bridge_registration")"
  bridge_owner="$(stat -c '%u' "$bridge_registration")"
  if [[ "$bridge_owner" != "991" ]] && (( (8#$bridge_mode & 004) == 0 )); then
    fail "synapse-data/bridges/$bridge_name-registration.yaml is not readable by the Synapse user (owner $bridge_owner, mode $bridge_mode; run ./setup.sh bootstrap as root)"
  fi
done

if ((${#bridge_enabled[@]} > 0)) && [[ "$doublepuppet_enabled" == "true" ]]; then
  doublepuppet_path="$ROOT_DIR/synapse-data/bridges/doublepuppet-registration.yaml"
  doublepuppet_mode="$(stat -c '%a' "$doublepuppet_path")"
  doublepuppet_owner="$(stat -c '%u' "$doublepuppet_path")"
  if [[ "$doublepuppet_owner" != "991" ]] && (( (8#$doublepuppet_mode & 004) == 0 )); then
    fail "synapse-data/bridges/doublepuppet-registration.yaml is not readable by the Synapse user (owner $doublepuppet_owner, mode $doublepuppet_mode; run ./setup.sh bootstrap as root)"
  fi
fi

json_files=(
  "$OUT_DIR/element-config.json"
  "$OUT_DIR/ketesa-config.json"
  "$OUT_DIR/well-known/matrix/server"
  "$OUT_DIR/well-known/matrix/client"
)

if command -v jq >/dev/null 2>&1; then
  for path in "${json_files[@]}"; do
    jq empty "$path" >/dev/null 2>&1 || fail "invalid JSON: $path"
  done
elif command -v python3 >/dev/null 2>&1; then
  python3 - "${json_files[@]}" <<'PY'
import json
import sys

for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as handle:
        json.load(handle)
PY
else
  echo "Warning: jq and python3 not found; skipping JSON validation." >&2
fi

yaml_files=("$OUT_DIR/homeserver.yaml")
for bridge_name in "${bridge_enabled[@]}"; do
  yaml_files+=(
    "$OUT_DIR/bridges/$bridge_name/config.yaml"
    "$OUT_DIR/bridges/$bridge_name/registration.yaml"
  )
done
if ((${#bridge_enabled[@]} > 0)) && [[ "$doublepuppet_enabled" == "true" ]]; then
  yaml_files+=("$OUT_DIR/bridges/doublepuppet-registration.yaml")
fi

if command -v python3 >/dev/null 2>&1; then
  python3 - "${yaml_files[@]}" <<'PY'
import sys

try:
    import yaml
except ImportError:
    sys.exit(0)

for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as handle:
        yaml.safe_load(handle)
PY
else
  echo "Warning: python3 not found; skipping YAML validation." >&2
fi

echo "Configuration validation passed."
