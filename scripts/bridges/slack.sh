#!/usr/bin/env bash
# Slack bridge definitions. Sourced by scripts/bridges/common.sh.
# shellcheck disable=SC2034,SC2154

BRIDGE_TITLES[slack]="Slack"
BRIDGE_PORTS[slack]=29335
BRIDGE_BOTS[slack]=slackbot
BRIDGE_PREFIXES[slack]='!slack'

bridge_network_slack() {
  cat <<'YAML'
network:
    displayname_template: '{{or .Profile.DisplayName .Profile.RealName .Name}}{{if .IsBot}} (bot){{end}}'
    channel_name_template: '{{if and .IsChannel (not .IsPrivate)}}#{{end}}{{.Name}}{{if .IsNoteToSelf}} (you){{end}}'
    team_name_template: "{{ .Name }}"
YAML
}

bridge_login_help_slack() {
  cat <<EOF
Slack login:
  Token login:
  1. Open a private chat with @slackbot:${DOMAIN} in Element.
  2. In the Slack web app, find the token (xoxc-...) and the 'd' cookie
     (xoxd-...) in your browser's developer tools.
  3. Send 'login token <xoxc-token> <xoxd-cookie>' to the bot.

  App login (for relay mode):
  1. Create a Slack app from the manifest in the mautrix-slack repository.
  2. Install it in your workspace and collect the xapp- and xoxb- tokens.
  3. Send 'login app' to the bot and provide the tokens when asked.
EOF
}
