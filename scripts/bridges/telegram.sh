#!/usr/bin/env bash
# Telegram bridge definitions. Sourced by scripts/bridges/common.sh.
# shellcheck disable=SC2034,SC2154

BRIDGE_TITLES[telegram]="Telegram"
BRIDGE_PORTS[telegram]=29317
BRIDGE_BOTS[telegram]=telegrambot
BRIDGE_PREFIXES[telegram]='!tg'

bridge_network_telegram() {
  cat <<YAML
network:
    api_id: ${BRIDGE_TELEGRAM_API_ID}
    api_hash: "${BRIDGE_TELEGRAM_API_HASH}"
    displayname_template: '{{or .FullName .Username "Unknown user"}} (TG)'
    device_info:
        device_model: mautrix-telegram
        app_version: auto
        lang_code: en
        system_lang_code: en
YAML
}

bridge_login_help_telegram() {
  cat <<EOF
Telegram login:
  1. Open a private chat with @telegrambot:${DOMAIN} in Element.
  2. Send 'login qr' and scan the QR code in Telegram > Settings > Devices,
     or send 'login phone +<number>' to receive a login code.
  3. Send the code (and your 2FA password, if prompted) to the bot.
EOF
}
