#!/usr/bin/env bash
# WhatsApp bridge definitions. Sourced by scripts/bridges/common.sh.
# shellcheck disable=SC2034,SC2154

BRIDGE_TITLES[whatsapp]="WhatsApp"
BRIDGE_PORTS[whatsapp]=29318
BRIDGE_BOTS[whatsapp]=whatsappbot
BRIDGE_PREFIXES[whatsapp]='!wa'

bridge_network_whatsapp() {
  cat <<'YAML'
network:
    os_name: Mautrix-WhatsApp bridge
    browser_name: unknown
    displayname_template: '{{or .BusinessName .PushName .Phone .RedactedPhone "Unknown user"}} (WA)'
YAML
}

bridge_login_help_whatsapp() {
  cat <<EOF
WhatsApp login:
  1. Open a private chat with @whatsappbot:${DOMAIN} in Element.
  2. Send 'login qr' (or 'login phone' for a pairing code).
  3. On your phone, open WhatsApp > Linked devices > Link a device and scan
     the QR code or enter the pairing code.
EOF
}
