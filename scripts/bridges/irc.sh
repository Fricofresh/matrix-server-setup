#!/usr/bin/env bash
# IRC bridge definitions. Sourced by scripts/bridges/common.sh.
# shellcheck disable=SC2034,SC2154

BRIDGE_TITLES[irc]="IRC"
BRIDGE_PORTS[irc]=29343
BRIDGE_BOTS[irc]=ircbot
BRIDGE_PREFIXES[irc]='!irc'

bridge_network_irc() {
  cat <<'YAML'
network:
    networks:
        libera:
            displayname: Libera.Chat
            external_url: https://libera.chat
            address: irc.libera.chat:6697
            tls: true
            ctcp: false
        oftc:
            displayname: OFTC
            external_url: https://oftc.net
            address: irc.oftc.net:6697
            tls: true
            ctcp: false
    identd:
        address: :1113
        strict_remote: false
YAML
}

bridge_login_help_irc() {
  cat <<EOF
IRC login:
  1. Open a private chat with @ircbot:${DOMAIN} in Element.
  2. Send 'login', then enter the network name (libera or oftc), your nick,
     and optional NickServ credentials as 'username:password' (or just ':').
  3. Add other networks to the 'networks:' map in
     bridges/irc/config.yaml and restart the bridge if needed.
EOF
}
