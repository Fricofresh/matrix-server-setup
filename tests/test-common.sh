#!/usr/bin/env bash
# Lightweight self-tests for the shared shell helpers in
# scripts/bridges/common.sh. Run: tests/test-common.sh
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Keep the helpers away from the real .env.
export ENV_FILE="$TMP_DIR/.env"
printf "DOMAIN='example.com'\nBRIDGE_TELEGRAM_ENABLED='true'\nBRIDGE_IRC_ENABLED='false'\n" >"$ENV_FILE"
chmod 600 "$ENV_FILE"

# shellcheck source=scripts/bridges/common.sh
source "$ROOT_DIR/scripts/bridges/common.sh"

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }

# Run the command in a subshell so helpers that call bridge_die (exit 1)
# cannot terminate the test run.
assert_ok() {
  local desc="$1"
  shift
  if ("$@") >/dev/null 2>&1; then pass "$desc"; else fail "$desc"; fi
}

assert_fail() {
  local desc="$1"
  shift
  if ("$@") >/dev/null 2>&1; then fail "$desc"; else pass "$desc"; fi
}

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    pass "$desc"
  else
    fail "$desc (expected '$expected', got '$actual')"
  fi
}

# --- is_valid_domain --------------------------------------------------------
for domain in example.com matrix.example.com sub-domain.example.co.uk; do
  assert_ok "accepts domain '$domain'" is_valid_domain "$domain"
done

for domain in \
  "" \
  example \
  https://example.com \
  example.com/path \
  example.com:443 \
  example..com \
  .example.com \
  example.com. \
  "*.example.com" \
  "exa mple.com" \
  "-example.com" \
  "example-.com"; do
  assert_fail "rejects domain '$domain'" is_valid_domain "$domain"
done

# --- is_valid_install_subdir ------------------------------------------------
for subdir in matrix matrix-server-setup matrix/server team/matrix; do
  assert_ok "accepts install subdirectory '$subdir'" is_valid_install_subdir "$subdir"
done

for subdir in \
  "" \
  "/opt/matrix" \
  "matrix/" \
  "." \
  ".." \
  "../matrix" \
  "matrix/../other" \
  "matrix/./server" \
  "matrix//server" \
  "mat rix" \
  "matrix:server"; do
  assert_fail "rejects install subdirectory '$subdir'" is_valid_install_subdir "$subdir"
done

# --- set_env_value ----------------------------------------------------------
set_env_value DOMAIN "new.example.org"
assert_eq "updates an existing key" "new.example.org" \
  "$(sed -n "s/^DOMAIN='\(.*\)'$/\1/p" "$ENV_FILE")"

set_env_value NEW_KEY "value with spaces"
assert_eq "appends a missing key" "value with spaces" \
  "$(sed -n "s/^NEW_KEY='\(.*\)'$/\1/p" "$ENV_FILE")"

assert_eq "keeps .env mode 600" "600" "$(stat -c '%a' "$ENV_FILE")"
assert_fail "rejects values with single quotes" set_env_value BAD "a'b"

# --- bridge flags / names ---------------------------------------------------
assert_ok "reads an enabled flag from .env" bridge_flag_enabled BRIDGE_TELEGRAM_ENABLED
assert_fail "reads a disabled flag from .env" bridge_flag_enabled BRIDGE_IRC_ENABLED
assert_fail "treats an unset flag as disabled" bridge_flag_enabled BRIDGE_UNKNOWN_ENABLED

assert_eq "lists only enabled bridges" "telegram" "$(bridge_enabled_names)"

# --- automatic double puppeting ---------------------------------------------
assert_fail "double puppeting is disabled by default" bridge_doublepuppet_enabled

BRIDGE_DOUBLEPUPPET_ENABLED=true
assert_ok "enables double puppeting with the flag" bridge_doublepuppet_enabled
assert_fail "dies without a token when enabled" bridge_render_doublepuppet_config

assert_eq "renders the double_puppet section when enabled" \
  '# Allow users on this homeserver to use automatic double puppeting. This uses
# a separate, non-exclusive appservice registration shared by all bridges, so
# the bridge can act as the user'"'"'s real Matrix account.
double_puppet:
    secrets:
        "example.com": "as_token:secret-token"' \
  "$(DOMAIN='example.com' BRIDGE_DOUBLEPUPPET_AS_TOKEN=secret-token bridge_render_doublepuppet_config)"

BRIDGE_DOUBLEPUPPET_ENABLED=false
assert_eq "renders a comment when double puppeting is disabled" \
  '# Automatic double puppeting is disabled (BRIDGE_DOUBLEPUPPET_ENABLED=false).
# New portal rooms show up as normal invites that you accept manually.' \
  "$(bridge_render_doublepuppet_config)"

# --- bridge admins ----------------------------------------------------------
assert_eq "warns when bridges are enabled without admins" \
  "Warning: No bridge admins configured. Run ./setup.sh adduser for a new user, or ./setup.sh add-bridge-admin <user> to promote an existing user." \
  "$(BRIDGE_ADMIN_USERS='' bridge_warn_if_no_admins 2>&1)"

assert_ok "accepts a bridge admin user ID" is_valid_matrix_user_id '@alice:example.com'
for mxid in "" "alice" "@alice" "@:example.com" "@alice:" "@al ice:example.com" "@alice:example..com" '@alice":example.com' "@alice\\:example.com"; do
  assert_fail "rejects bridge admin user ID '$mxid'" is_valid_matrix_user_id "$mxid"
done

BRIDGE_ADMIN_USERS='@alice:example.com @bob:example.com'
export BRIDGE_ADMIN_USERS
assert_eq "does not warn when bridge admins exist" "" "$(bridge_warn_if_no_admins 2>&1)"
assert_eq "lists bridge admins" "@alice:example.com
@bob:example.com" "$(bridge_admin_users)"
assert_eq "renders bridge admin permissions" '        "@alice:example.com": admin
        "@bob:example.com": admin' "$(bridge_render_admin_permissions)"

bridge_add_admin_user '@carol:example.com'
assert_eq "appends a bridge admin to .env" \
  "BRIDGE_ADMIN_USERS='@alice:example.com @bob:example.com @carol:example.com'" \
  "$(grep '^BRIDGE_ADMIN_USERS=' "$ENV_FILE")"

bridge_add_admin_user '@alice:example.com'
assert_eq "does not duplicate an existing bridge admin" \
  "BRIDGE_ADMIN_USERS='@alice:example.com @bob:example.com @carol:example.com'" \
  "$(grep '^BRIDGE_ADMIN_USERS=' "$ENV_FILE")"

assert_fail "rejects an invalid bridge admin" bridge_add_admin_user "not-a-user"

# --- bridge_normalize_user_id -----------------------------------------------
assert_eq "expands a localpart to a full user ID" "@alice:example.com" \
  "$(bridge_normalize_user_id alice example.com)"
assert_eq "keeps a full user ID on the local domain" "@alice:example.com" \
  "$(bridge_normalize_user_id '@alice:example.com' example.com)"
assert_fail "rejects a user ID on another domain" \
  bridge_normalize_user_id '@alice:other.example' example.com
assert_fail "rejects an invalid localpart" \
  bridge_normalize_user_id 'bad user' example.com
assert_fail "rejects an empty localpart" \
  bridge_normalize_user_id '' example.com

BRIDGE_ADMIN_USERS='@alice:example.com not-a-user'
export BRIDGE_ADMIN_USERS
assert_eq "ignores invalid bridge admins when rendering" \
  '        "@alice:example.com": admin' \
  "$(bridge_render_admin_permissions 2>/dev/null)"

# --- bridge name validation -------------------------------------------------
assert_ok "accepts a known bridge" bridge_validate_name telegram
assert_fail "rejects an unknown bridge" bridge_validate_name nope
assert_fail "rejects an empty bridge name" bridge_validate_name ""

if ((failures > 0)); then
  printf '\n%d test(s) failed.\n' "$failures" >&2
  exit 1
fi

printf '\nAll tests passed.\n'
