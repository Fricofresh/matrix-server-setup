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

# --- bridge name validation -------------------------------------------------
assert_ok "accepts a known bridge" bridge_validate_name telegram
assert_fail "rejects an unknown bridge" bridge_validate_name nope
assert_fail "rejects an empty bridge name" bridge_validate_name ""

if ((failures > 0)); then
  printf '\n%d test(s) failed.\n' "$failures" >&2
  exit 1
fi

printf '\nAll tests passed.\n'
