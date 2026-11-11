#!/usr/bin/env bash
# Signal bridge definitions. Sourced by scripts/bridges/common.sh.
# shellcheck disable=SC2034,SC2154

BRIDGE_TITLES[signal]="Signal"
BRIDGE_PORTS[signal]=29328
BRIDGE_BOTS[signal]=signalbot
BRIDGE_PREFIXES[signal]='!signal'

bridge_network_signal() {
  cat <<'YAML'
network:
    displayname_template: '{{or .ProfileName .PhoneNumber .Username "Unknown user"}}'
    device_name: mautrix-signal
YAML
}

bridge_login_help_signal() {
  cat <<EOF
Signal login:
  1. Open a private chat with @signalbot:${DOMAIN} in Element.
  2. Send 'login' to the bot.
  3. In the Signal app, open Settings > Linked devices > Link new device and
     scan the QR code the bot sends.
EOF
}
