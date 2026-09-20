#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
Usage:
  ./setup.sh bootstrap
  ./setup.sh validate
  ./setup.sh check
  ./setup.sh up
  ./setup.sh down
  ./setup.sh logs
  ./setup.sh ps
  ./setup.sh shell-synapse
  ./setup.sh shell-npm
  ./setup.sh help

Commands:
  bootstrap   Generate config files from templates using .env values
  validate    Check env vars and generated config files
  check       Validate the docker-compose file syntax
  up          Start the stack
  down        Stop the stack
  logs        Tail logs from all services
  ps          Show container status
  shell-synapse    Open a shell in the Synapse container
  shell-npm        Open a shell in the Nginx Proxy Manager container
  help        Show this help text
EOF
}

require_env() {
  if [ ! -f "$ROOT_DIR/.env" ]; then
    echo "Missing .env. Copy .env.example to .env and update the values first."
    exit 1
  fi
}

bootstrap() {
  require_env
  "$ROOT_DIR/scripts/bootstrap.sh"
}

validate() {
  require_env
  "$ROOT_DIR/scripts/validate-config.sh"
}

check() {
  "$ROOT_DIR/scripts/check-compose.sh"
}

up() {
  docker compose -f "$ROOT_DIR/docker-compose.yml" up -d
}

down() {
  docker compose -f "$ROOT_DIR/docker-compose.yml" down
}

logs() {
  docker compose -f "$ROOT_DIR/docker-compose.yml" logs -f
}

ps() {
  docker compose -f "$ROOT_DIR/docker-compose.yml" ps
}

shell_synapse() {
  docker compose -f "$ROOT_DIR/docker-compose.yml" exec synapse /bin/bash
}

shell_npm() {
  docker compose -f "$ROOT_DIR/docker-compose.yml" exec npm /bin/bash
}

cmd="${1:-help}"
case "$cmd" in
  bootstrap)
    bootstrap
    ;;
  validate)
    validate
    ;;
  check)
    check
    ;;
  up)
    up
    ;;
  down)
    down
    ;;
  logs)
    logs
    ;;
  ps)
    ps
    ;;
  shell-synapse)
    shell_synapse
    ;;
  shell-npm)
    shell_npm
    ;;
  help|-h|--help)
    usage
    ;;
  *)
    echo "Unknown command: $cmd"
    usage
    exit 1
    ;;
 esac
