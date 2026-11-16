#!/usr/bin/env bash
# Manage the optional Matrix bridges. Usually called through ./setup.sh.
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"

# shellcheck source=scripts/bridges/common.sh
source "$ROOT_DIR/scripts/bridges/common.sh"

usage() {
  cat <<'EOF'
Usage: scripts/bridges.sh <command> [name]

Commands:
  list                    List all bridges and whether they are enabled
  status                  List bridges, container state, and ports
  configure               Render config/registrations for enabled bridges
  enable <name>           Enable a bridge, render config, and start it
  disable <name>          Disable a bridge and remove its container
  logs <name>             Tail a bridge's container logs
  login-help <name>       Show login instructions for a bridge

Bridges: telegram, whatsapp, signal, slack, irc
EOF
}

require_env() {
  [[ -f "$ENV_FILE" ]] || bridge_die "Missing .env. Run ./setup.sh init first."
}

load_env() {
  require_env
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
}

bridge_status() {
  local name
  local enabled
  local state

  printf '%-10s %-8s %-12s %s\n' "BRIDGE" "ENABLED" "CONTAINER" "PORT"
  for name in "${BRIDGE_NAMES[@]}"; do
    if bridge_is_enabled "$name"; then
      enabled="yes"
    else
      enabled="no"
    fi
    state="$(bridge_container_status "$name")"
    printf '%-10s %-8s %-12s %s\n' "$name" "$enabled" "$state" "${BRIDGE_PORTS[$name]}"
  done
  printf '\nCommands: ./setup.sh bridge-enable <name> | ./setup.sh bridge-disable <name> | ./setup.sh bridge-logs <name> | ./setup.sh add-bridge-admin <user>\n'
  if [[ -n "$(bridge_enabled_names)" && -z "$(bridge_admin_users)" ]]; then
    printf '\n'
    bridge_warn_if_no_admins
  fi
}

bridge_enable() {
  local name="$1"
  local key

  bridge_validate_name "$name"
  key="BRIDGE_$(bridge_upper "$name")_ENABLED"

  if bridge_is_enabled "$name"; then
    bridge_info "The $name bridge is already enabled."
  else
    set_env_value "$key" true
    printf -v "$key" '%s' true
    bridge_info "Enabled the $name bridge in $ENV_FILE."
  fi

  # Generate missing appservice tokens and prompt for Telegram API
  # credentials when they are not set yet.
  "$ROOT_DIR/scripts/ensure-env.sh" "$ENV_FILE"
  load_env

  bridge_configure_all

  if bridge_stack_running; then
    bridge_compose up -d --force-recreate "bridge-$name"
    bridge_compose restart synapse
    bridge_info "Started bridge-$name and restarted Synapse."
  else
    bridge_info "The stack is not running. Run ./setup.sh up to start it."
  fi

  if [[ -n "$(bridge_enabled_names)" && -z "$(bridge_admin_users)" ]]; then
    printf '\n'
    bridge_warn_if_no_admins
  fi
  printf '\n'
  bridge_login_help "$name"
}

bridge_disable() {
  local name="$1"
  local key

  bridge_validate_name "$name"
  key="BRIDGE_$(bridge_upper "$name")_ENABLED"

  if bridge_is_enabled "$name"; then
    set_env_value "$key" false
    printf -v "$key" '%s' false
    bridge_info "Disabled the $name bridge in $ENV_FILE."
  else
    bridge_info "The $name bridge is already disabled."
  fi

  bridge_configure_all

  if bridge_stack_running; then
    bridge_compose restart synapse
    bridge_compose --profile "bridge-$name" rm -sf "bridge-$name" >/dev/null 2>&1 || true
    bridge_info "Stopped bridge-$name and restarted Synapse. Data in bridges/$name was kept."
  else
    bridge_info "The stack is not running. Data in bridges/$name was kept."
  fi
}

bridge_logs() {
  local name="$1"

  bridge_validate_name "$name"
  bridge_compose --profile "bridge-$name" logs -f "bridge-$name"
}

bridge_configure() {
  local name
  local enabled=()

  while IFS= read -r name; do
    [[ -n "$name" ]] && enabled+=("$name")
  done < <(bridge_enabled_names)

  bridge_configure_all

  if ((${#enabled[@]} == 0)); then
    bridge_info "No bridges are enabled. Synapse's appservice list was cleared."
  else
    bridge_info "Configured bridges: ${enabled[*]}"
  fi
}

cmd="${1:-status}"
case "$cmd" in
  list | status)
    load_env
    bridge_status
    ;;
  configure)
    load_env
    bridge_configure
    ;;
  enable)
    load_env
    bridge_enable "${2:-}"
    ;;
  disable)
    load_env
    bridge_disable "${2:-}"
    ;;
  logs)
    load_env
    bridge_logs "${2:-}"
    ;;
  login-help)
    load_env
    bridge_validate_name "${2:-}"
    bridge_login_help "${2:-}"
    ;;
  help | -h | --help)
    usage
    ;;
  *)
    printf 'Unknown command: %s\n\n' "$cmd" >&2
    usage >&2
    exit 1
    ;;
esac
