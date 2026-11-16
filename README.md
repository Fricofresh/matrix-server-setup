# Matrix Server Setup

A self-hosted Matrix stack built with Docker Compose: Synapse, PostgreSQL, Element Web, optional Coturn, Ketesa (the successor to Synapse Admin), optional Matrix bridges, and optional Nginx Proxy Manager. NPM requires an external MySQL/MariaDB database; if you already run another reverse proxy, leave NPM disabled and point that proxy at the Matrix services.

The repository also includes a guided first-run installer. It asks for the base domain, public server IP, timezone, whether to enable Coturn, whether to enable NPM, and which optional bridges to enable, generates strong random passwords (and a TURN secret when Coturn is enabled) locally, renders the service configuration, validates it, and starts Docker Compose.

Detailed deployment guides for DNS, reverse proxies, bridges, migration, backups, and troubleshooting live in the [wiki](https://github.com/Fricofresh/matrix-server-setup/wiki).

## Guided installation

```bash
chmod +x setup.sh
./setup.sh
```

The installer will:

1. Check Docker and Docker Compose v2.
2. Prompt for any missing deployment values, including the base domain.
3. Ask whether to enable Coturn. The default is **No**, so you must explicitly answer `y` to include it.
4. Ask whether to enable Nginx Proxy Manager. The default is **No**. If you enable it, the installer asks for the host of an external MySQL/MariaDB database, because NPM does not bundle one.
5. Ask whether to enable each optional bridge (Telegram, WhatsApp, Signal, Slack, IRC). The default is **No** for every bridge. If Telegram is enabled, the installer also asks for a Telegram API ID and API hash from <https://my.telegram.org/apps>.
6. Generate PostgreSQL, NPM database, bridge appservice tokens, and (if enabled) TURN secrets using `openssl rand` (with `/dev/urandom` fallback).
7. Write a permission-protected `.env` file (`0600`).
8. Generate Synapse, Element, Ketesa, well-known, (if enabled) Coturn, and (if enabled) bridge configuration.
9. Validate the environment and Compose file.
10. Start the stack.

Coturn is disabled unless `COTURN_ENABLED=true` in `.env`, NPM is disabled unless `NPM_ENABLED=true`, and each bridge is disabled unless its `BRIDGE_<NAME>_ENABLED` variable is `true`. Coturn and NPM changes are applied with `./setup.sh up`; use `./setup.sh down` first when disabling either one. Bridges can be enabled or disabled at any time without stopping the stack with `./setup.sh bridge-enable <name>` and `./setup.sh bridge-disable <name>`.

`DEFAULT_TIMEZONE` must be an IANA time zone name such as `Europe/Berlin` or `America/New_York`. The installer detects the host's time zone and uses it as the prompt default, but it always asks before writing the value. Avoid POSIX offset strings such as `GMT+2`: glibc and Docker interpret them with the opposite sign (`GMT+2` means UTC-2).

To only create the environment file:

```bash
./setup.sh init
```

To rerun individual steps:

```bash
./setup.sh bootstrap
./setup.sh validate
./setup.sh check
./setup.sh up
```

The script does not create automated backups. Protect `.env` and the bind-mounted data directories yourself (see [Backups](https://github.com/Fricofresh/matrix-server-setup/wiki/Backups)).

## Overview

This repository replaces the older "edit Docker volumes by hand" workflow with a repeatable deployment model:

- Synapse runs as a dedicated service with a generated, version-controlled config
- PostgreSQL stores Matrix data
- Element Web provides the web client
- Coturn (optional) handles STUN/TURN for voice and video
- Nginx Proxy Manager (optional) handles TLS and reverse proxying; it uses an external MySQL/MariaDB database
- Ketesa provides a browser-based admin UI
- mautrix bridges (optional) connect Telegram, WhatsApp, Signal, Slack, and IRC to Matrix
- A small static service serves the federation `/.well-known` files

## Architecture

```text
Internet
  ├── 80/443 -> Nginx Proxy Manager (optional)
  │   ├── DOMAIN             -> well-known:80        (/.well-known/matrix/*)
  │   ├── matrix.DOMAIN      -> synapse:8008
  │   ├── web.DOMAIN         -> element:80
  │   └── admin.DOMAIN       -> ketesa:8080
  │
  └── 3478 TCP/UDP + UDP 49160-49200 -> Coturn (optional)

Docker network (no inbound ports):
  bridge-telegram / bridge-whatsapp / bridge-signal / bridge-slack / bridge-irc
    ├── outbound connections to the remote network
    └── appservice callback from synapse:8008
```

With `NPM_ENABLED=false` (the default), put your own reverse proxy in place of Nginx Proxy Manager. See [Using an external reverse proxy](#using-an-external-reverse-proxy).

The homeserver is `matrix.DOMAIN`, while the Matrix `server_name` is `DOMAIN`. Federation discovery uses the well-known files served at `https://DOMAIN/.well-known/matrix/server` and `https://DOMAIN/.well-known/matrix/client`.

## Requirements

- Docker Engine
- Docker Compose v2.20 or newer (`docker compose`; `include` support is required)
- A public VPS/server with ports 80 and 443 open
- If Coturn is enabled: ports 3478 (TCP/UDP) and 49160-49200/UDP open
- If NPM is enabled: an external MySQL/MariaDB database (NPM has no SQLite mode)
- If Telegram is enabled: an API ID and API hash from <https://my.telegram.org/apps>
- For bridges: outbound HTTPS access from the containers to the remote networks. No additional inbound ports are needed.
- A valid domain with the [DNS records](https://github.com/Fricofresh/matrix-server-setup/wiki/DNS-Records) configured
- Standard Linux utilities (`awk`, `base64`, `dd`, `od`) and optionally `openssl` for secret generation
- Optional: `jq` or `python3` for extra JSON/YAML validation
- Root access (the scripts use `sudo`; the deploying user does not need to be in the `docker` group)

## Compose file layout

The stack is split across several Compose files so the optional services are easy to find and maintain:

| File | Contents | Loaded by |
| --- | --- | --- |
| `docker-compose.yml` | Core stack: PostgreSQL, Synapse, Ketesa, Element, and the well-known service | Always |
| `compose-files/docker-compose.npm.yml` | Nginx Proxy Manager (`npm` profile) | `include` in `docker-compose.yml` |
| `compose-files/docker-compose.coturn.yml` | STUN/TURN relay (`coturn` profile) | `include` in `docker-compose.yml` |
| `compose-files/docker-compose.<bridge>.yml` | One mautrix bridge per file (`bridge-<name>` profiles) | `include` in `docker-compose.yml` |
| `docker-compose.override.yml` | Generated external-proxy port mappings (created when NPM is disabled) | Docker Compose auto-loads override files |
| `config/compose/external-proxy.override.yml` | Source template for the generated override | `setup.sh` |

`docker-compose.yml` imports the optional files with Compose's `include` directive, so plain `docker compose ...` commands still see the full model. Compose resolves relative paths inside an included file against that file's directory, so bind mounts in `compose-files/` use `../` to reach the project root. Optional services use profiles and only start when their profile is active:

```bash
docker compose --profile npm up -d
docker compose --profile coturn up -d
docker compose --profile bridge-telegram up -d
```

`./setup.sh up` enables the profiles automatically based on `.env` (`NPM_ENABLED`, `COTURN_ENABLED`, and `BRIDGE_<NAME>_ENABLED`). Edit the core stack in `docker-compose.yml` and an optional service in its dedicated file.

## DNS records

Create the DNS records before running the installer. `DOMAIN`, `matrix.DOMAIN`, `web.DOMAIN`, and `admin.DOMAIN` must all resolve to the server, because NPM issues TLS certificates over HTTP-01. Add IPv6 records and the optional `_matrix-fed._tcp` SRV record only when you need them.

See [DNS Records](https://github.com/Fricofresh/matrix-server-setup/wiki/DNS-Records) for the record table, an example zone file, Cloudflare notes, and verification commands.

## Quick start

1. Clone the repository.
2. Optionally copy `.env.example` to `.env` and set `DOMAIN`, `SERVER_IP`, `NPM_ENABLED`, and any `BRIDGE_<NAME>_ENABLED` values (bootstrap creates `.env` automatically if it is missing). `SERVER_IP` is only required when Coturn is enabled; otherwise it is an optional hint for the DNS A records. If you enable NPM, also set `NPM_DB_HOST` and the database credentials. If you enable Telegram, set `BRIDGE_TELEGRAM_API_ID` and `BRIDGE_TELEGRAM_API_HASH`.
3. Run the guided setup:

```bash
git clone https://github.com/Fricofresh/matrix-server-setup.git
cd matrix-server-setup
./setup.sh
```

Or run the steps individually:

```bash
./setup.sh bootstrap
# edit .env if needed, then:
./setup.sh up
```

`bootstrap` prompts for missing values and generates random secrets. It renders the configuration into `config/generated/` and copies it to the runtime paths that are bind-mounted into the containers (`synapse-data/`, `element/`, `ketesa/`, `nginx/`, `coturn/` when enabled, and `bridges/<name>/` for enabled bridges). It also generates the Synapse signing key on first run and preserves it afterwards. `up` runs `bootstrap`, validates the result, and starts the stack.

## Commands

```bash
./setup.sh install         # guided setup, generate config, validate, and start
./setup.sh init            # create .env interactively with random secrets
./setup.sh bootstrap       # generate .env, config/generated/*, and runtime copies
./setup.sh validate        # validate env vars and generated config
./setup.sh check           # validate the Compose configuration
./setup.sh up              # bootstrap + validate + start
./setup.sh down            # stop the stack
./setup.sh logs            # tail logs from all services
./setup.sh ps              # show container status
./setup.sh shell-synapse   # shell in the Synapse container
./setup.sh shell-npm       # shell in the Nginx Proxy Manager container (NPM must be enabled)
./setup.sh adduser         # create a Matrix user (asks about Synapse and bridge admin)
./setup.sh add-bridge-admin USER  # grant an existing user bridge admin permission
./setup.sh bridges         # show bridge status and management commands
./setup.sh bridge-enable NAME   # enable, configure, and start a bridge
./setup.sh bridge-disable NAME  # disable a bridge and remove its container (data is kept)
./setup.sh bridge-logs NAME     # tail a bridge container's logs
./setup.sh help            # show this help text
./setup.sh help-synapse    # show Synapse command help
```

Bridge names are `telegram`, `whatsapp`, `signal`, `slack`, and `irc`.

## Environment variables

`./setup.sh init` copies `.env.example` to `.env` and then replaces the deployment-specific values, so `.env.example` is the single source of truth for the variable list, comments, and defaults. `change-me` secret values are replaced with random secrets by `init` or `bootstrap`. `.env` is written with mode `600`. `TURN_SHARED_SECRET` is only required and only rendered into the configuration when `COTURN_ENABLED=true`; the guided setup asks before enabling Coturn and defaults to No.

Each bridge has a `BRIDGE_<NAME>_ENABLED` flag. When it is `true`, `bootstrap` generates the two appservice tokens (`BRIDGE_<NAME>_AS_TOKEN` and `BRIDGE_<NAME>_HS_TOKEN`) if they are missing or still set to `change-me`, renders `config/generated/bridges/<name>/config.yaml` and `registration.yaml`, and adds the registration to Synapse. Telegram additionally requires `BRIDGE_TELEGRAM_API_ID` (numeric) and `BRIDGE_TELEGRAM_API_HASH`; the guided setup asks for them when Telegram is enabled. The other bridges only need their enabled flag.

When at least one bridge is enabled, bootstrap also creates a shared `doublepuppet` appservice registration and generates `BRIDGE_DOUBLEPUPPET_AS_TOKEN`/`BRIDGE_DOUBLEPUPPET_HS_TOKEN`. This is what lets bridges send messages as users' real Matrix accounts (automatic double puppeting). The double-puppeting appservice uses a non-exclusive user namespace and an explicit null URL, so Synapse never pushes events to it.

When `NPM_ENABLED=true`, `NPM_DB_HOST` is required. Create the database and user (`NPM_DB_NAME`, `NPM_DB_USER`, `NPM_DB_PASSWORD`) on that server before starting the stack. The database server does not need to be on the Docker host, but it must be reachable from the `npm` container.

When `NPM_ENABLED=false`, `setup.sh` generates `docker-compose.override.yml` from `config/compose/external-proxy.override.yml`. That override publishes Element, Ketesa, and the well-known service on `127.0.0.1` using `ELEMENT_PORT`, `KETESA_PORT`, and `WELLKNOWN_PORT`. Docker Compose loads `docker-compose.override.yml` automatically, so plain `docker compose up` works. When NPM is enabled, `setup.sh` removes the override.

`DEFAULT_TIMEZONE` must be an IANA time zone name such as `Europe/Berlin` or `America/New_York`. The guided installer detects the host's time zone and uses it as the prompt default, but it always asks before writing the value. Avoid POSIX offset strings such as `GMT+2`: glibc and Docker interpret them with the opposite sign (`GMT+2` means UTC-2).

## Custom configuration

Deployment values (domain, feature flags, secrets, image versions) live in `.env`. `.env.example` is the source of truth for the variable list, comments, and defaults; `./setup.sh init` copies it to `.env` and fills in the deployment-specific values, and `bootstrap` fills in any missing secrets. Pin the image versions in `.env` after the first successful deployment: `latest` is convenient for setup, but a major PostgreSQL upgrade can make an existing data directory incompatible.

### How configuration files are generated

Every service config is rendered from a template in `config/templates/`, written to `config/generated/`, and copied to the runtime path that is bind-mounted into the container. `./setup.sh bootstrap` re-renders all managed files and overwrites the generated and runtime copies, so change the template and not the generated or runtime copy.

| Template | Generated file | Runtime path (mounted into the container) |
| --- | --- | --- |
| `config/templates/homeserver.yaml.template` | `config/generated/homeserver.yaml` | `synapse-data/homeserver.yaml` |
| `config/templates/log.config.template` | `config/generated/log.config` | `synapse-data/log.config` |
| `config/templates/element-config.json.template` | `config/generated/element-config.json` | `element/element-config.json` |
| `config/templates/ketesa-config.json.template` | `config/generated/ketesa-config.json` | `ketesa/ketesa-config.json` |
| `config/templates/well-known-server.json.template` | `config/generated/well-known/matrix/server` | `nginx/well-known/matrix/server` |
| `config/templates/well-known-client.json.template` | `config/generated/well-known/matrix/client` | `nginx/well-known/matrix/client` |
| `config/templates/turnserver.conf.template` (Coturn only) | `config/generated/turnserver.conf` | `coturn/turnserver.conf` |
| `config/templates/bridge-config.yaml.template` | `config/generated/bridges/<name>/config.yaml` | `bridges/<name>/config.yaml` |
| `config/templates/bridge-registration.yaml.template` | `config/generated/bridges/<name>/registration.yaml` | `bridges/<name>/registration.yaml` and `synapse-data/bridges/<name>-registration.yaml` |

Not everything is generated. `config/nginx/well-known.conf` is mounted directly and can be edited in place, and `config/compose/external-proxy.override.yml` is copied to `docker-compose.override.yml` whenever NPM is disabled.

### Making custom changes

1. Edit the template in `config/templates/` (or `config/nginx/well-known.conf` for the well-known server block).
2. Run `sudo ./setup.sh bootstrap` to re-render and reinstall the configuration.
3. Run `./setup.sh validate` to check the result, then restart the affected service, for example `sudo docker compose restart synapse`. `./setup.sh up` does all of it and restarts the stack.

Keep the managed markers in `config/templates/homeserver.yaml.template`: `# BEGIN COTURN` / `# END COTURN` is removed when Coturn is disabled, and `# BEGIN BRIDGES` / `# END BRIDGES` is rewritten whenever bridges are enabled or disabled. Add custom settings outside those blocks.

The templates rendered by bootstrap may only use these placeholders: `${DOMAIN}`, `${POSTGRES_PASSWORD}`, `${TURN_SHARED_SECRET}`, `${SYNAPSE_MACAROON_SECRET}`, `${SYNAPSE_FORM_SECRET}`, and `${SYNAPSE_REGISTRATION_SECRET}`, plus `${SERVER_IP}` when Coturn is enabled. Bootstrap aborts on any other placeholder. To use a new variable, add it to `.env.example` and `.env`, then add it to `RENDER_KEYS` in `scripts/bootstrap.sh`; bootstrap then also requires it to be set. Bridge templates are rendered separately by `scripts/bridges/common.sh` and use the `BRIDGE_*` placeholders.

Some runtime state is never overwritten and should not be edited as configuration:

- `synapse-data/signing.key` — the server identity, generated once
- `synapse-data/media_store/` — uploaded media
- `bridges/<name>/mautrix-<name>.db` — bridge database and login session

Bridge configs are rendered for all enabled bridges from one shared template, so a custom change applies to every bridge; there is no per-bridge template override. Registration files contain the appservice tokens that Synapse also loads, so leave them generated unless you also update Synapse. To run a hand-written bridge config instead, disable the bridge with `./setup.sh bridge-disable <name>` so bootstrap stops rendering it; the data directory in `bridges/<name>/` is kept.

## Nginx Proxy Manager configuration

This section applies when `NPM_ENABLED=true`. Create one proxy host per hostname (`DOMAIN` → `well-known:80`, `matrix.DOMAIN` → `synapse:8008`, `web.DOMAIN` → `element:80`, `admin.DOMAIN` → `ketesa:8080`), enable **Websockets Support** for Synapse, and add `client_max_body_size 0;` to its Advanced settings.

See [Nginx Proxy Manager](https://github.com/Fricofresh/matrix-server-setup/wiki/Nginx-Proxy-Manager) for the proxy host table, the upload setting, and how to enable the admin UI safely.

## Using an external reverse proxy

Set `NPM_ENABLED=false` (the default) when another reverse proxy already owns ports 80 and 443 on the server. `setup.sh` then generates `docker-compose.override.yml`, which publishes Element, Ketesa, and the well-known service on `127.0.0.1`; Synapse stays on `127.0.0.1:8008`.

See [External Reverse Proxy](https://github.com/Fricofresh/matrix-server-setup/wiki/External-Reverse-Proxy) for the host → port table, the configurable `ELEMENT_PORT`/`KETESA_PORT`/`WELLKNOWN_PORT` values, container-to-container routing, and header requirements.

## Services

Each generated config is rendered from a template in `config/templates/` and copied to the path below on every bootstrap. See [Custom configuration](#custom-configuration) before editing a runtime file.

### Synapse

- Public homeserver URL: `https://matrix.DOMAIN`
- Internal address: `http://synapse:8008`
- Config: `synapse-data/homeserver.yaml` (rendered from `config/templates/homeserver.yaml.template`, owned by UID 991, mode `600`)
- Signing key: `synapse-data/signing.key` (owned by UID 991, mode `600`; preserved across runs)
- Registration is disabled. Create users with `./setup.sh adduser`.

### Element Web

- Client URL: `https://web.DOMAIN`
- Config: `element/element-config.json` (rendered from `config/templates/element-config.json.template`)

### Ketesa

- Admin URL: `https://admin.DOMAIN`
- Config: `ketesa/ketesa-config.json` (rendered from `config/templates/ketesa-config.json.template`; restricts the UI to `https://matrix.DOMAIN`)

### Coturn (optional)

Coturn is disabled by default. Enable it with `COTURN_ENABLED=true` in `.env` and run `./setup.sh up`; when disabling it again, run `./setup.sh down` first. Without Coturn, Synapse has no TURN configuration and clients rely on direct connections or other relays.

- STUN/TURN: `3478` TCP and UDP
- Relay port range: `49160-49200/UDP`
- TLS is disabled in this stack (`no-tls`) because no certificate is mounted. DTLS is opt-in in Coturn 4.18 and later. If you need `turns:`, mount a certificate/key into Coturn, remove `no-tls`, and re-add the `turns:` URIs in `config/templates/homeserver.yaml.template`.
- The telnet CLI and multicast peers are disabled; relay to loopback peers is disabled by default.

### Nginx Proxy Manager (optional)

- Disabled by default; enable with `NPM_ENABLED=true` and a reachable `NPM_DB_HOST`
- Uses an external MySQL/MariaDB database; the stack does not run a database container for NPM
- HTTP/HTTPS: `80` and `443`
- Admin UI: disabled by default (see [Nginx Proxy Manager](https://github.com/Fricofresh/matrix-server-setup/wiki/Nginx-Proxy-Manager))
- Domains and SSL are configured through NPM

### Matrix bridges (optional)

The stack can run five [mautrix](https://docs.mau.fi/bridges/) bridges. They are disabled by default and are enabled independently through Docker Compose profiles:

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

`bridge-enable` generates missing appservice tokens, regenerates the bridge config and registration, starts the container, and restarts Synapse when the stack is already running. `bridge-disable` removes the bridge from Synapse's `app_service_config_files` and removes the container, but keeps `bridges/<name>/` (including the SQLite database and login session), so re-enabling a bridge does not require logging in again. If the stack is stopped, run `./setup.sh up` afterwards; the enabled profiles are added automatically.

See [Matrix Bridges](https://github.com/Fricofresh/matrix-server-setup/wiki/Matrix-Bridges) for the generated file layout, automatic double puppeting, bridge admin management, and the login steps for each bridge.

## Create an initial admin user

After the stack is running:

```bash
./setup.sh adduser
```

The command asks for a username and password, whether the user should be a Synapse admin, and, when at least one bridge is enabled, whether the user should also be a bridge admin. Bridge admin permission is stored in `BRIDGE_ADMIN_USERS` in `.env` and applied to every enabled bridge. It uses Synapse's native `register_new_matrix_user` tool and the `registration_shared_secret` from the generated config.

If the user already exists, `adduser` detects it, skips registration and the Synapse-admin prompt, and only applies the requested bridge admin permission. You can also promote an existing user directly:

```bash
./setup.sh add-bridge-admin alice
```

## Federation

The generated well-known files are served by the `well-known` service. Create the `DOMAIN` proxy host (in NPM or your external reverse proxy), then verify:

```bash
curl https://DOMAIN/.well-known/matrix/server
curl https://DOMAIN/.well-known/matrix/client
```

Federation discovery can also use the SRV record described in [DNS Records](https://github.com/Fricofresh/matrix-server-setup/wiki/DNS-Records) instead of the `/.well-known/matrix/server` file:

```text
_matrix-fed._tcp.DOMAIN. 3600 IN SRV 10 0 443 matrix.DOMAIN.
_matrix._tcp.DOMAIN.     3600 IN SRV 10 0 443 matrix.DOMAIN.   ; legacy name
```

The well-known files must stay available regardless, because clients use `https://DOMAIN/.well-known/matrix/client` to locate the homeserver.

## Firewall

Allow `80/tcp` and `443/tcp`. If Coturn is enabled, also allow `3478/tcp`, `3478/udp`, and `49160-49200/udp`. The NPM admin port `81` should never be exposed to the internet, and bridges need only outbound HTTPS access.

See [Firewall](https://github.com/Fricofresh/matrix-server-setup/wiki/Firewall) for the complete rule list.

## Backups

Back up the PostgreSQL database, `.env`, and the bind-mounted data directories. The Synapse signing key is the server identity and must be kept.

See [Backups](https://github.com/Fricofresh/matrix-server-setup/wiki/Backups) for the dump command, the full list of paths, file ownership, and restore notes.

## Database migration (optional, extra tool)

`scripts/pg_insert_migrate.sh` moves an existing PostgreSQL-based Synapse/bridge installation onto this stack. It is not needed for a fresh install, upgrades, or normal backups, and `setup.sh` never calls it.

See [Database Migration](https://github.com/Fricofresh/matrix-server-setup/wiki/Database-Migration) for the export and import steps, `DB_MAP` usage, and limitations.

## Troubleshooting

See [Troubleshooting](https://github.com/Fricofresh/matrix-server-setup/wiki/Troubleshooting) for bridge startup problems, missing bridge registration files, lost login sessions, and the PostgreSQL collation error.

## Useful Docker commands

```bash
docker compose up -d
docker compose logs -f synapse
docker compose logs -f npm
docker compose ps
docker compose down
docker compose down -v   # removes anonymous/named volumes, not the bind-mounted data directories
```

The scripts run `docker compose` as root (via `sudo`), so prefix commands with `sudo` if you run them by hand.

## Security checklist

- Use a real domain and valid DNS entries
- Keep the NPM admin UI disabled or restricted to trusted IPs
- Keep NPM disabled if another reverse proxy already handles TLS
- Use strong random secrets in `.env` (generated by bootstrap)
- `.env` and secret-bearing config files are mode `600`
- Registration is disabled; create users explicitly
- Do not expose Synapse directly without the reverse proxy
- Treat `BRIDGE_*_AS_TOKEN`/`BRIDGE_*_HS_TOKEN` and `BRIDGE_DOUBLEPUPPET_*` in `.env` as secrets; they grant appservice access
- Enable only the bridges you need; each bridge stores a live remote-account session in `bridges/`
- Keep Docker and images up to date
- Back up the database, `.env`, the bind-mounted data directories, and `bridges/` regularly

## Notes

The project uses a single bash entrypoint (`./setup.sh`) instead of a Makefile. This keeps setup and maintenance simple and shell-native.

Longer deployment guides are kept in [`wiki/`](wiki) and published to the [GitHub wiki](https://github.com/Fricofresh/matrix-server-setup/wiki) with `scripts/publish-wiki.sh`.

## License

This project is provided as-is for self-hosted Matrix deployments.
