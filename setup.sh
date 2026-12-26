#!/usr/bin/env bash
set -Eeuo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  exec sudo -- "$BASH" "$0" "$@"
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$ROOT_DIR/.env"
EXTERNAL_PROXY_SOURCE="$ROOT_DIR/config/compose/external-proxy.override.yml"
EXTERNAL_PROXY_OVERRIDE="$ROOT_DIR/docker-compose.override.yml"
INSTALL_PARENT_DIR="/opt"
DEFAULT_INSTALL_SUBDIR="matrix-server"
VERSION_FILE_NAME=".installed-version"

# Files and directories that make up an installation. These are the only paths
# compared and copied when updating an existing installation from this
# repository; generated runtime state (config/generated, synapse-data, .env,
# ...) is never touched.
INSTALL_FILES=(setup.sh README.md docker-compose.yml .env.example)
INSTALL_DIRS=(compose-files config/templates config/nginx config/compose scripts)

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
  ./setup.sh install         Run guided setup (installs under /opt/), generate config, validate, and start
  ./setup.sh sync            Copy repository updates into an existing /opt/ installation (asks first)
  ./setup.sh init            Create .env interactively with random secrets
  ./setup.sh bootstrap       Generate runtime config from .env
  ./setup.sh validate        Validate .env and generated config
  ./setup.sh check           Validate Compose configuration
  ./setup.sh up              Generate config, validate, then start the stack
  ./setup.sh down            Stop the stack
  ./setup.sh logs            Tail service logs
  ./setup.sh ps              Show container status
  ./setup.sh shell-synapse   Open a shell in Synapse
  ./setup.sh shell-npm       Open a shell in Nginx Proxy Manager
  ./setup.sh adduser         Create a Matrix user (optionally Synapse and bridge admin)
  ./setup.sh add-bridge-admin [USER]  Grant an existing user bridge admin permission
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

# Ask where below /opt the stack should be installed. The answer is a relative
# path, so "matrix" installs to /opt/matrix. Non-interactive runs use the
# default so automation keeps working.
prompt_install_subdir() {
  local default_subdir="$1" answer

  if [[ ! -t 0 ]]; then
    printf '%s' "$default_subdir"
    return 0
  fi

  while true; do
    read -r -p "Installation subdirectory under ${INSTALL_PARENT_DIR}/ [$default_subdir]: " answer || answer=""
    answer="${answer:-$default_subdir}"
    # Be forgiving when the user types the full path despite the prompt.
    if [[ "$answer" == "$INSTALL_PARENT_DIR"/* ]]; then
      answer="${answer#"$INSTALL_PARENT_DIR"/}"
    fi
    if is_valid_install_subdir "$answer"; then
      printf '%s' "$answer"
      return 0
    fi
    warn "Enter a relative path such as 'matrix' or 'matrix/server' (no '..', no absolute paths outside ${INSTALL_PARENT_DIR}/)."
  done
}

# Copy the installer and the files required at runtime into the install
# directory. Existing runtime data, generated config, and .env are kept so this
# also works as an in-place upgrade.
install_project_files() {
  local dest="$1"
  local item

  install -d -m 755 "$dest"
  for item in "${INSTALL_FILES[@]}"; do
    [[ -f "$ROOT_DIR/$item" ]] || fail "Missing required installer file: $ROOT_DIR/$item"
    cp -a "$ROOT_DIR/$item" "$dest/"
  done
  for item in "${INSTALL_DIRS[@]}"; do
    [[ -d "$ROOT_DIR/$item" ]] || fail "Missing required installer directory: $ROOT_DIR/$item"
    install -d "$dest/$item"
    cp -a "$ROOT_DIR/$item/." "$dest/$item/"
  done

  # Preserve a pre-configured .env, but never overwrite the one in an existing
  # installation.
  if [[ -f "$ENV_FILE" && ! -f "$dest/.env" ]]; then
    install -m 600 "$ENV_FILE" "$dest/.env"
  fi
}

repo_git() {
  git -C "$ROOT_DIR" "$@" 2>/dev/null || true
}

repo_version_label() {
  local label
  label="$(repo_git describe --always --dirty)"
  printf '%s' "${label:-unknown}"
}

installed_version_file() {
  printf '%s/%s' "$1" "$VERSION_FILE_NAME"
}

# Record the source revision of the files copied into an installation so later
# runs can tell whether the repository moved forward.
write_installed_version() {
  local dest="$1" commit dirty
  commit="$(repo_git rev-parse HEAD)"
  dirty=0
  [[ -n "$(repo_git status --porcelain)" ]] && dirty=1
  {
    printf '# Written by setup.sh. Identifies the source revision of the installed files.\n'
    printf 'COMMIT=%s\n' "${commit:-unknown}"
    printf 'DIRTY=%s\n' "$dirty"
    printf 'DESCRIBE=%s\n' "$(repo_version_label)"
    printf 'INSTALLED_AT=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } > "$(installed_version_file "$dest")"
}

read_installed_version() {
  local file
  file="$(installed_version_file "$1")"
  DEPLOYED_COMMIT="unknown"
  DEPLOYED_DESCRIBE="unknown"
  if [[ -f "$file" ]]; then
    DEPLOYED_COMMIT="$(sed -n 's/^COMMIT=//p' "$file" | tail -n 1)"
    DEPLOYED_DESCRIBE="$(sed -n 's/^DESCRIBE=//p' "$file" | tail -n 1)"
    [[ -n "$DEPLOYED_COMMIT" ]] || DEPLOYED_COMMIT="unknown"
    [[ -n "$DEPLOYED_DESCRIBE" ]] || DEPLOYED_DESCRIBE="unknown"
  fi
}

# Classify one repository file against its counterpart in the installation:
#   M  exists in both, contents differ
#   +  only in the repository (missing in the installation)
#   -  only in the installation (kept as is, never overwritten or deleted)
classify_change() {
  local dest="$1" rel="$2"
  if [[ ! -e "$dest/$rel" ]]; then
    INSTALL_CHANGES+=("+ $rel")
  elif ! cmp -s "$ROOT_DIR/$rel" "$dest/$rel"; then
    INSTALL_CHANGES+=("M $rel")
  fi
}

# Fill INSTALL_CHANGES with "status path" entries describing the differences
# between this repository and an existing installation.
collect_install_changes() {
  local dest="$1" item path rel
  INSTALL_CHANGES=()

  for item in "${INSTALL_FILES[@]}"; do
    [[ -f "$ROOT_DIR/$item" ]] || fail "Missing required installer file: $ROOT_DIR/$item"
    classify_change "$dest" "$item"
  done
  for item in "${INSTALL_DIRS[@]}"; do
    [[ -d "$ROOT_DIR/$item" ]] || fail "Missing required installer directory: $ROOT_DIR/$item"
    while IFS= read -r -d '' path; do
      rel="${path#"$ROOT_DIR/"}"
      classify_change "$dest" "$rel"
    done < <(find "$ROOT_DIR/$item" -type f -print0 | sort -z)
  done

  # Report files that only exist in the installation so a divergent copy is
  # visible. They are informational only; this script never deletes them.
  for item in "${INSTALL_DIRS[@]}"; do
    [[ -d "$dest/$item" ]] || continue
    while IFS= read -r -d '' path; do
      rel="${path#"$dest/"}"
      [[ -e "$ROOT_DIR/$rel" ]] || INSTALL_CHANGES+=("- $rel")
    done < <(find "$dest/$item" -type f -print0 | sort -z)
  done
}

show_change_diff() {
  local dest="$1" entry="$2" status="${entry%% *}" rel="${entry#* }"
  case "$status" in
    M)
      # Deployed file first, repository second: the '+' lines are what the
      # update will apply to the deployed copy.
      info "Diff for: $rel (deployed -> repository; '+' lines will be copied)"
      git -C "$ROOT_DIR" --no-pager diff --no-index -- "$dest/$rel" "$ROOT_DIR/$rel" 2>/dev/null || true
      ;;
    +)
      info "Diff for: $rel (new file from the repository)"
      git -C "$ROOT_DIR" --no-pager diff --no-index -- /dev/null "$ROOT_DIR/$rel" 2>/dev/null || true
      ;;
    -)
      info "Only in the deployed installation (kept, not overwritten): $rel"
      git -C "$ROOT_DIR" --no-pager diff --no-index -- /dev/null "$dest/$rel" 2>/dev/null || true
      ;;
  esac
}

print_install_changes() {
  local entry status rel
  for entry in "${INSTALL_CHANGES[@]}"; do
    status="${entry%% *}"
    rel="${entry#* }"
    case "$status" in
      M) printf '  modified       %s\n' "$rel" ;;
      +) printf '  new            %s\n' "$rel" ;;
      -) printf '  install-only   %s (kept)\n' "$rel" ;;
    esac
  done
}

# Compare the repository against an existing installation and copy the newer
# repository files over, but only after listing what changes and, on a
# terminal, offering a diff for every file. Without differences nothing is
# copied. Without a terminal nothing is copied either: the differences are
# listed and the run continues with the deployed files, so an update always
# requires an explicit confirmation on a terminal.
sync_project_files() {
  local dest="$1" answer entry
  local repo_commit

  # Nothing to compare against yet: this is a fresh installation.
  if [[ ! -f "$dest/setup.sh" ]]; then
    install_project_files "$dest"
    write_installed_version "$dest"
    success "Installed the stack files in $dest."
    return 0
  fi

  collect_install_changes "$dest"

  if (( ${#INSTALL_CHANGES[@]} == 0 )); then
    info "The installation in $dest is up to date with the repository ($(repo_version_label)). Nothing to copy."
    # Record the revision for future comparisons if the file is missing.
    [[ -f "$(installed_version_file "$dest")" ]] || write_installed_version "$dest"
    return 0
  fi

  repo_commit="$(repo_git rev-parse HEAD)"
  read_installed_version "$dest"

  if [[ "$DEPLOYED_COMMIT" != "unknown" && "$DEPLOYED_COMMIT" == "$repo_commit" ]]; then
    warn "The deployed installation is at the same revision ($DEPLOYED_DESCRIBE), but some files differ (local edits?)."
  elif [[ "$DEPLOYED_COMMIT" != "unknown" ]] &&
    git -C "$ROOT_DIR" cat-file -e "${DEPLOYED_COMMIT}^{commit}" 2>/dev/null &&
    git -C "$ROOT_DIR" merge-base --is-ancestor "$DEPLOYED_COMMIT" HEAD 2>/dev/null; then
    info "The repository is newer than the deployed installation ($DEPLOYED_DESCRIBE -> $(repo_version_label))."
  else
    warn "Cannot tell whether the repository is newer than the deployed installation (no recorded revision). The files below differ."
  fi

  info "Files that would be copied to $dest:"
  print_install_changes

  if [[ ! -t 0 ]]; then
    warn "Stdin is not a terminal; skipping the update. Run ./setup.sh sync on a terminal to review and confirm."
    return 0
  fi

  answer=""
  read -r -p "Show a diff for each changed file first? [y/N]: " answer || true
  if [[ "$answer" =~ ^[Yy]$ ]]; then
    for entry in "${INSTALL_CHANGES[@]}"; do
      show_change_diff "$dest" "$entry"
      # Pause between files so output stays readable.
      read -r -p "Press Enter for the next file (Ctrl+C aborts)..." || true
    done
  fi

  answer=""
  read -r -p "Copy these files to $dest? [y/N]: " answer || true
  if [[ "$answer" =~ ^[Yy]$ ]]; then
    install_project_files "$dest"
    write_installed_version "$dest"
    success "Updated $dest from the repository ($(repo_version_label))."
  else
    warn "Keeping the deployed files; continuing with the existing installation in $dest."
  fi
  return 0
}

# The guided install copies the stack into /opt/<subdirectory> and re-runs
# itself from there. Running setup.sh from an existing /opt installation skips
# this step.
install_to_opt() {
  local subdir dest opt_root

  opt_root="$(cd "$INSTALL_PARENT_DIR" && pwd -P)"
  if [[ "$ROOT_DIR" == "$INSTALL_PARENT_DIR"/* || "$ROOT_DIR" == "$opt_root"/* ]]; then
    return 0
  fi

  subdir="$(prompt_install_subdir "$DEFAULT_INSTALL_SUBDIR")"
  dest="$INSTALL_PARENT_DIR/$subdir"

  mkdir -p "$dest"
  dest="$(cd "$dest" && pwd -P)"
  [[ "$dest" == "$INSTALL_PARENT_DIR"/* || "$dest" == "$opt_root"/* ]] ||
    fail "Installation path $dest is not under $INSTALL_PARENT_DIR/."

  # A missing .env at the destination means this is a new installation, not an
  # in-place upgrade. Remember it across the exec re-run below so the guided
  # setup can offer to create the first Matrix user.
  if [[ ! -f "$dest/.env" ]]; then
    export SETUP_FRESH_INSTALL=1
  fi

  info "Installing the Compose files in $dest..."
  # Compare with the existing installation first: nothing is copied when the
  # repository is not newer, and changes are confirmed interactively.
  sync_project_files "$dest"
  info "Continuing setup from $dest."

  exec "$dest/setup.sh" install
}

# Copy repository updates into an existing installation without running the
# guided setup. Useful to refresh /opt/<subdir> on demand.
sync_install() {
  local opt_root subdir dest

  opt_root="$(cd "$INSTALL_PARENT_DIR" && pwd -P)"
  if [[ "$ROOT_DIR" == "$INSTALL_PARENT_DIR"/* || "$ROOT_DIR" == "$opt_root"/* ]]; then
    info "Running from the installation directory; there is nothing to sync."
    return 0
  fi
  [[ -d "$INSTALL_PARENT_DIR" ]] || fail "$INSTALL_PARENT_DIR does not exist. Run ./setup.sh install first."

  subdir="$(prompt_install_subdir "$DEFAULT_INSTALL_SUBDIR")"
  dest="$INSTALL_PARENT_DIR/$subdir"
  [[ -d "$dest" ]] || fail "No installation found in $dest. Run ./setup.sh install first."
  dest="$(cd "$dest" && pwd -P)"
  [[ -f "$dest/setup.sh" ]] || fail "No existing installation found in $dest. Run ./setup.sh install first."

  sync_project_files "$dest"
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

# The docker compose command automatically loads docker-compose.override.yml. Keep that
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

# Check whether a full Matrix user ID exists in Synapse. Returns 0 when the
# user exists, 1 when it does not, and 2 when the check could not run (for
# example because the stack is stopped). Querying PostgreSQL avoids needing an
# admin access token or prompting for a password just to look the user up.
matrix_user_exists() {
  local mxid="${1:-}"
  local result

  is_valid_matrix_user_id "$mxid" || return 2
  bridge_stack_running || return 2

  result="$(compose exec -T postgres psql -U synapse -d synapse -tAc \
    "SELECT 1 FROM users WHERE name = '${mxid}' LIMIT 1" 2>/dev/null)" || return 2

  [[ "$result" == "1" ]]
}

# Add a user to BRIDGE_ADMIN_USERS, regenerate every enabled bridge config,
# and restart running bridge containers so the new permission takes effect.
grant_bridge_admin() {
  local mxid="$1"
  local name
  local enabled_bridges
  local admin
  local already_admin="false"

  enabled_bridges="$(bridge_enabled_names | tr '\n' ' ')"
  enabled_bridges="${enabled_bridges% }"
  [[ -n "$enabled_bridges" ]] ||
    fail "No bridges are enabled. Enable one with ./setup.sh bridge-enable <name> first."

  while IFS= read -r admin; do
    if [[ "$admin" == "$mxid" ]]; then
      already_admin="true"
      break
    fi
  done < <(bridge_admin_users)

  if [[ "$already_admin" == "true" ]]; then
    info "$mxid is already a bridge admin."
  else
    bridge_add_admin_user "$mxid"
  fi

  "$ROOT_DIR/scripts/bridges.sh" configure
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    if [[ "$(bridge_container_status "$name")" == "running" ]]; then
      compose restart "bridge-$name"
    fi
  done < <(bridge_enabled_names)

  success "Bridge admin permission is active for $mxid on: $enabled_bridges."
}

add_user() {
  load_env

  local admin_flag="--no-admin"
  local bridge_admin="false"
  local username=""
  local mxid=""
  local localpart=""
  local answer=""
  local enabled_bridges=""
  local user_exists="false"
  local user_status=0
  local -a register_args=()

  enabled_bridges="$(bridge_enabled_names | tr '\n' ' ')"
  enabled_bridges="${enabled_bridges% }"

  bridge_stack_running ||
    fail "The stack is not running. Run ./setup.sh up first."

  if [[ -t 0 ]]; then
    read -r -p "Username (localpart or full @user:${DOMAIN}): " username || true
    if [[ -n "$username" ]]; then
      if [[ "$username" == @*:* ]]; then
        mxid="$username"
        [[ "${mxid#*:}" == "$DOMAIN" ]] ||
          fail "The user must be on $DOMAIN."
        is_valid_matrix_user_id "$mxid" ||
          fail "Invalid Matrix user ID '$mxid'."
      else
        localpart="$username"
        mxid="@${localpart}:${DOMAIN}"
        is_valid_matrix_user_id "$mxid" ||
          fail "Invalid username '$username'."
      fi
      localpart="${mxid#@}"
      localpart="${localpart%%:*}"
    fi
  fi

  if [[ -n "$mxid" ]]; then
    if matrix_user_exists "$mxid"; then
      user_exists="true"
      info "User $mxid already exists; skipping registration."
    else
      user_status=$?
      if ((user_status == 2)); then
        fail "Could not check whether $mxid exists. Is the stack running?"
      fi
    fi
  fi

  if [[ -n "$mxid" && "$user_exists" != "true" ]]; then
    answer=""
    read -r -p "Create this user as a Synapse admin? [y/N]: " answer || true
    case "$answer" in
      [yY] | [yY][eE][sS]) admin_flag="--admin" ;;
    esac
  fi

  if [[ -n "$mxid" && -n "$enabled_bridges" ]]; then
    answer=""
    read -r -p "Make ${mxid} an admin for the enabled bridges (${enabled_bridges})? [y/N]: " answer || true
    case "$answer" in
      [yY] | [yY][eE][sS]) bridge_admin="true" ;;
    esac
  fi

  if [[ "$user_exists" != "true" ]]; then
    register_args=(-c /data/homeserver.yaml "$admin_flag")
    if [[ -n "$localpart" ]]; then
      register_args+=(-u "$localpart")
    fi
    register_args+=(http://localhost:8008)

    compose exec synapse register_new_matrix_user "${register_args[@]}"
  fi

  if [[ "$bridge_admin" == "true" ]]; then
    [[ -n "$mxid" ]] ||
      fail "Cannot grant bridge admin permission without a full user ID."
    grant_bridge_admin "$mxid"
  fi
}

# Grant bridge admin permission without creating or registering a user. This is
# useful for existing users, including ones created directly in Synapse.
add_bridge_admin() {
  load_env

  local input="${1:-}"
  local mxid=""
  local label="username"
  local user_status=0

  [[ -n "$(bridge_enabled_names)" ]] ||
    fail "No bridges are enabled. Enable one with ./setup.sh bridge-enable <name> first."

  if [[ -z "$input" ]]; then
    [[ -t 0 ]] ||
      fail "Usage: ./setup.sh add-bridge-admin <username|@user:${DOMAIN}>"
    read -r -p "Username to grant bridge admin (localpart or full @user:${DOMAIN}): " input || true
  fi
  [[ -n "$input" ]] || fail "A username is required."

  if [[ "$input" == @*:* ]]; then
    label="Matrix user ID"
  fi
  mxid="$(bridge_normalize_user_id "$input" "$DOMAIN")" ||
    fail "Invalid $label '$input' or it is not on $DOMAIN."

  bridge_stack_running ||
    fail "The stack is not running. Run ./setup.sh up first."

  matrix_user_exists "$mxid" || user_status=$?
  if ((user_status != 0)); then
    if ((user_status == 2)); then
      fail "Could not check whether $mxid exists. Is the stack running?"
    fi
    fail "User $mxid does not exist. Create it first with ./setup.sh adduser."
  fi

  grant_bridge_admin "$mxid"
}

install_stack() {
  require_command docker
  if ! docker compose version >/dev/null 2>&1; then
    fail "The docker compose command (v2) is required."
  fi

  # Fresh-install detection. SETUP_FRESH_INSTALL is set by install_to_opt when
  # the destination had no .env yet and survives the exec re-run from the
  # installed directory. Checking $ENV_FILE covers running directly from an
  # existing /opt directory where install_to_opt is skipped.
  local fresh_install="false"
  local answer=""
  if [[ "${SETUP_FRESH_INSTALL:-}" == "1" || ! -f "$ENV_FILE" ]]; then
    fresh_install="true"
  fi

  install_to_opt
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
    info "See docs/EXTERNAL_REVERSE_PROXY.md in the repository (or the project wiki) for the hostnames and internal ports."
  fi

  local enabled_bridges domain
  enabled_bridges="$(bridge_enabled_names | tr '\n' ' ')"
  enabled_bridges="${enabled_bridges% }"
  if [[ -n "$enabled_bridges" ]]; then
    domain="$(sed -n 's/^DOMAIN=//p' "$ENV_FILE" | tail -n 1 | tr -d '"'"'"'[:space:]')"
    success "Enabled bridges: $enabled_bridges"
    info "Open a private chat with @<bridge>bot:$domain and send 'login' (or 'help')."
    info "Run ./setup.sh bridges for status or ./setup.sh bridge-logs <name> for logs."
    bridge_warn_if_no_admins
  fi

  # Only on a new installation: offer to create the first Matrix user now.
  # Registration is disabled, so users are normally added with ./setup.sh adduser.
  if [[ "$fresh_install" == "true" && -t 0 ]]; then
    answer=""
    read -r -p "Create a Matrix user now? [y/N]: " answer || true
    case "$answer" in
      [yY] | [yY][eE][sS]) add_user ;;
    esac
  fi

  info "Stack files and .env are in $ROOT_DIR. Run maintenance commands from there, for example: $ROOT_DIR/setup.sh down"
}

cmd="${1:-install}"
case "$cmd" in
  init) init_env ;;
  install) install_stack ;;
  sync) sync_install ;;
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
  add-bridge-admin) add_bridge_admin "${2:-}" ;;
  bridges | bridge-status) require_env; "$ROOT_DIR/scripts/bridges.sh" status ;;
  bridge-enable) require_env; shift; "$ROOT_DIR/scripts/bridges.sh" enable "$@" ;;
  bridge-disable) require_env; shift; "$ROOT_DIR/scripts/bridges.sh" disable "$@" ;;
  bridge-logs) require_env; shift; "$ROOT_DIR/scripts/bridges.sh" logs "$@" ;;
  help-synapse) help_synapse ;;
  help|-h|--help) usage ;;
  *) echo "Unknown command: $cmd" >&2; usage; exit 1 ;;
esac
