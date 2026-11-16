# Matrix Bridges

The stack can run five [mautrix](https://docs.mau.fi/bridges/) bridges. They are disabled by default and are enabled independently through Docker Compose profiles.

| Bridge | Profile | Internal port | Bridge bot |
| --- | --- | --- | --- |
| Telegram | `bridge-telegram` | 29317 | `@telegrambot:DOMAIN` |
| WhatsApp | `bridge-whatsapp` | 29318 | `@whatsappbot:DOMAIN` |
| Signal | `bridge-signal` | 29328 | `@signalbot:DOMAIN` |
| Slack | `bridge-slack` | 29335 | `@slackbot:DOMAIN` |
| IRC | `bridge-irc` | 29343 | `@ircbot:DOMAIN` |

Manage them with:

```bash
./setup.sh bridges                  # status of every bridge and its container
./setup.sh bridge-enable telegram   # enable, configure, and start one bridge
./setup.sh bridge-disable telegram  # stop it and remove it from Synapse (data is kept)
./setup.sh bridge-logs telegram     # tail its logs
./setup.sh bridge-enable whatsapp
```

`bridge-enable` generates missing appservice tokens, regenerates the bridge config and registration, starts the container, and restarts Synapse when the stack is already running. `bridge-disable` removes the bridge from Synapse's `app_service_config_files`, restarts Synapse, and removes the container. The contents of `bridges/<name>/` (including the SQLite database and login session) are preserved, so re-enabling a bridge does not require logging in again. If the stack is stopped, run `./setup.sh up` afterwards; the enabled profiles are added automatically.

## Generated and runtime files

- `config/generated/bridges/<name>/config.yaml` and `registration.yaml` — source configuration
- `config/generated/bridges/doublepuppet-registration.yaml` — shared automatic double-puppeting appservice
- `bridges/<name>/config.yaml` and `registration.yaml` — bind-mounted into the bridge at `/data`
- `bridges/<name>/mautrix-<name>.db` — per-bridge SQLite database (created on first start)
- `synapse-data/bridges/<name>-registration.yaml` — appservice registration read by Synapse
- `synapse-data/bridges/doublepuppet-registration.yaml` — shared double-puppeting registration read by Synapse

The bridge config uses SQLite (`sqlite3-fk-wal`) so no extra PostgreSQL database is needed. Bridge containers have no published ports: they connect outbound to the remote network and Synapse reaches them by container name on the internal `matrix` network.

Automatic double puppeting is enabled through a shared, non-exclusive `doublepuppet` appservice. It lets messages sent from Matrix use the user's real Matrix account instead of a ghost, and is safe to share across all bridges on this homeserver. If you ever rotate `BRIDGE_DOUBLEPUPPET_AS_TOKEN`, run `./setup.sh bootstrap` and restart Synapse.

Bridge configs are rendered from a shared template. See [Custom configuration](https://github.com/Fricofresh/matrix-server-setup#custom-configuration) before editing `bridges/<name>/config.yaml`, because bootstrap overwrites it.

## Bridge admins

The generated bridge config gives every local user the mautrix `user` permission and remote users only `relay`. To give one or more local users the `admin` permission on every enabled bridge, list their full Matrix user IDs in `BRIDGE_ADMIN_USERS`:

```dotenv
BRIDGE_ADMIN_USERS='@alice:example.com @bob:example.com'
```

Then run `./setup.sh bootstrap` and restart the enabled bridge containers, or run `./setup.sh bridge-enable <name>` for each bridge. `./setup.sh adduser` adds the new user automatically when you answer yes to the bridge-admin prompt. To promote a user that already exists, run:

```bash
./setup.sh add-bridge-admin @alice:example.com
```

The command accepts a localpart (`alice`) or a full user ID, verifies that the user exists in Synapse, then updates `BRIDGE_ADMIN_USERS`, regenerates the bridge configs, and restarts any running bridges. The bridge `admin` permission lets the user run bridge management commands; it is separate from the Synapse admin flag. `./setup.sh bridges` prints a warning when bridges are enabled but no bridge admins are configured.

## Logging in

Open a private chat with the bridge bot in Element (or any Matrix client) and follow its instructions:

- **Telegram**: send `login qr` and scan the QR code under Telegram → Settings → Devices, or send `login phone +<number>`.
- **WhatsApp**: send `login qr` (or `login phone` for a pairing code), then link the device in WhatsApp → Linked devices.
- **Signal**: send `login`, then scan the QR code from Signal → Settings → Linked devices.
- **Slack**: send `login token <xoxc-token> <xoxd-cookie>`, or `login app` for a Slack app/bot login.
- **IRC**: send `login`, then enter `libera` or `oftc`, your nick, and optional `username:password` for SASL.

Telegram requires the API ID and API hash from <https://my.telegram.org/apps>. Telegram sometimes flags new accounts that use third-party clients; preferring an established account reduces that risk. WhatsApp and Signal require a phone that can link a new device. See the [mautrix documentation](https://docs.mau.fi/bridges/) for bridge-specific limitations.
