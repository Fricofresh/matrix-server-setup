#!/usr/bin/env bash
# Shared helpers for the optional Matrix bridges.
#
# This file is sourced by setup.sh, scripts/ensure-env.sh, scripts/bridges.sh,
# scripts/validate-config.sh, and scripts/check-compose.sh. It must not change
# shell options.

BRIDGE_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BRIDGE_ROOT_DIR="$(cd "$BRIDGE_LIB_DIR/../.." && pwd)"
: "${ENV_FILE:=$BRIDGE_ROOT_DIR/.env}"

BRIDGE_NAMES=(telegram whatsapp signal slack irc)
declare -gA BRIDGE_TITLES=()
declare -gA BRIDGE_PORTS=()
declare -gA BRIDGE_BOTS=()
declare -gA BRIDGE_PREFIXES=()

# shellcheck source=scripts/bridges/telegram.sh
source "$BRIDGE_LIB_DIR/telegram.sh"
# shellcheck source=scripts/bridges/whatsapp.sh
source "$BRIDGE_LIB_DIR/whatsapp.sh"
# shellcheck source=scripts/bridges/signal.sh
source "$BRIDGE_LIB_DIR/signal.sh"
# shellcheck source=scripts/bridges/slack.sh
source "$BRIDGE_LIB_DIR/slack.sh"
# shellcheck source=scripts/bridges/irc.sh
source "$BRIDGE_LIB_DIR/irc.sh"

bridge_info() {
  printf '%s\n' "$*"
}

bridge_warn() {
  printf 'Warning: %s\n' "$*" >&2
}

bridge_die() {
  printf '%s\n' "$*" >&2
  exit 1
}

bridge_upper() {
  printf '%s' "${1^^}"
}

bridge_validate_name() {
  local name="${1:-}"

  if [[ -z "$name" ]]; then
    bridge_die "Missing bridge name. Available bridges: ${BRIDGE_NAMES[*]}"
  fi
  if [[ -z "${BRIDGE_PORTS[$name]+set}" ]]; then
    bridge_die "Unknown bridge '$name'. Available bridges: ${BRIDGE_NAMES[*]}"
  fi
}

# Accept a bare DNS name such as example.com. Reject schemes, paths, ports,
# wildcards, and empty labels so DOMAIN cannot corrupt the generated URLs or
# Synapse's server_name.
is_valid_domain() {
  local domain="${1:-}"
  local label
  local -a labels=()

  [[ ${#domain} -ge 4 && ${#domain} -le 253 ]] || return 1
  [[ "$domain" =~ ^[A-Za-z0-9.-]+$ ]] || return 1
  [[ "$domain" != .* && "$domain" != *. && "$domain" != *..* ]] || return 1

  IFS='.' read -r -a labels <<<"$domain"
  ((${#labels[@]} >= 2)) || return 1

  for label in "${labels[@]}"; do
    [[ ${#label} -le 63 ]] || return 1
    [[ "$label" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$ ]] || return 1
  done
}

# Accept a relative path below /opt for the installed stack. Nested paths such
# as "matrix" or "matrix/server" are allowed; absolute paths and "." or ".."
# components are rejected so the installer cannot escape /opt.
is_valid_install_subdir() {
  local subdir="${1:-}"
  local component
  local -a components=()

  [[ -n "$subdir" && "$subdir" != /* && "$subdir" != */ ]] || return 1
  [[ "$subdir" =~ ^[A-Za-z0-9._/-]+$ ]] || return 1

  IFS='/' read -r -a components <<<"$subdir"
  for component in "${components[@]}"; do
    [[ -n "$component" && "$component" != "." && "$component" != ".." ]] || return 1
  done
}

bridge_flag_enabled() {
  local key="$1"
  local value="${!key-}"

  if [[ -z "$value" && -f "$ENV_FILE" ]]; then
    value="$(sed -n "s/^${key}=//p" "$ENV_FILE" | tail -n 1)"
    value="${value#\'}"
    value="${value%\'}"
    value="${value#\"}"
    value="${value%\"}"
    value="${value//[[:space:]]/}"
  fi

  case "${value,,}" in
    true | yes | on | 1) return 0 ;;
    *) return 1 ;;
  esac
}

bridge_is_enabled() {
  local name="$1"
  bridge_flag_enabled "BRIDGE_$(bridge_upper "$name")_ENABLED"
}

bridge_enabled_names() {
  local name

  for name in "${BRIDGE_NAMES[@]}"; do
    if bridge_is_enabled "$name"; then
      printf '%s\n' "$name"
    fi
  done
}

# Update a key in .env using the same single-quoted representation as
# scripts/ensure-env.sh. Single quotes are understood by both `source` and the
# Docker Compose .env parser. This is also used by setup.sh when it copies
# .env.example to .env.
set_env_value() {
  local key="$1"
  local value="$2"
  local quoted
  local tmp

  if [[ "$value" == *"'"* || "$value" == *$'\n'* ]]; then
    bridge_die "Value for $key must not contain single quotes or newlines."
  fi
  quoted="'$value'"

  tmp="$(mktemp "${ENV_FILE}.XXXXXX")"
  if ! ENV_KEY="$key" ENV_VALUE="$quoted" awk '
    BEGIN {
      key = ENVIRON["ENV_KEY"]
      value = ENVIRON["ENV_VALUE"]
      found = 0
    }
    index($0, key "=") == 1 {
      print key "=" value
      found = 1
      next
    }
    { print }
    END {
      if (!found) {
        print key "=" value
      }
    }
  ' "$ENV_FILE" >"$tmp"; then
    rm -f "$tmp"
    bridge_die "Failed to update $ENV_FILE"
  fi

  chmod 600 "$tmp"
  mv -f "$tmp" "$ENV_FILE"
}

bridge_generate_secret() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 32
  else
    od -An -N32 -tx1 /dev/urandom | tr -d ' \n'
  fi
}

is_valid_matrix_user_id() {
  local mxid="${1:-}"
  local localpart domain

  [[ "$mxid" == @*:* ]] || return 1
  localpart="${mxid#@}"
  localpart="${localpart%%:*}"
  domain="${mxid#*:}"

  [[ "$localpart" =~ ^[A-Za-z0-9._=/-]+$ ]] || return 1
  is_valid_domain "$domain"
}

# Convert a localpart or full Matrix user ID into a full ID on the given
# domain. Prints the full ID on success and returns 1 for invalid input or a
# user ID on a different domain.
bridge_normalize_user_id() {
  local input="${1:-}"
  local domain="${2:-}"

  [[ -n "$input" && -n "$domain" ]] || return 1

  if [[ "$input" == @*:* ]]; then
    is_valid_matrix_user_id "$input" || return 1
    [[ "${input#*:}" == "$domain" ]] || return 1
    printf '%s\n' "$input"
    return 0
  fi

  is_valid_matrix_user_id "@${input}:${domain}" || return 1
  printf '@%s:%s\n' "$input" "$domain"
}

# Print the configured bridge admin user IDs, one per line.
bridge_admin_users() {
  local value="${BRIDGE_ADMIN_USERS-}"
  local user
  local -a users=()

  if [[ -z "$value" && -f "$ENV_FILE" ]]; then
    value="$(sed -n 's/^BRIDGE_ADMIN_USERS=//p' "$ENV_FILE" | tail -n 1)"
    value="${value#\'}"
    value="${value%\'}"
    value="${value#\"}"
    value="${value%\"}"
  fi

  read -r -a users <<<"$value" || true
  for user in "${users[@]}"; do
    [[ -n "$user" ]] && printf '%s\n' "$user"
  done
}

# Append a user ID to BRIDGE_ADMIN_USERS in .env, preserving the existing list.
bridge_add_admin_user() {
  local mxid="${1:-}"
  local user
  local -a users=()

  is_valid_matrix_user_id "$mxid" || bridge_die "Invalid Matrix user ID '$mxid'."
  [[ -n "${ENV_FILE-}" ]] || bridge_die "ENV_FILE is not set."

  while IFS= read -r user; do
    [[ -n "$user" ]] || continue
    users+=("$user")
    if [[ "$user" == "$mxid" ]]; then
      export BRIDGE_ADMIN_USERS="${users[*]}"
      return 0
    fi
  done < <(bridge_admin_users)

  users+=("$mxid")
  set_env_value BRIDGE_ADMIN_USERS "${users[*]}"
  export BRIDGE_ADMIN_USERS="${users[*]}"
}

# Render the permissions entries for BRIDGE_ADMIN_USERS. The leading spaces
# match the indentation of the permissions block in the bridge config template.
bridge_render_admin_permissions() {
  local mxid

  while IFS= read -r mxid; do
    [[ -n "$mxid" ]] || continue
    if is_valid_matrix_user_id "$mxid"; then
      printf '        "%s": admin\n' "$mxid"
    else
      bridge_warn "Ignoring invalid BRIDGE_ADMIN_USERS entry '$mxid' (expected a full Matrix user ID)."
    fi
  done < <(bridge_admin_users)
}

# Warn when at least one bridge is enabled but no bridge admins are configured.
bridge_warn_if_no_admins() {
  [[ -n "$(bridge_enabled_names)" ]] || return 0
  [[ -z "$(bridge_admin_users)" ]] || return 0

  bridge_warn "No bridge admins configured. Run ./setup.sh adduser for a new user, or ./setup.sh add-bridge-admin <user> to promote an existing user."
}

# Generate appservice tokens and the end-to-bridge encryption pickle key for a
# bridge if they are missing or still have the .env.example placeholder.
# Values are also exported in the current shell.
bridge_ensure_tokens() {
  local name="$1"
  local upper
  local key
  local current

  upper="$(bridge_upper "$name")"
  for key in "BRIDGE_${upper}_AS_TOKEN" "BRIDGE_${upper}_HS_TOKEN" "BRIDGE_${upper}_PICKLE_KEY"; do
    current="${!key-}"
    if [[ -z "$current" || "$current" == "change-me" ]]; then
      current="$(bridge_generate_secret)"
      set_env_value "$key" "$current"
    fi
    printf -v "$key" '%s' "$current"
  done
}

# Automatic double puppeting uses one shared, non-exclusive appservice
# registration. Its token is separate from every bridge's own as_token.
bridge_ensure_doublepuppet_tokens() {
  local key
  local current

  for key in BRIDGE_DOUBLEPUPPET_AS_TOKEN BRIDGE_DOUBLEPUPPET_HS_TOKEN; do
    current="${!key-}"
    if [[ -z "$current" || "$current" == "change-me" ]]; then
      current="$(bridge_generate_secret)"
      set_env_value "$key" "$current"
    fi
    printf -v "$key" '%s' "$current"
  done
}

# Automatic double puppeting lets the bridges join a user's real Matrix
# account into new portal rooms right away. When it is disabled, new portal
# rooms show up as normal invites that the user accepts manually.
bridge_doublepuppet_enabled() {
  bridge_flag_enabled BRIDGE_DOUBLEPUPPET_ENABLED
}

# Render the double_puppet section of the bridge config template. The value is
# fully substituted here so the multi-line block does not depend on the order
# of the other template placeholders. When automatic double puppeting is
# disabled, only a comment is rendered.
bridge_render_doublepuppet_config() {
  if ! bridge_doublepuppet_enabled; then
    printf '%s\n' \
      '# Automatic double puppeting is disabled (BRIDGE_DOUBLEPUPPET_ENABLED=false).' \
      '# New portal rooms show up as normal invites that you accept manually.'
    return 0
  fi
  local as_token="${BRIDGE_DOUBLEPUPPET_AS_TOKEN-}"
  [[ -n "$as_token" ]] || bridge_die "Missing the shared double-puppeting appservice token. Run ./setup.sh bootstrap."
  printf '%s\n' \
    '# Allow users on this homeserver to use automatic double puppeting. This uses' \
    '# a separate, non-exclusive appservice registration shared by all bridges, so' \
    "# the bridge can act as the user's real Matrix account." \
    'double_puppet:' \
    '    secrets:' \
    "        \"${DOMAIN}\": \"as_token:${as_token}\""
}

bridge_require_telegram_credentials() {
  local api_id="${BRIDGE_TELEGRAM_API_ID-}"
  local api_hash="${BRIDGE_TELEGRAM_API_HASH-}"

  if [[ ! "$api_id" =~ ^[0-9]+$ ]]; then
    bridge_die "BRIDGE_TELEGRAM_API_ID is required and must be numeric when the Telegram bridge is enabled. Run ./setup.sh bridge-enable telegram or edit .env."
  fi
  if [[ -z "$api_hash" ]]; then
    bridge_die "BRIDGE_TELEGRAM_API_HASH is required when the Telegram bridge is enabled. Run ./setup.sh bridge-enable telegram or edit .env."
  fi
}

bridge_network_config() {
  local name="$1"
  local func="bridge_network_${name//-/_}"

  if ! declare -F "$func" >/dev/null 2>&1; then
    bridge_die "Bridge '$name' does not define a network config."
  fi
  "$func"
}

bridge_login_help() {
  local name="$1"
  local func="bridge_login_help_${name//-/_}"

  if ! declare -F "$func" >/dev/null 2>&1; then
    bridge_die "Bridge '$name' does not define login instructions."
  fi
  "$func"
}

# Render a ${KEY}-style template. Values are substituted literally, including
# multi-line values such as the bridge-specific network block.
bridge_render_file() {
  local template="$1"
  local output="$2"
  shift 2

  local content
  local assignment
  local key
  local value
  local tmp

  content="$(<"$template")"
  for assignment in "$@"; do
    key="${assignment%%=*}"
    value="${assignment#*=}"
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

bridge_generate_bridge() {
  local name="$1"
  local upper
  local as_key
  local hs_key
  local as_token
  local hs_token
  local port
  local bot
  local prefix
  local title
  local domain_regex
  local network_config
  local admin_permissions
  local out_dir
  local template_dir
  local doublepuppet_config

  upper="$(bridge_upper "$name")"
  as_key="BRIDGE_${upper}_AS_TOKEN"
  hs_key="BRIDGE_${upper}_HS_TOKEN"
  as_token="${!as_key-}"
  hs_token="${!hs_key-}"
  port="${BRIDGE_PORTS[$name]}"
  bot="${BRIDGE_BOTS[$name]}"
  prefix="${BRIDGE_PREFIXES[$name]}"
  title="${BRIDGE_TITLES[$name]}"
  domain_regex="${DOMAIN//./\\.}"
  network_config="$(bridge_network_config "$name")"
  admin_permissions="$(bridge_render_admin_permissions)"
  out_dir="$BRIDGE_ROOT_DIR/config/generated/bridges/$name"
  template_dir="$BRIDGE_ROOT_DIR/config/templates"

  if [[ -z "$as_token" || -z "$hs_token" ]]; then
    bridge_die "Missing appservice tokens for the $name bridge. Run ./setup.sh bootstrap."
  fi
  doublepuppet_config="$(bridge_render_doublepuppet_config)"

  mkdir -p "$out_dir"
  chmod 700 "$out_dir"

  local e2be_enabled
  local pickle_key
  local pickle_key_name

  if bridge_flag_enabled BRIDGE_E2BE_ENABLED; then
    e2be_enabled="true"
  else
    e2be_enabled="false"
  fi
  pickle_key_name="BRIDGE_${upper}_PICKLE_KEY"
  pickle_key="${!pickle_key_name-}"
  if [[ -z "$pickle_key" || "$pickle_key" == "change-me" ]]; then
    pickle_key="$(bridge_generate_secret)"
    set_env_value "$pickle_key_name" "$pickle_key"
    printf -v "$pickle_key_name" '%s' "$pickle_key"
  fi

  bridge_render_file \
    "$template_dir/bridge-config.yaml.template" \
    "$out_dir/config.yaml" \
    "BRIDGE_NAME=$name" \
    "BRIDGE_PORT=$port" \
    "BRIDGE_DOMAIN=$DOMAIN" \
    "BRIDGE_AS_TOKEN=$as_token" \
    "BRIDGE_HS_TOKEN=$hs_token" \
    "BRIDGE_BOT_USERNAME=$bot" \
    "BRIDGE_DISPLAY_NAME=$title" \
    "BRIDGE_COMMAND_PREFIX=$prefix" \
    "BRIDGE_DATABASE_URI=file:/data/mautrix-$name.db?_txlock=immediate" \
    "BRIDGE_E2BE_ENABLED=$e2be_enabled" \
    "BRIDGE_E2BE_PICKLE_KEY=$pickle_key" \
    "BRIDGE_DOUBLEPUPPET_CONFIG=$doublepuppet_config" \
    "BRIDGE_ADMIN_PERMISSIONS=$admin_permissions" \
    "BRIDGE_NETWORK_CONFIG=$network_config"

  bridge_render_file \
    "$template_dir/bridge-registration.yaml.template" \
    "$out_dir/registration.yaml" \
    "BRIDGE_NAME=$name" \
    "BRIDGE_PORT=$port" \
    "BRIDGE_DOMAIN=$DOMAIN" \
    "BRIDGE_DOMAIN_REGEX=$domain_regex" \
    "BRIDGE_AS_TOKEN=$as_token" \
    "BRIDGE_HS_TOKEN=$hs_token" \
    "BRIDGE_BOT_USERNAME=$bot"

  bridge_install_bridge "$name"
}

bridge_generate_doublepuppet_registration() {
  local out_dir="$BRIDGE_ROOT_DIR/config/generated/bridges"
  local synapse_dir="$BRIDGE_ROOT_DIR/synapse-data/bridges"
  local domain_regex="${DOMAIN//./\\.}"
  local as_token="${BRIDGE_DOUBLEPUPPET_AS_TOKEN-}"
  local hs_token="${BRIDGE_DOUBLEPUPPET_HS_TOKEN-}"

  if [[ -z "$as_token" || -z "$hs_token" ]]; then
    bridge_die "Missing double-puppeting appservice tokens. Run ./setup.sh bootstrap."
  fi

  mkdir -p "$out_dir" "$synapse_dir"
  chmod 700 "$out_dir" "$synapse_dir"

  bridge_render_file \
    "$BRIDGE_ROOT_DIR/config/templates/bridge-doublepuppet-registration.yaml.template" \
    "$out_dir/doublepuppet-registration.yaml" \
    "BRIDGE_DOMAIN_REGEX=$domain_regex" \
    "BRIDGE_DOUBLEPUPPET_AS_TOKEN=$as_token" \
    "BRIDGE_DOUBLEPUPPET_HS_TOKEN=$hs_token"

  install -m 600 "$out_dir/doublepuppet-registration.yaml" "$synapse_dir/doublepuppet-registration.yaml"
  if [[ "${EUID}" -eq 0 ]]; then
    chown 991:991 "$synapse_dir" "$synapse_dir/doublepuppet-registration.yaml"
  fi
}

bridge_remove_doublepuppet_registration() {
  rm -f \
    "$BRIDGE_ROOT_DIR/config/generated/bridges/doublepuppet-registration.yaml" \
    "$BRIDGE_ROOT_DIR/synapse-data/bridges/doublepuppet-registration.yaml"
}

bridge_install_bridge() {
  local name="$1"
  local out_dir="$BRIDGE_ROOT_DIR/config/generated/bridges/$name"
  local runtime_dir="$BRIDGE_ROOT_DIR/bridges/$name"
  local synapse_dir="$BRIDGE_ROOT_DIR/synapse-data/bridges"

  mkdir -p "$runtime_dir" "$synapse_dir"
  chmod 700 "$runtime_dir" "$synapse_dir"

  install -m 600 "$out_dir/config.yaml" "$runtime_dir/config.yaml"
  install -m 600 "$out_dir/registration.yaml" "$runtime_dir/registration.yaml"
  install -m 600 "$out_dir/registration.yaml" "$synapse_dir/$name-registration.yaml"

  if [[ "${EUID}" -eq 0 ]]; then
    # The bridge image runs as UID/GID 1337 and needs to own its SQLite
    # database as well as the config file.
    chown -R 1337:1337 "$runtime_dir"
    # Synapse runs as UID/GID 991 and must be able to read the registration.
    chown 991:991 "$synapse_dir" "$synapse_dir/$name-registration.yaml"
  fi
}

# Replace the managed # BEGIN BRIDGES / # END BRIDGES block in homeserver.yaml.
# The block is always placed at the end, which keeps it valid regardless of the
# surrounding YAML and makes repeated runs idempotent.
bridge_update_homeserver() {
  local file="$1"
  local block="${file}.bridges.block"
  local filtered="${file}.bridges.filtered"
  local candidate="${file}.bridges.candidate"
  local mode
  local uid
  local gid
  local name
  local -a names=()

  [[ -f "$file" ]] || return 0

  while IFS= read -r name; do
    [[ -n "$name" ]] && names+=("$name")
  done < <(bridge_enabled_names)

  {
    printf '# BEGIN BRIDGES\n'
    if ((${#names[@]} > 0)); then
      printf 'app_service_config_files:\n'
      for name in "${names[@]}"; do
        printf '  - /data/bridges/%s-registration.yaml\n' "$name"
      done
      if bridge_doublepuppet_enabled; then
        printf '  - /data/bridges/doublepuppet-registration.yaml\n'
      fi
      # Required by the bridges' end-to-bridge encryption in appservice
      # (/sync-less) mode: to-device messages (MSC2409) and device list
      # changes (MSC3202) delivered inside appservice transactions.
      printf 'experimental_features:\n'
      printf '    msc3202_transaction_extensions: true\n'
      printf '    msc2409_to_device_messages_enabled: true\n'
    fi
    printf '# END BRIDGES\n'
  } >"$block"

  awk '
    /^# BEGIN BRIDGES$/ { in_block = 1; next }
    /^# END BRIDGES$/ { in_block = 0; next }
    !in_block { lines[++n] = $0 }
    END {
      last = n
      while (last > 0 && lines[last] ~ /^[[:space:]]*$/) last--
      for (i = 1; i <= last; i++) print lines[i]
    }
  ' "$file" >"$filtered"

  {
    cat "$filtered"
    printf '\n'
    cat "$block"
  } >"$candidate"

  if cmp -s "$candidate" "$file"; then
    rm -f "$block" "$filtered" "$candidate"
    return 0
  fi

  mode="$(stat -c '%a' "$file")"
  uid="$(stat -c '%u' "$file")"
  gid="$(stat -c '%g' "$file")"
  chmod "$mode" "$candidate"
  if [[ "${EUID}" -eq 0 ]]; then
    chown "$uid:$gid" "$candidate"
  fi
  mv -f "$candidate" "$file"
  rm -f "$block" "$filtered"
}

bridge_configure_all() {
  local name
  local -a enabled=()

  while IFS= read -r name; do
    [[ -n "$name" ]] && enabled+=("$name")
  done < <(bridge_enabled_names)

  if ((${#enabled[@]} > 0)) && bridge_doublepuppet_enabled; then
    # The shared double-puppeting registration must exist before the bridge
    # configs reference its token.
    bridge_ensure_doublepuppet_tokens
    bridge_generate_doublepuppet_registration
  else
    bridge_remove_doublepuppet_registration
  fi

  for name in "${enabled[@]}"; do
    bridge_ensure_tokens "$name"
    if [[ "$name" == "telegram" ]]; then
      bridge_require_telegram_credentials
    fi
    bridge_generate_bridge "$name"
  done

  bridge_update_homeserver "$BRIDGE_ROOT_DIR/config/generated/homeserver.yaml"
  bridge_update_homeserver "$BRIDGE_ROOT_DIR/synapse-data/homeserver.yaml"
}

# Run docker compose with the same override file and profiles as setup.sh.
bridge_compose() {
  local -a args=(
    docker compose
    --project-directory "$BRIDGE_ROOT_DIR"
    -f "$BRIDGE_ROOT_DIR/docker-compose.yml"
  )
  local name

  if ! bridge_flag_enabled NPM_ENABLED && [[ -f "$BRIDGE_ROOT_DIR/docker-compose.override.yml" ]]; then
    args+=(-f "$BRIDGE_ROOT_DIR/docker-compose.override.yml")
  fi

  if bridge_flag_enabled COTURN_ENABLED; then
    args+=(--profile coturn)
  fi
  if bridge_flag_enabled NPM_ENABLED; then
    args+=(--profile npm)
  fi

  while IFS= read -r name; do
    [[ -n "$name" ]] && args+=(--profile "bridge-$name")
  done < <(bridge_enabled_names)

  "${args[@]}" "$@"
}

bridge_stack_running() {
  command -v docker >/dev/null 2>&1 || return 1
  [[ -n "$(bridge_compose ps -q synapse 2>/dev/null || true)" ]]
}

bridge_container_status() {
  local name="$1"
  local id

  command -v docker >/dev/null 2>&1 || {
    printf 'unknown'
    return 0
  }

  id="$(bridge_compose --profile "bridge-$name" ps -aq "bridge-$name" 2>/dev/null | head -n 1 || true)"
  if [[ -z "$id" ]]; then
    printf 'not created'
    return 0
  fi

  docker inspect --format '{{.State.Status}}' "$id" 2>/dev/null || printf 'unknown'
}

# Remove containers for bridges that are no longer enabled. The
# `up --remove-orphans` flag normally does this too, but profiles are involved,
# so be explicit for the same reason setup.sh removes a disabled Coturn
# container.
bridge_cleanup_disabled() {
  local name

  command -v docker >/dev/null 2>&1 || return 0

  for name in "${BRIDGE_NAMES[@]}"; do
    if ! bridge_is_enabled "$name"; then
      bridge_compose --profile "bridge-$name" rm -sf "bridge-$name" >/dev/null 2>&1 || true
    fi
  done
}
