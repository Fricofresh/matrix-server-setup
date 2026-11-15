#!/usr/bin/env bash
set -Eeuo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  exec sudo -- "$BASH" "$0" "$@"
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$ROOT_DIR/.env"
EXTERNAL_PROXY_SOURCE="$ROOT_DIR/config/compose/external-proxy.override.yml"
EXTERNAL_PROXY_OVERRIDE="$ROOT_DIR/docker-compose.override.yml"

# shellcheck source=scripts/bridges/common.sh
source "$ROOT_DIR/scripts/bridges/common.sh"

red='\033[0;31m'
green='\033[0;32m'
yellow='\033[1;33m'
cyan='\033[0;36m'
reset='\033[0m'

info() { printf '%b\n' "${cyan}$*${reset}"; }
success() { printf '%b\n' "${green}$*${reset}"; }
warn() { printf '%b\n' "${yellow}$*${reset}"; }
fail() { printf '%b\n' "${red}$*${reset}" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage:
  ./setup.sh                 Run the guided first-time setup
  ./setup.sh install         Run guided setup, generate config, validate, and start
  ./setup.sh init            Create .env interactively with random secrets
  ./setup.sh bootstrap       Generate runtime config from .env
  ./setup.sh validate        Validate .env and generated config
  ./setup.sh check           Validate Docker Compose configuration
  ./setup.sh up              Generate config, validate, then start the stack
  ./setup.sh down            Stop the stack
  ./setup.sh logs            Tail service logs
  ./setup.sh ps              Show container status
  ./setup.sh shell-synapse   Open a shell in Synapse
  ./setup.sh shell-npm       Open a shell in Nginx Proxy Manager
  ./setup.sh adduser         Create a Matrix user (optionally Synapse and bridge admin)
  ./setup.sh bridges         Show bridge status and management commands
  ./setup.sh bridge-enable NAME   Enable and start a bridge (telegram, whatsapp, signal, slack, irc)
  ./setup.sh bridge-disable NAME  Disable a bridge and remove its container (data is kept)
  ./setup.sh bridge-logs NAME     Tail a bridge container's logs
  ./setup.sh help            Show this help
  ./setup.sh help-synapse    Show Synapse command help
EOF
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "Required command not found: $1"
}

random_secret() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 32
  else
    od -An -N32 -tx1 /dev/urandom | tr -d ' \n'
  fi
}

random_password() {
  random_secret | cut -c1-40
}

is_public_ipv4() {
  local ip="$1" second
  [[ "$ip" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 2
  for second in "${BASH_REMATCH[@]:1}"; do
    (( 10#$second <= 255 )) || return 2
  done
  case "$ip" in
    0.* | 10.* | 127.* | 169.254.* | 192.168.*) return 1 ;;
  esac
  second="${ip#*.}"
  second="${second%%.*}"
  if [[ "${ip%%.*}" == 172 ]]; then
    (( 10#$second >= 16 && 10#$second <= 31 )) && return 1
  fi
  if [[ "${ip%%.*}" == 100 ]]; then
    (( 10#$second >= 64 && 10#$second <= 127 )) && return 1
  fi
  return 0
}

server_ip_default() {
  local detected=""

  if command -v ip >/dev/null 2>&1; then
    detected="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "src") { print $(i + 1); exit }}')"
  fi

  if [ -z "$detected" ] && command -v hostname >/dev/null 2>&1; then
    detected="$(hostname -I 2>/dev/null | awk '{print $1}')"
  fi

  printf '%s\n' "$detected"
}

server_timezone_default() {
  local tz=""

  if command -v timedatectl >/dev/null 2>&1; then
    tz="$(timedatectl show --property=Timezone --value 2>/dev/null || true)"
  fi

  if [ -z "$tz" ] && [ -r /etc/timezone ]; then
    tz="$(head -n 1 /etc/timezone 2>/dev/null | tr -d '[:space:]')"
  fi

  if [ -z "$tz" ] && [ -L /etc/localtime ]; then
    tz="$(readlink -f /etc/localtime 2>/dev/null | sed -n 's#^.*/zoneinfo/##p')"
  fi

  # Use the detected zone only when it is a real IANA zone. A POSIX string such
  # as GMT+2 is not a zone name and has the opposite sign in glibc/Docker.
  if [ -n "$tz" ] && { [ ! -d /usr/share/zoneinfo ] || [ -e "/usr/share/zoneinfo/$tz" ]; }; then
    printf '%s' "$tz"
  else
    printf 'UTC'
  fi
}

prompt_nonempty() {
  local label="$1" default_value="${2:-}" value
  if [[ ! -t 0 ]]; then
    if [ -n "$default_value" ]; then
      printf '%s' "$default_value"
      return 0
    fi
    fail "$label is required, but stdin is not a terminal. Set it in .env or run ./setup.sh init interactively."
  fi
  if [ -n "$default_value" ]; then
    read -r -p "$label [$default_value]: " value
    value="${value:-$default_value}"
  else
    read -r -p "$label: " value
  fi
  [ -n "$value" ] || fail "$label cannot be empty"
  printf '%s' "$value"
}

init_env() {
  if ! command -v openssl >/dev/null 2>&1; then
    warn "openssl not found; falling back to /dev/urandom for secret generation."
  fi

  if [ -f "$ENV_FILE" ]; then
    if [[ ! -t 0 ]]; then
      info "Keeping the existing .env (stdin is not a terminal)."
      return
    fi
    read -r -p ".env already exists. Replace it with newly generated values? [y/N]: " answer
    [[ "$answer" =~ ^[Yy]$ ]] || { info "Keeping the existing .env"; return; }
  fi

  printf '\n%b\n' "${cyan}Matrix Server Setup — guided configuration${reset}"
  info "Answer the questions below. Passwords and shared secrets are generated locally with a cryptographically secure random source."

  local domain server_ip timezone detected_timezone detected_ip default_ip coturn_enabled answer npm_enabled npm_db_host
  local name bridge_answer telegram_api_id="" telegram_api_hash=""
  local -A bridge_answers=()
  domain="$(prompt_nonempty 'Base domain (for example example.com)')"
  is_valid_domain "$domain" ||
    fail "Base domain '$domain' is not valid. Enter a bare hostname such as example.com (no scheme, path, port, or wildcard)."

  detected_ip="$(server_ip_default)"
  default_ip="$detected_ip"

  # Coturn decides whether the public IP is mandatory: external-ip= in
  # turnserver.conf must be the public IPv4 reachable by TURN clients.
  coturn_enabled="false"
  answer=""
  if [[ -t 0 ]]; then
    read -r -p "Enable Coturn (STUN/TURN relay for voice and video)? [y/N]: " answer || true
  fi
  case "$answer" in
    [yY] | [yY][eE][sS]) coturn_enabled="true" ;;
  esac

  if [[ "$coturn_enabled" == "true" ]]; then
    if [[ -n "$default_ip" ]] && ! is_public_ipv4 "$default_ip"; then
      warn "Detected '$default_ip' is not a public IPv4 address. On a server behind NAT, 'ip route get 1.1.1.1' returns the internal IP; enter the public one."
      default_ip=""
    fi
    server_ip="$(prompt_nonempty 'Public server IP (used for Coturn and the DNS A records)' "$default_ip")"
  else
    # SERVER_IP only feeds Coturn's external-ip=; it is not needed without
    # Coturn, so do not ask for it. ensure-env.sh auto-detects a value later.
    server_ip=""
    info "Skipping SERVER_IP; it is only required for Coturn."
  fi

  if [[ -n "$server_ip" ]] && ! is_public_ipv4 "$server_ip"; then
    warn "SERVER_IP '$server_ip' does not look like a public IPv4 address. External TURN clients need the public IP of the server."
  fi

  detected_timezone="$(server_timezone_default)"
  info "Detected server timezone: $detected_timezone"
  info "Use an IANA time zone name (for example Europe/Berlin). Avoid POSIX offsets like GMT+2: glibc and Docker interpret them with the opposite sign."
  timezone="$(prompt_nonempty 'Timezone' "$detected_timezone")"

  if [ -d /usr/share/zoneinfo ] && [ ! -e "/usr/share/zoneinfo/$timezone" ]; then
    warn "Timezone '$timezone' was not found in /usr/share/zoneinfo; containers may fall back to UTC."
  fi

  npm_enabled="false"
  answer=""
  if [[ -t 0 ]]; then
    read -r -p "Enable Nginx Proxy Manager? [y/N]: " answer || true
  fi
  case "$answer" in
    [yY] | [yY][eE][sS]) npm_enabled="true" ;;
  esac

  npm_db_host=""
  if [[ "$npm_enabled" == "true" ]]; then
    info "NPM needs an external MySQL/MariaDB database. No database container is bundled in this stack."
    npm_db_host="$(prompt_nonempty 'NPM database host (for example db.example.com)')"
  fi

  info "Optional Matrix bridges can connect Telegram, WhatsApp, Signal, Slack, and IRC."
  info "You can change this later with ./setup.sh bridge-enable or ./setup.sh bridge-disable."
  for name in "${BRIDGE_NAMES[@]}"; do
    bridge_answers[$name]="false"
    bridge_answer=""
    if [[ -t 0 ]]; then
      read -r -p "Enable the ${BRIDGE_TITLES[$name]} bridge? [y/N]: " bridge_answer || true
    fi
    case "$bridge_answer" in
      [yY] | [yY][eE][sS]) bridge_answers[$name]="true" ;;
    esac
  done

  if [[ "${bridge_answers[telegram]}" == "true" ]]; then
    info "Telegram requires API credentials from https://my.telegram.org/apps."
    telegram_api_id="$(prompt_nonempty 'Telegram API ID (numeric)')"
    [[ "$telegram_api_id" =~ ^[0-9]+$ ]] || fail "Telegram API ID must be numeric."
    telegram_api_hash="$(prompt_nonempty 'Telegram API hash')"
  fi

  umask 077
  [[ -f "$ROOT_DIR/.env.example" ]] || fail "Missing $ROOT_DIR/.env.example"

  # .env.example is the source of truth for the full variable list, comments,
  # and defaults. Copy it, then replace only the values collected above (plus
  # the generated secrets).
  install -m 600 "$ROOT_DIR/.env.example" "$ENV_FILE"

  set_env_value DOMAIN "$domain"
  set_env_value SERVER_IP "$server_ip"
  set_env_value DEFAULT_TIMEZONE "$timezone"
  set_env_value COTURN_ENABLED "$coturn_enabled"
  set_env_value NPM_ENABLED "$npm_enabled"
  set_env_value NPM_DB_HOST "$npm_db_host"

  for name in "${BRIDGE_NAMES[@]}"; do
    set_env_value "BRIDGE_$(bridge_upper "$name")_ENABLED" "${bridge_answers[$name]}"
  done
  set_env_value BRIDGE_TELEGRAM_API_ID "$telegram_api_id"
  set_env_value BRIDGE_TELEGRAM_API_HASH "$telegram_api_hash"

  set_env_value POSTGRES_PASSWORD "$(random_password)"
  set_env_value NPM_DB_PASSWORD "$(random_password)"
  set_env_value TURN_SHARED_SECRET "$(random_secret)"
  set_env_value SYNAPSE_MACAROON_SECRET "$(random_secret)"
  set_env_value SYNAPSE_FORM_SECRET "$(random_secret)"
  set_env_value SYNAPSE_REGISTRATION_SECRET "$(random_secret)"

  chmod 600 "$ENV_FILE"
  sync_external_proxy_override
  success "Created $ENV_FILE with generated secrets."
  if [[ "$coturn_enabled" != "true" ]]; then
    info "Coturn is disabled. Voice and video may not work across restrictive networks."
  fi
}

require_env() {
  [ -f "$ENV_FILE" ] || fail "Missing .env. Run ./setup.sh init first."
}

load_env() {
  require_env
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
}

coturn_enabled() {
  local value=""

  [ -f "$ENV_FILE" ] || return 1
  value="$(sed -n 's/^COTURN_ENABLED=//p' "$ENV_FILE" | tail -n 1 | tr -d '"'"'"'[:space:]' | tr '[:upper:]' '[:lower:]')"

  case "$value" in
    true | yes | on | 1) return 0 ;;
    *) return 1 ;;
  esac
}

npm_enabled() {
  local value=""

  [ -f "$ENV_FILE" ] || return 1
  value="$(sed -n 's/^NPM_ENABLED=//p' "$ENV_FILE" | tail -n 1 | tr -d '"'"'"'[:space:]' | tr '[:upper:]' '[:lower:]')"

  case "$value" in
    true | yes | on | 1) return 0 ;;
    *) return 1 ;;
  esac
}

# Docker Compose automatically loads docker-compose.override.yml. Keep that
# file in sync with NPM_ENABLED so plain `docker compose up` works:
# present when NPM is disabled, absent when NPM is enabled.
sync_external_proxy_override() {
  if npm_enabled; then
    rm -f "$EXTERNAL_PROXY_OVERRIDE"
  else
    [[ -f "$EXTERNAL_PROXY_SOURCE" ]] || fail "Missing $EXTERNAL_PROXY_SOURCE"
    install -m 644 "$EXTERNAL_PROXY_SOURCE" "$EXTERNAL_PROXY_OVERRIDE"
  fi
}

compose() {
  # bridge_compose() adds the NPM override file and the coturn, npm, and
  # bridge-<name> profiles based on the current .env.
  bridge_compose "$@"
}


bootstrap() {
  "$ROOT_DIR/scripts/bootstrap.sh"
  sync_external_proxy_override
}

validate() {
  require_env
  "$ROOT_DIR/scripts/validate-config.sh"
}

check() {
  require_env
  sync_external_proxy_override
  "$ROOT_DIR/scripts/check-compose.sh"
}

up() {
  bootstrap
  validate
  if ! coturn_enabled; then
    # Remove a Coturn container left over from a previous enabled run. The
    # service lives in the coturn profile, so the profile must be named even
    # though it is not part of the active stack.
    compose --profile coturn rm -sf coturn >/dev/null 2>&1 || true
  fi
  bridge_cleanup_disabled
  compose up -d --remove-orphans || {
    echo "Error: Failed to start containers. Stopping any running containers..." >&2
    echo "Container logs:" >&2
    compose logs --no-color || true
    down
    exit 1
  }
}

down() {
  require_env
  compose down
}

logs() {
  require_env
  compose logs -f
}

ps() {
  require_env
  compose ps
}

shell_synapse() {
  require_env
  compose exec synapse /bin/bash
}

shell_npm() {
  require_env
  npm_enabled || fail "NPM is disabled. Set NPM_ENABLED=true in .env first."
  compose exec npm /bin/bash
}

help_synapse() {
  require_env
  compose exec synapse python -m synapse.app.homeserver --help
}

add_user() {
  load_env

  local admin_flag="--no-admin"
  local bridge_admin="false"
  local username=""
  local mxid=""
  local localpart=""
  local answer=""
  local name=""
  local domain_part=""
  local enabled_bridges=""
  local -a register_args=()

  enabled_bridges="$(bridge_enabled_names | tr '\n' ' ')"
  enabled_bridges="${enabled_bridges% }"

  if [[ -t 0 ]]; then
    read -r -p "Username (localpart or full @user:${DOMAIN}): " username || true
    if [[ -n "$username" ]]; then
      if [[ "$username" == @*:* ]]; then
        mxid="$username"
        domain_part="${mxid#*:}"
        [[ "$domain_part" == "$DOMAIN" ]] ||
          fail "The bridge-admin user must be on $DOMAIN."
        localpart="${mxid#@}"
        localpart="${localpart%%:*}"
      else
        localpart="$username"
        mxid="@${localpart}:${DOMAIN}"
      fi
      [[ "$localpart" =~ ^[A-Za-z0-9._=/-]+$ ]] ||
        fail "Invalid username '$username'."

      read -r -p "Create this user as a Synapse admin? [y/N]: " answer || true
      case "$answer" in
        [yY] | [yY][eE][sS]) admin_flag="--admin" ;;
      esac

      if [[ -n "$enabled_bridges" ]]; then
        answer=""
        read -r -p "Make ${mxid} an admin for the enabled bridges (${enabled_bridges})? [y/N]: " answer || true
        case "$answer" in
          [yY] | [yY][eE][sS]) bridge_admin="true" ;;
        esac
      fi
    fi
  fi

  register_args=(-c /data/homeserver.yaml "$admin_flag")
  if [[ -n "$localpart" ]]; then
    register_args+=(-u "$localpart")
  fi
  register_args+=(http://localhost:8008)

  compose exec synapse register_new_matrix_user "${register_args[@]}"

  if [[ "$bridge_admin" == "true" ]]; then
    bridge_add_admin_user "$mxid"
    "$ROOT_DIR/scripts/bridges.sh" configure
    while IFS= read -r name; do
      [[ -n "$name" ]] || continue
      if [[ "$(bridge_container_status "$name")" == "running" ]]; then
        compose restart "bridge-$name"
      fi
    done < <(bridge_enabled_names)
    success "Granted bridge admin permission to $mxid for: $enabled_bridges."
  fi
}

install_stack() {
  require_command docker
  docker compose version >/dev/null 2>&1 || fail "Docker Compose v2 is required."
  init_env
  # `up` runs bootstrap and validate itself, so only check Compose here.
  check
  info "Configuration is ready. Starting the Matrix stack..."
  up
  if npm_enabled; then
    success "Services started. Configure Nginx Proxy Manager at http://your-server-ip:81"
    warn "Next: create NPM proxy hosts for matrix, web, and admin subdomains, then request Let's Encrypt certificates."
  else
    success "Services started. NPM is disabled; use your existing reverse proxy."
    info "See the README section 'Using an external reverse proxy' for the hostnames and internal ports."
  fi

  local enabled_bridges domain
  enabled_bridges="$(bridge_enabled_names | tr '\n' ' ')"
  enabled_bridges="${enabled_bridges% }"
  if [[ -n "$enabled_bridges" ]]; then
    domain="$(sed -n 's/^DOMAIN=//p' "$ENV_FILE" | tail -n 1 | tr -d '"'"'"'[:space:]')"
    success "Enabled bridges: $enabled_bridges"
    info "Open a private chat with @<bridge>bot:$domain and send 'login' (or 'help')."
    info "Run ./setup.sh bridges for status or ./setup.sh bridge-logs <name> for logs."
  fi
}

cmd="${1:-install}"
case "$cmd" in
  init) init_env ;;
  install) install_stack ;;
  bootstrap) bootstrap ;;
  validate) validate ;;
  check) check ;;
  up) up ;;
  down) down ;;
  logs) logs ;;
  ps) ps ;;
  shell-synapse) shell_synapse ;;
  shell-npm) shell_npm ;;
  adduser) add_user ;;
  bridges | bridge-status) require_env; "$ROOT_DIR/scripts/bridges.sh" status ;;
  bridge-enable) require_env; shift; "$ROOT_DIR/scripts/bridges.sh" enable "$@" ;;
  bridge-disable) require_env; shift; "$ROOT_DIR/scripts/bridges.sh" disable "$@" ;;
  bridge-logs) require_env; shift; "$ROOT_DIR/scripts/bridges.sh" logs "$@" ;;
  help-synapse) help_synapse ;;
  help|-h|--help) usage ;;
  *) echo "Unknown command: $cmd" >&2; usage; exit 1 ;;
esac
