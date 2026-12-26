# Matrix Bridges

## Overview

The stack supports five [mautrix](https://docs.mau.fi/bridges/) bridges to connect Matrix with external messaging services. They are disabled by default and enabled independently through Compose profiles. Each bridge stores its configuration and SQLite database under `bridges/<name>/`; no extra PostgreSQL database is needed, and bridge containers publish no ports. They connect outbound to the remote network, and Synapse reaches them by container name on the internal `matrix` network.

## Supported Bridges

| Bridge | Profile | Internal port | Bridge bot | Credentials / login |
| --- | --- | --- | --- | --- |
| Telegram | `bridge-telegram` | 29317 | `@telegrambot:DOMAIN` | `BRIDGE_TELEGRAM_API_ID` and `BRIDGE_TELEGRAM_API_HASH` in `.env`, then log in through the bot |
| WhatsApp | `bridge-whatsapp` | 29318 | `@whatsappbot:DOMAIN` | Log in through the bot with QR or pairing code |
| Signal | `bridge-signal` | 29328 | `@signalbot:DOMAIN` | Log in through the bot and link a device (QR) |
| Slack | `bridge-slack` | 29335 | `@slackbot:DOMAIN` | Log in through the bot with a token or Slack app |
| IRC | `bridge-irc` | 29343 | `@ircbot:DOMAIN` | Log in through the bot with network, nick, and optional NickServ credentials |

Telegram is the only bridge that needs credentials in `.env` before starting (from <https://my.telegram.org/apps>). WhatsApp, Signal, Slack, and IRC require no environment credentials; you authenticate after the bridge is running. The default IRC configuration includes Libera.Chat and OFTC.

## Bridge Configuration

Each bridge requires:

1. Its `BRIDGE_<NAME>_ENABLED` flag set to `true` (the easiest way is `./setup.sh bridge-enable <name>`).
2. Any bridge-specific credentials (Telegram API ID and hash only).
3. Optionally, Matrix user IDs listed in `BRIDGE_ADMIN_USERS` for bridge admin permissions.
4. A successful login through the bridge bot after the container starts.

`./setup.sh bridge-enable <name>` sets the enable flag, generates missing appservice tokens and the encryption pickle key, renders the bridge config and appservice registration, starts the bridge container, and restarts Synapse when the stack is running. `./setup.sh bridge-disable <name>` disables the bridge in Synapse, restarts Synapse, and removes the container; `bridges/<name>/` (including the SQLite database and login session) is preserved. Re-enabling the bridge does not require logging in again.

Generated and runtime files:

- `config/generated/bridges/<name>/config.yaml` and `registration.yaml` — source configuration rendered from templates
- `config/generated/bridges/doublepuppet-registration.yaml` — shared double-puppeting appservice (only when `BRIDGE_DOUBLEPUPPET_ENABLED=true` and a bridge is enabled)
- `bridges/<name>/config.yaml` and `registration.yaml` — bind-mounted into the bridge at `/data`
- `bridges/<name>/mautrix-<name>.db` — per-bridge SQLite database (created on first start)
- `synapse-data/bridges/<name>-registration.yaml` — appservice registration read by Synapse
- `synapse-data/bridges/doublepuppet-registration.yaml` — shared double-puppeting registration read by Synapse (only when enabled)

Do not edit `bridges/<name>/config.yaml` directly: `./setup.sh bootstrap` and `./setup.sh bridge-enable` re-render it from the templates and `.env`. Change `.env` and run `./setup.sh bootstrap` (or restart/re-enable the bridge) instead.

## Bridge Management Commands

```bash
# Show bridge status, container state, and ports
./setup.sh bridges

# Enable (and start) a specific bridge
./setup.sh bridge-enable telegram

# Disable a specific bridge (data in bridges/<name> is kept)
./setup.sh bridge-disable whatsapp

# Follow a bridge container's logs
./setup.sh bridge-logs telegram

# Grant bridge admin permission to an existing Matrix user
./setup.sh add-bridge-admin <user>
```

`./setup.sh bridges` is also available as `./setup.sh bridge-status`. Bridge names are `telegram`, `whatsapp`, `signal`, `slack`, and `irc`. If the stack is stopped when you enable a bridge, it is started on the next `./setup.sh up`.

## Bridge Admin Permissions

The generated bridge config gives every local user the mautrix `user` permission and remote users only `relay`. To give one or more local users the mautrix `admin` permission on every enabled bridge, list their full Matrix user IDs in `BRIDGE_ADMIN_USERS` in `.env`:

```dotenv
BRIDGE_ADMIN_USERS='@alice:example.com @bob:example.com'
```

Then run `./setup.sh bootstrap` and restart the enabled bridge containers (or run `./setup.sh bridge-enable <name>` for each bridge).

- `./setup.sh adduser` adds the new user when you answer yes to the bridge-admin prompt.
- `./setup.sh add-bridge-admin <user>` promotes an existing user: it accepts a localpart (`alice`) or a full user ID (`@alice:example.com`), verifies the user exists in Synapse, updates `BRIDGE_ADMIN_USERS`, regenerates the bridge configs, and restarts running bridges.
- There is no `remove-bridge-admin` command. To remove a user, delete their ID from `BRIDGE_ADMIN_USERS` in `.env`, run `./setup.sh bootstrap`, and restart the enabled bridges.

Bridge admin permission is separate from the Synapse admin flag. `./setup.sh bridges` prints a warning when bridges are enabled but no bridge admins are configured.

## Logging In

Open a private chat with the bridge bot in Element (or any Matrix client) and follow its instructions:

- **Telegram:** send `login qr` and scan the QR code under Telegram → Settings → Devices, or send `login phone +<number>` to receive a login code.
- **WhatsApp:** send `login qr` (or `login phone` for a pairing code), then link the device in WhatsApp → Linked devices.
- **Signal:** send `login`, then scan the QR code from Signal → Settings → Linked devices.
- **Slack:** send `login token <xoxc-token> <xoxd-cookie>`, or `login app` for a Slack app/bot login.
- **IRC:** send `login`, then enter the network (`libera` or `oftc`), your nick, and optional NickServ credentials as `username:password` (or just `:`).

Telegram sometimes flags new accounts that use third-party clients; preferring an established account reduces that risk. WhatsApp and Signal require a phone that can link a new device. See the [mautrix documentation](https://docs.mau.fi/bridges/) for bridge-specific limitations.

## Security Considerations

End-to-bridge encryption is controlled by `BRIDGE_E2BE_ENABLED` (default `true`). Both encrypted and unencrypted rooms work at the same time: the bridge follows encryption when you enable it in a room, and new portal rooms are still created unencrypted. Bootstrap generates a random pickle key per enabled bridge (`BRIDGE_<NAME>_PICKLE_KEY`); it decrypts the bridge's stored encryption state, so never rotate or lose it.

Automatic double puppeting is controlled by `BRIDGE_DOUBLEPUPPET_ENABLED` (default `false`). When enabled, a shared, non-exclusive `doublepuppet` appservice lets bridges act as users' real Matrix accounts and join new portal rooms immediately. When disabled, new portal rooms appear as normal invites you accept manually. If you rotate `BRIDGE_DOUBLEPUPPET_AS_TOKEN`, run `./setup.sh bootstrap` and restart Synapse.

The bridges use appservice-mode encryption (`/sync-less`), because Synapse 1.141+ no longer allows appservice-logged-in devices to call `/sync`. Bootstrap adds `msc3202_transaction_extensions` and `msc2409_to_device_messages_enabled` to `homeserver.yaml` and sets `org.matrix.msc3202: true` in each bridge registration; do not remove these.

For more details, see [docs/CONFIGURATION.md](CONFIGURATION.md) and the [Matrix Bridges wiki page](https://github.com/Fricofresh/matrix-server-setup/wiki/Matrix-Bridges).
