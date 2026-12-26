# Configuration Guide

## How Configuration Works

`.env.example` is the source of truth for the variable list, comments, and defaults. During installation it is copied to `.env` (mode `0600`) with deployment-specific values and generated secrets.

Two commands work with `.env`:

- `./setup.sh init` creates `.env` interactively and fills in deployment-specific values.
- `./setup.sh bootstrap` creates `.env` from `.env.example` if it is missing, fills in any missing secrets, and renders the runtime configuration into `config/generated/` and the bind-mounted paths used by the containers.

Edit `.env` or the templates under `config/templates/`, then run `./setup.sh bootstrap` (or `./setup.sh up`). Do not edit generated runtime files such as `synapse-data/homeserver.yaml`, `element/element-config.json`, `ketesa/ketesa-config.json`, or `bridges/<name>/config.yaml` directly: bootstrap overwrites them from the templates. `./setup.sh validate` checks `.env` and the generated files; `./setup.sh check` validates the Compose configuration.

## Basic Parameters

```dotenv
DOMAIN=example.com
SERVER_IP=
DEFAULT_TIMEZONE=UTC
```

- `DOMAIN` is the bare base domain (for example `example.com`; no scheme, path, port, or wildcard). It is used as the Matrix `server_name` and to build `matrix.DOMAIN`, `web.DOMAIN`, `admin.DOMAIN`, and `turn:matrix.DOMAIN`.
- `SERVER_IP` is the server's public IPv4 address. It is required only when `COTURN_ENABLED=true`, because it becomes `external-ip=` in `turnserver.conf`. When Coturn is disabled it is an optional hint for DNS records; `bootstrap` may auto-detect a local address for reference only.
- `DEFAULT_TIMEZONE` must be an IANA time zone name such as `Europe/Berlin` or `America/New_York`. Avoid POSIX offsets such as `GMT+2`: glibc and Docker interpret them with the opposite sign (`GMT+2` means UTC-2). The guided installer detects the host timezone as a prompt default.

## Optional Components

### Coturn (STUN/TURN)

```dotenv
COTURN_ENABLED=false
# Required when COTURN_ENABLED=true:
TURN_SHARED_SECRET=change-me
```

When `COTURN_ENABLED=true`, `bootstrap` renders `coturn/turnserver.conf` and adds the `turn_uris` block to `homeserver.yaml`. Coturn listens on `3478/tcp`, `3478/udp`, and relay ports `49160-49200/udp`. TLS is disabled in this stack (`no-tls`); see [Firewall](FIREWALL.md) and `config/templates/turnserver.conf.template` for details. `TURN_SHARED_SECRET` is only required and only rendered when Coturn is enabled.

### Nginx Proxy Manager (NPM)

```dotenv
NPM_ENABLED=false
NPM_DB_HOST=
NPM_DB_PORT=3306
NPM_DB_USER=npm
NPM_DB_NAME=npm
NPM_DB_PASSWORD=change-me
```

NPM requires an external MySQL/MariaDB database; no database container is bundled. When `NPM_ENABLED=true`, `NPM_DB_HOST` and `NPM_DB_PASSWORD` are required. Create the database and user (`NPM_DB_NAME`, `NPM_DB_USER`, `NPM_DB_PASSWORD`) on that database server before starting the stack. The database server can be remote, but it must be reachable from the `npm` container.

When `NPM_ENABLED=false`, `setup.sh` generates `docker-compose.override.yml` from `config/compose/external-proxy.override.yml`, publishing Element, Ketesa, and the well-known service on localhost. When NPM is enabled, that override is removed.

### Localhost Ports (NPM Disabled)

```dotenv
ELEMENT_PORT=8081
KETESA_PORT=8082
WELLKNOWN_PORT=8083
```

These ports are intended to be published on `127.0.0.1` when NPM is disabled so an external reverse proxy on the same server can reach Element, Ketesa, and the well-known files. The current `config/compose/external-proxy.override.yml` does not include an explicit `127.0.0.1:` prefix, so bind them to localhost in that file or restrict them with the firewall. Change the port numbers if they conflict with other services.

## Bridge Configurations

### Enable Flags and Credentials

```dotenv
BRIDGE_TELEGRAM_ENABLED=false
BRIDGE_WHATSAPP_ENABLED=false
BRIDGE_SIGNAL_ENABLED=false
BRIDGE_SLACK_ENABLED=false
BRIDGE_IRC_ENABLED=false

BRIDGE_TELEGRAM_API_ID=
BRIDGE_TELEGRAM_API_HASH=

BRIDGE_ADMIN_USERS=
```

- Each bridge is enabled independently. Enable or disable bridges with `./setup.sh bridge-enable <name>` and `./setup.sh bridge-disable <name>`, or by editing the flag and running `./setup.sh bootstrap`.
- Telegram is the only bridge that requires credentials before it can start: `BRIDGE_TELEGRAM_API_ID` (numeric) and `BRIDGE_TELEGRAM_API_HASH` from <https://my.telegram.org/apps>. WhatsApp, Signal, Slack, and IRC log in through their bridge bot after the container starts.
- `BRIDGE_ADMIN_USERS` is a space-separated list of full Matrix user IDs that receive the mautrix `admin` permission on every enabled bridge, for example:

  ```dotenv
  BRIDGE_ADMIN_USERS='@alice:example.com @bob:example.com'
  ```

  This is separate from the Synapse admin flag. `./setup.sh adduser` appends a new user when you answer yes to the bridge-admin prompt; `./setup.sh add-bridge-admin <user>` promotes an existing user. After editing the list manually, run `./setup.sh bootstrap` and restart the enabled bridges.

### Bridge Behavior

```dotenv
BRIDGE_DOUBLEPUPPET_ENABLED=false
BRIDGE_E2BE_ENABLED=true
```

- `BRIDGE_DOUBLEPUPPET_ENABLED` (default `false`): when `true` and at least one bridge is enabled, bootstrap creates a shared `doublepuppet` appservice so bridges can join new portal rooms with users' real Matrix accounts immediately. When `false`, new portal rooms appear as normal invites you accept manually.
- `BRIDGE_E2BE_ENABLED` (default `true`): enables end-to-bridge encryption for the mautrix bridges. Bridges work in encrypted rooms while unencrypted rooms keep working; new portal rooms are still created unencrypted, and enabling encryption in a room makes the bridge follow. Bootstrap also adds the Synapse experimental features (`msc3202_transaction_extensions` and `msc2409_to_device_messages_enabled`) required by appservice-mode encryption.

### Generated Tokens and Pickle Keys

```dotenv
# Shared double-puppeting appservice (only when BRIDGE_DOUBLEPUPPET_ENABLED=true)
BRIDGE_DOUBLEPUPPET_AS_TOKEN=change-me
BRIDGE_DOUBLEPUPPET_HS_TOKEN=change-me

# Per-bridge appservice tokens (generated for enabled bridges)
BRIDGE_TELEGRAM_AS_TOKEN=change-me
BRIDGE_TELEGRAM_HS_TOKEN=change-me
BRIDGE_WHATSAPP_AS_TOKEN=change-me
BRIDGE_WHATSAPP_HS_TOKEN=change-me
BRIDGE_SIGNAL_AS_TOKEN=change-me
BRIDGE_SIGNAL_HS_TOKEN=change-me
BRIDGE_SLACK_AS_TOKEN=change-me
BRIDGE_SLACK_HS_TOKEN=change-me
BRIDGE_IRC_AS_TOKEN=change-me
BRIDGE_IRC_HS_TOKEN=change-me

# Pickle keys for bridge encryption (generated for enabled bridges)
BRIDGE_TELEGRAM_PICKLE_KEY=change-me
BRIDGE_WHATSAPP_PICKLE_KEY=change-me
BRIDGE_SIGNAL_PICKLE_KEY=change-me
BRIDGE_SLACK_PICKLE_KEY=change-me
BRIDGE_IRC_PICKLE_KEY=change-me
```

- Appservice tokens and pickle keys are generated by `init`/`bootstrap` only for enabled bridges (and the double-puppeting tokens only when at least one bridge is enabled and `BRIDGE_DOUBLEPUPPET_ENABLED=true`). Leave `change-me` in place for disabled bridges, or preserve values when restoring an existing deployment.
- Treat all `*_AS_TOKEN` and `*_HS_TOKEN` values as secrets: they grant appservice access to Synapse.
- The pickle key encrypts the bridge's stored Megolm encryption keys. Do not lose or rotate it: changing it makes the affected bridge unable to decrypt previously stored sessions. Back up `.env` together with the bridge data.

## Secrets

```dotenv
POSTGRES_PASSWORD=change-me
NPM_DB_PASSWORD=change-me
TURN_SHARED_SECRET=change-me
SYNAPSE_MACAROON_SECRET=change-me
SYNAPSE_FORM_SECRET=change-me
SYNAPSE_REGISTRATION_SECRET=change-me
```

`change-me` values are replaced with random secrets by `./setup.sh init` or `./setup.sh bootstrap` (using `openssl rand` with a `/dev/urandom` fallback). `.env` is written with mode `0600`. `TURN_SHARED_SECRET` is only required and generated when `COTURN_ENABLED=true`. Keep `.env` secret and back it up: it holds the database and Synapse signing secrets.

## Docker Image Versions

```dotenv
SYNAPSE_VERSION=latest
POSTGRES_VERSION=19
ELEMENT_VERSION=latest
NPM_VERSION=latest
COTURN_VERSION=latest
KETESA_VERSION=latest
NGINX_VERSION=alpine
BRIDGE_TELEGRAM_VERSION=latest
BRIDGE_WHATSAPP_VERSION=latest
BRIDGE_SIGNAL_VERSION=latest
BRIDGE_SLACK_VERSION=latest
BRIDGE_IRC_VERSION=latest
```

`latest` is convenient for setup, but pin the versions you have tested after the first successful deployment. `POSTGRES_VERSION` is pinned to major version `19` because PostgreSQL data directories are not compatible across major versions; changing the tag alone will not upgrade existing data. Use the [PostgreSQL major upgrade (18 to 19)](POSTGRESQL_UPGRADE.md) procedure for major upgrades, and update images deliberately (pull new images, then run `./setup.sh up`).

## Required vs. Optional Variables

| Variable | Required when |
| --- | --- |
| `DOMAIN` | Always (not `example.com`) |
| `POSTGRES_PASSWORD`, `SYNAPSE_MACAROON_SECRET`, `SYNAPSE_FORM_SECRET`, `SYNAPSE_REGISTRATION_SECRET` | Always |
| `SERVER_IP`, `TURN_SHARED_SECRET` | `COTURN_ENABLED=true` |
| `NPM_DB_HOST`, `NPM_DB_PASSWORD` | `NPM_ENABLED=true` |
| `BRIDGE_TELEGRAM_API_ID`, `BRIDGE_TELEGRAM_API_HASH` | `BRIDGE_TELEGRAM_ENABLED=true` |
| `BRIDGE_<NAME>_AS_TOKEN`, `BRIDGE_<NAME>_HS_TOKEN`, `BRIDGE_<NAME>_PICKLE_KEY` | `BRIDGE_<NAME>_ENABLED=true` (bootstrap generates them) |
| `BRIDGE_DOUBLEPUPPET_AS_TOKEN`, `BRIDGE_DOUBLEPUPPET_HS_TOKEN` | At least one bridge enabled and `BRIDGE_DOUBLEPUPPET_ENABLED=true` (bootstrap generates them) |
