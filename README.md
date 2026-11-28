# Matrix Server Setup

A self-hosted Matrix stack built with Docker Compose: Synapse, PostgreSQL, Element Web, optional Coturn, Ketesa (the successor to Synapse Admin), optional Matrix bridges, and optional Nginx Proxy Manager. NPM requires an external MySQL/MariaDB database; if you already run another reverse proxy, leave NPM disabled and point that proxy at the Matrix services.

The repository also includes a guided first-run installer. It asks where below `/opt/` to install the stack, then asks for the base domain, public server IP, timezone, whether to enable Coturn, whether to enable NPM, and which optional bridges to enable, generates strong random passwords (and a TURN secret when Coturn is enabled) locally, renders the service configuration, validates it, and starts Docker Compose.

## Guided installation

```bash
chmod +x setup.sh
./setup.sh
```

The installer will:

1. Ask for the installation subdirectory below `/opt/`. The default is `matrix-server`, so the stack is installed in `/opt/matrix-server`. The Compose files, scripts, and configuration templates are copied there; an existing `.env` and runtime data are preserved when the target is already an installation.
2. Check Docker and Docker Compose v2.
3. Prompt for any missing deployment values, including the base domain.
4. Ask whether to enable Coturn. The default is **No**, so you must explicitly answer `y` to include it.
5. Ask whether to enable Nginx Proxy Manager. The default is **No**. If you enable it, the installer asks for the host of an external MySQL/MariaDB database, because NPM does not bundle one.
6. Ask whether to enable each optional bridge (Telegram, WhatsApp, Signal, Slack, IRC). The default is **No** for every bridge. If Telegram is enabled, the installer also asks for a Telegram API ID and API hash from <https://my.telegram.org/apps>.
7. Generate PostgreSQL, NPM database, bridge appservice tokens, and (if enabled) TURN secrets using `openssl rand` (with `/dev/urandom` fallback).
8. Write a permission-protected `.env` file (`0600`).
9. Generate Synapse, Element, Ketesa, well-known, (if enabled) Coturn, and (if enabled) bridge configuration.
10. Validate the environment and Compose file.
11. Start the stack.

After the install, the stack lives in the chosen `/opt/` directory. Run maintenance commands from there, for example `/opt/matrix-server/setup.sh down`. The repository clone is only needed to bootstrap the installation; re-running `./setup.sh install` from the clone updates the files in the existing install directory while keeping `.env` and runtime data.

Coturn is disabled unless `COTURN_ENABLED=true` in `.env`, NPM is disabled unless `NPM_ENABLED=true`, and each bridge is disabled unless its `BRIDGE_<NAME>_ENABLED` variable is `true`. Coturn and NPM changes are applied with `./setup.sh up`; use `./setup.sh down` first when disabling either one. Bridges can be enabled or disabled at any time without stopping the stack with `./setup.sh bridge-enable <name>` and `./setup.sh bridge-disable <name>`.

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

The script does not create automated backups. Protect `.env` and the bind-mounted data directories yourself (see [Backups](#backups)).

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
- A valid domain with the [DNS records](#dns-records) configured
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

`docker-compose.yml` imports the optional files with Compose's `include` directive, so plain `docker compose ...` commands still see the full model. Compose resolves relative paths inside an included file against that file's directory, so bind mounts in `compose-files/` use `../` to reach the install directory. Optional services use profiles and only start when their profile is active:

```bash
docker compose --profile npm up -d
docker compose --profile coturn up -d
docker compose --profile bridge-telegram up -d
```

`./setup.sh up` enables the profiles automatically based on `.env` (`NPM_ENABLED`, `COTURN_ENABLED`, and `BRIDGE_<NAME>_ENABLED`). Edit the core stack in `docker-compose.yml` and an optional service in its dedicated file.

## DNS records

Create the DNS records before running the installer. Replace `DOMAIN` with your base domain (for example `example.com`) and `SERVER_IP` with the public IPv4 address of the server. All hostnames point at the same server; the reverse proxy routes each one to the correct container based on the `Host` header.

| Type | Name | Value | Required | Purpose |
| --- | --- | --- | --- | --- |
| `A` | `DOMAIN` | `SERVER_IP` | Yes | Federation discovery files at `/.well-known/matrix/*` |
| `A` | `matrix.DOMAIN` | `SERVER_IP` | Yes | Synapse client/federation API (port 443); also TURN (port 3478) when Coturn is enabled |
| `A` | `web.DOMAIN` | `SERVER_IP` | Yes | Element Web |
| `A` | `admin.DOMAIN` | `SERVER_IP` | Yes | Ketesa admin UI |
| `AAAA` | same names as above | Public IPv6 address | Only if the server has IPv6 | IPv6 clients, if NPM and Docker are configured for IPv6 |
| `SRV` | `_matrix-fed._tcp.DOMAIN` | `10 0 443 matrix.DOMAIN.` | Optional | Federation discovery without `/.well-known` |

Example zone file (TTL `3600`):

```bind
; Replace SERVER_IP with the public IPv4 address of your server.
$ORIGIN example.com.
@                     IN A     SERVER_IP
matrix                IN A     SERVER_IP
web                   IN A     SERVER_IP
admin                 IN A     SERVER_IP

; Optional: federation discovery without the well-known file.
_matrix-fed._tcp      IN SRV   10 0 443 matrix.example.com.
; Older homeservers may still query the legacy record name.
_matrix._tcp          IN SRV   10 0 443 matrix.example.com.
```

Notes:

- **No separate `turn.DOMAIN` record is needed.** When Coturn is enabled, it uses `matrix.DOMAIN` with `realm=matrix.DOMAIN` and advertises `turn:matrix.DOMAIN:3478` in the generated Synapse config.
- **TLS certificates depend on DNS.** If you use Nginx Proxy Manager, it issues certificates over HTTP-01, so all four names must resolve to the server and ports 80/443 must be reachable before you request a certificate. With an external reverse proxy, obtain the certificates there instead.
- **Keep the records public.** The well-known files and Synapse must be reachable from the internet for federation. If you use Cloudflare, use "DNS only" (grey cloud) for `DOMAIN` and `matrix.DOMAIN`; the proxy mode can interfere with federation, WebSockets, and TURN.
- **The SRV record only covers federation.** Element and other clients still look up `https://DOMAIN/.well-known/matrix/client`, so keep the `DOMAIN` proxy host and well-known service running even when you use SRV delegation.
- **A wildcard record (`*.DOMAIN`) is optional.** It can replace the three subdomain `A` records, but certificates still have to be requested for each hostname (or a wildcard certificate issued via DNS-01).
- **Reverse DNS (PTR) is not required** for this stack.

Verify the records before deployment:

```bash
dig +short DOMAIN
dig +short matrix.DOMAIN
dig +short web.DOMAIN
dig +short admin.DOMAIN
dig +short _matrix-fed._tcp.DOMAIN SRV   # only if you created the SRV record
```

## Quick start

1. Clone the repository.
2. Optionally copy `.env.example` to `.env` and set `DOMAIN`, `SERVER_IP`, `NPM_ENABLED`, and any `BRIDGE_<NAME>_ENABLED` values (bootstrap creates `.env` automatically if it is missing). `SERVER_IP` is only required when Coturn is enabled; otherwise it is an optional hint for the DNS A records. If you enable NPM, also set `NPM_DB_HOST` and the database credentials. If you enable Telegram, set `BRIDGE_TELEGRAM_API_ID` and `BRIDGE_TELEGRAM_API_HASH`.
3. Run the guided setup. It asks for the installation subdirectory under `/opt/` (default `/opt/matrix-server`), copies the stack there, and continues from that directory:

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

The guided install runs these commands from the directory below `/opt/` that you choose. Use the `setup.sh` in that directory for all later maintenance commands, for example `cd /opt/matrix-server` first.

On a new installation (no existing `.env`), the guided setup offers to create the first Matrix user after the stack starts. This is optional; you can skip it and run `./setup.sh adduser` later.

## Commands

Run the commands from the installed directory (for example `cd /opt/matrix-server`):

```bash
./setup.sh install         # guided setup; installs below /opt/, generates config, validates, and starts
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

The main variables are defined in `.env`:

```dotenv
DOMAIN=example.com
# Only required when COTURN_ENABLED=true (expanded into external-ip= in
# turnserver.conf); otherwise an optional hint for the DNS A records.
SERVER_IP=your-server-ip
DEFAULT_TIMEZONE=UTC
COTURN_ENABLED=false

# NPM is optional and disabled by default. It requires an external
# MySQL/MariaDB database; no database container is bundled.
NPM_ENABLED=false
NPM_DB_HOST=
NPM_DB_PORT=3306
NPM_DB_USER=npm
NPM_DB_NAME=npm

# Optional bridges. Enable or disable them with ./setup.sh bridge-enable/disable.
BRIDGE_TELEGRAM_ENABLED=false
BRIDGE_WHATSAPP_ENABLED=false
BRIDGE_SIGNAL_ENABLED=false
BRIDGE_SLACK_ENABLED=false
BRIDGE_IRC_ENABLED=false
# Required when BRIDGE_TELEGRAM_ENABLED=true.
BRIDGE_TELEGRAM_API_ID=
BRIDGE_TELEGRAM_API_HASH=
# End-to-bridge encryption. When true, the bridges work in encrypted Matrix
# rooms and unencrypted rooms keep working. A pickle key is generated for each
# enabled bridge; it decrypts the bridge's stored encryption keys.
BRIDGE_E2BE_ENABLED=true
# Optional space-separated Matrix user IDs that get admin permission on every
# enabled bridge (for example '@alice:example.com @bob:example.com').
BRIDGE_ADMIN_USERS=
# Shared automatic double-puppeting appservice, generated when any bridge is
# enabled and BRIDGE_DOUBLEPUPPET_ENABLED=true. The per-bridge appservice
# tokens are generated for enabled bridges.
BRIDGE_DOUBLEPUPPET_ENABLED=false
BRIDGE_DOUBLEPUPPET_AS_TOKEN=change-me
BRIDGE_DOUBLEPUPPET_HS_TOKEN=change-me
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
# Generated per enabled bridge together with the appservice tokens.
BRIDGE_TELEGRAM_PICKLE_KEY=change-me
BRIDGE_WHATSAPP_PICKLE_KEY=change-me
BRIDGE_SIGNAL_PICKLE_KEY=change-me
BRIDGE_SLACK_PICKLE_KEY=change-me
BRIDGE_IRC_PICKLE_KEY=change-me

# Localhost ports used when NPM is disabled.
ELEMENT_PORT=8081
KETESA_PORT=8082
WELLKNOWN_PORT=8083

POSTGRES_PASSWORD=change-me
NPM_DB_PASSWORD=change-me
# Only used when COTURN_ENABLED=true.
TURN_SHARED_SECRET=change-me
SYNAPSE_MACAROON_SECRET=change-me
SYNAPSE_FORM_SECRET=change-me
SYNAPSE_REGISTRATION_SECRET=change-me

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

`./setup.sh init` copies `.env.example` to `.env` and then replaces the deployment-specific values, so `.env.example` is the single source of truth for the variable list, comments, and defaults. `change-me` secret values are replaced with random secrets by `init` or `bootstrap`. `.env` is written with mode `600`. `TURN_SHARED_SECRET` is only required and only rendered into the configuration when `COTURN_ENABLED=true`; the guided setup asks before enabling Coturn and defaults to No.

Each bridge has a `BRIDGE_<NAME>_ENABLED` flag. When it is `true`, `bootstrap` generates the two appservice tokens (`BRIDGE_<NAME>_AS_TOKEN` and `BRIDGE_<NAME>_HS_TOKEN`) and the end-to-bridge encryption pickle key (`BRIDGE_<NAME>_PICKLE_KEY`) if they are missing or still set to `change-me`, renders `config/generated/bridges/<name>/config.yaml` and `registration.yaml`, and adds the registration to Synapse. Telegram additionally requires `BRIDGE_TELEGRAM_API_ID` (numeric) and `BRIDGE_TELEGRAM_API_HASH`; the guided setup asks for them when Telegram is enabled. The other bridges only need their enabled flag.

When at least one bridge is enabled and `BRIDGE_DOUBLEPUPPET_ENABLED=true`, bootstrap also creates a shared `doublepuppet` appservice registration and generates `BRIDGE_DOUBLEPUPPET_AS_TOKEN`/`BRIDGE_DOUBLEPUPPET_HS_TOKEN`. This is what lets bridges act as users' real Matrix accounts (automatic double puppeting): new portal rooms are joined with the user's own account immediately instead of waiting for the invite to be accepted. The double-puppeting appservice uses a non-exclusive user namespace and an explicit null URL, so Synapse never pushes events to it. With the default `BRIDGE_DOUBLEPUPPET_ENABLED=false`, the registration is not created, and new portal rooms show up as normal invites that you accept manually in your Matrix client.

When `NPM_ENABLED=true`, `NPM_DB_HOST` is required. Create the database and user (`NPM_DB_NAME`, `NPM_DB_USER`, `NPM_DB_PASSWORD`) on that server before starting the stack. The database server does not need to be on the Docker host, but it must be reachable from the `npm` container.

When `NPM_ENABLED=false`, `setup.sh` generates `docker-compose.override.yml` from `config/compose/external-proxy.override.yml`. That override publishes Element, Ketesa, and the well-known service on `127.0.0.1` using `ELEMENT_PORT`, `KETESA_PORT`, and `WELLKNOWN_PORT`. Docker Compose loads `docker-compose.override.yml` automatically, so plain `docker compose up` works. When NPM is enabled, `setup.sh` removes the override.

`DEFAULT_TIMEZONE` must be an IANA time zone name such as `Europe/Berlin` or `America/New_York`. The guided installer detects the host's time zone and uses it as the prompt default, but it always asks before writing the value. Avoid POSIX offset strings such as `GMT+2`: glibc and Docker interpret them with the opposite sign (`GMT+2` means UTC-2).

> **Tip:** pin the image versions after the first successful deployment. `latest` is convenient for setup but a major PostgreSQL or MariaDB upgrade can make the data directory incompatible. `POSTGRES_VERSION` is pinned to a major (`19`) for this reason; upgrade major versions deliberately with the [PostgreSQL major upgrade](#postgresql-major-upgrade-18-to-19) procedure.

## Nginx Proxy Manager configuration

This section applies when `NPM_ENABLED=true`. If you use your own reverse proxy, skip to [Using an external reverse proxy](#using-an-external-reverse-proxy).

Create these proxy hosts in the NPM UI. TLS is managed by NPM (request a certificate for each host).

| Source host | Forward to | Notes |
| --- | --- | --- |
| `DOMAIN` | `well-known:80` | Serves `/.well-known/matrix/server` and `/.well-known/matrix/client` |
| `matrix.DOMAIN` | `synapse:8008` | Enable **Websockets Support**; set `client_max_body_size 0;` in Advanced |
| `web.DOMAIN` | `element:80` | Element Web |
| `admin.DOMAIN` | `ketesa:8080` | Ketesa admin UI |

For Synapse, add this to the proxy host's **Advanced** tab so large media uploads work:

```nginx
client_max_body_size 0;
```

### NPM admin UI (optional)

The NPM admin UI port (`81`) is commented out in `compose-files/docker-compose.npm.yml` by default. To use it:

1. Uncomment `- "81:81"` in the `npm` service.
2. Run `./setup.sh up`.
3. Open `http://SERVER_IP:81`.
4. Change the default `admin@example.com` / `changeme` credentials immediately.
5. Prefer keeping the port disabled again (and use a firewall/SSH tunnel) when you are done.

## Using an external reverse proxy

Set `NPM_ENABLED=false` (the default) when another reverse proxy already owns ports 80 and 443 on the server. The stack then runs Synapse, PostgreSQL, Element, Ketesa, and the well-known service without starting NPM.

Route these hostnames to the Matrix services:

| Source host | Upstream (host port) | Notes |
| --- | --- | --- |
| `DOMAIN` | `127.0.0.1:8083` | Serves `/.well-known/matrix/server` and `/.well-known/matrix/client` |
| `matrix.DOMAIN` | `127.0.0.1:8008` | Enable WebSockets; set `client_max_body_size 0;` for media uploads |
| `web.DOMAIN` | `127.0.0.1:8081` | Element Web |
| `admin.DOMAIN` | `127.0.0.1:8082` | Ketesa admin UI |

When `NPM_ENABLED` is not `true`, `setup.sh` generates `docker-compose.override.yml` from `config/compose/external-proxy.override.yml`. Docker Compose automatically loads that file, so after running `./setup.sh` once you can start the stack with just `docker compose up -d`. The override publishes Element, Ketesa, and the well-known service on localhost. Synapse is always published on `127.0.0.1:8008`.

The localhost ports are configurable in `.env` if they conflict with something else:

| Variable | Default | Service |
| --- | --- | --- |
| `WELLKNOWN_PORT` | `8083` | `well-known` |
| `ELEMENT_PORT` | `8081` | Element Web |
| `KETESA_PORT` | `8082` | Ketesa admin UI |

If the reverse proxy itself runs in a container on the same Docker host, you can attach it to the Compose network instead (named `matrix_matrix` by default) and forward to `well-known:80`, `synapse:8008`, `element:80`, and `ketesa:8080`.

Keep the published ports bound to `127.0.0.1` so they are not reachable from the internet. The well-known service sends `Content-Type: application/json` and `Access-Control-Allow-Origin: *`; make sure your proxy preserves those response headers.

Because Docker Compose auto-loads `docker-compose.override.yml`, plain `docker compose up` works from the install directory without extra `-f` flags. If you enable NPM later, run `./setup.sh bootstrap` (or `./setup.sh up`) so the override is removed. When NPM is enabled, use `./setup.sh up` because NPM runs behind a Compose profile.

## Services

### Synapse

- Public homeserver URL: `https://matrix.DOMAIN`
- Internal address: `http://synapse:8008`
- Config: `synapse-data/homeserver.yaml` (rendered from `config/generated/homeserver.yaml`, owned by UID 991, mode `600`)
- Signing key: `synapse-data/signing.key` (owned by UID 991, mode `600`; preserved across runs)
- Registration is disabled. Create users with `./setup.sh adduser`.

### Element Web

- Client URL: `https://web.DOMAIN`
- Config: `element/element-config.json` (rendered from `config/generated/element-config.json`)

### Ketesa

- Admin URL: `https://admin.DOMAIN`
- Config: `ketesa/ketesa-config.json` (rendered from `config/generated/ketesa-config.json`; restricts the UI to `https://matrix.DOMAIN`)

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
- Admin UI: disabled by default (see above)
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

`bridge-enable` generates missing appservice tokens, regenerates the bridge config and registration, starts the container, and restarts Synapse when the stack is already running. `bridge-disable` removes the bridge from Synapse's `app_service_config_files`, restarts Synapse, and removes the container. The contents of `bridges/<name>/` (including the SQLite database and login session) are preserved, so re-enabling a bridge does not require logging in again. If the stack is stopped, run `./setup.sh up` afterwards; the enabled profiles are added automatically.

Generated and runtime files:

- `config/generated/bridges/<name>/config.yaml` and `registration.yaml` — source configuration
- `config/generated/bridges/doublepuppet-registration.yaml` — shared automatic double-puppeting appservice (only when `BRIDGE_DOUBLEPUPPET_ENABLED=true`)
- `bridges/<name>/config.yaml` and `registration.yaml` — bind-mounted into the bridge at `/data`
- `bridges/<name>/mautrix-<name>.db` — per-bridge SQLite database (created on first start)
- `synapse-data/bridges/<name>-registration.yaml` — appservice registration read by Synapse
- `synapse-data/bridges/doublepuppet-registration.yaml` — shared double-puppeting registration read by Synapse (only when `BRIDGE_DOUBLEPUPPET_ENABLED=true`)

The bridge config uses SQLite (`sqlite3-fk-wal`) so no extra PostgreSQL database is needed. Bridge containers have no published ports: they connect outbound to the remote network and Synapse reaches them by container name on the internal `matrix` network.

Automatic double puppeting is controlled by `BRIDGE_DOUBLEPUPPET_ENABLED` (default `false`). When enabled, a shared, non-exclusive `doublepuppet` appservice lets the bridges join your real Matrix account into new portal rooms right away; set it to `true` and run `./setup.sh bootstrap` to enable. When disabled, the bridges never act as your Matrix account, and new portal rooms show up as normal invites that you accept manually. If you ever rotate `BRIDGE_DOUBLEPUPPET_AS_TOKEN`, run `./setup.sh bootstrap` and restart Synapse.

#### End-to-bridge encryption

Bridges support end-to-bridge encryption, controlled by `BRIDGE_E2BE_ENABLED` (default `true`). Both encrypted and unencrypted messages work at the same time: the bridge participates in encrypted Matrix rooms (decrypting incoming events and encrypting its own outgoing events), and unencrypted rooms keep working exactly as before. New portal rooms are still created unencrypted; if you enable encryption in a room manually, the bridge follows automatically.

When encryption is enabled, the bridge bot logs in to Synapse as its own device, and `bootstrap` generates a random pickle key per bridge (`BRIDGE_<NAME>_PICKLE_KEY`). The pickle key decrypts the encryption state stored in the bridge database, so never rotate it: if it changes, the bridge can no longer read its stored encryption state and the affected bridge has to rebuild it (for example by deleting `bridges/<name>/mautrix-<name>.db` and logging in again).

The bridges use the /sync-less appservice mode, because Synapse 1.141+ no longer lets appservice-logged-in devices call `/sync` (it fails with a 500). Instead, Synapse pushes encryption data — to-device messages (MSC2409) and device list changes (MSC3202) — to the bridges inside their appservice transactions. `bootstrap` therefore adds the following to the managed bridge block in `homeserver.yaml`:

```yaml
experimental_features:
    msc3202_transaction_extensions: true
    msc2409_to_device_messages_enabled: true
```

and sets `org.matrix.msc3202: true` and `receive_ephemeral: true` in each bridge registration. Do not remove these: encrypted rooms stop working without them.

#### Bridge admins

The generated bridge config gives every local user the mautrix `user` permission and remote users only `relay`. To give one or more local users the `admin` permission on every enabled bridge, list their full Matrix user IDs in `BRIDGE_ADMIN_USERS`:

```dotenv
BRIDGE_ADMIN_USERS='@alice:example.com @bob:example.com'
```

Then run `./setup.sh bootstrap` and restart the enabled bridge containers, or run `./setup.sh bridge-enable <name>` for each bridge. `./setup.sh adduser` adds the new user automatically when you answer yes to the bridge-admin prompt. To promote a user that already exists, run:

```bash
./setup.sh add-bridge-admin @alice:example.com
```

The command accepts a localpart (`alice`) or a full user ID, verifies that the user exists in Synapse, then updates `BRIDGE_ADMIN_USERS`, regenerates the bridge configs, and restarts any running bridges. The bridge `admin` permission lets the user run bridge management commands; it is separate from the Synapse admin flag. `./setup.sh bridges` prints a warning when bridges are enabled but no bridge admins are configured.

#### Logging in

Open a private chat with the bridge bot in Element (or any Matrix client) and follow its instructions:

- **Telegram**: send `login qr` and scan the QR code under Telegram → Settings → Devices, or send `login phone +<number>`.
- **WhatsApp**: send `login qr` (or `login phone` for a pairing code), then link the device in WhatsApp → Linked devices.
- **Signal**: send `login`, then scan the QR code from Signal → Settings → Linked devices.
- **Slack**: send `login token <xoxc-token> <xoxd-cookie>`, or `login app` for a Slack app/bot login.
- **IRC**: send `login`, then enter `libera` or `oftc`, your nick, and optional `username:password` for SASL.

Telegram requires the API ID and API hash from <https://my.telegram.org/apps>. Telegram sometimes flags new accounts that use third-party clients; preferring an established account reduces that risk. WhatsApp and Signal require a phone that can link a new device. See the [mautrix documentation](https://docs.mau.fi/bridges/) for bridge-specific limitations.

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

Federation discovery can also use the SRV record described in [DNS records](#dns-records) instead of the `/.well-known/matrix/server` file:

```text
_matrix-fed._tcp.DOMAIN. 3600 IN SRV 10 0 443 matrix.DOMAIN.
_matrix._tcp.DOMAIN.     3600 IN SRV 10 0 443 matrix.DOMAIN.   ; legacy name
```

The well-known files must stay available regardless, because clients use `https://DOMAIN/.well-known/matrix/client` to locate the homeserver.

## Firewall

Allow at least:

```text
80/tcp
443/tcp
```

If Coturn is enabled, also allow:

```text
3478/tcp
3478/udp
49160-49200/udp
```

The NPM admin port `81` should not be open to the internet. Bridges do not require any inbound firewall rules; they only need outbound HTTPS access.

## Backups

Back up the database, `.env`, and the bind-mounted data directories:

```bash
docker compose exec -T postgres pg_dump -U synapse synapse > synapse.sql
```

Important paths:

- `postgres-data/` — PostgreSQL data directory
- `synapse-data/` — Synapse config, signing key, media store, and bridge registrations
- `bridges/` — bridge configs, login sessions, and SQLite databases (only when bridges are enabled)
- `npm/data/` and `npm/letsencrypt/` — only when NPM is enabled
- `.env` and `config/generated/` — secrets and rendered configuration

Copy the project directory or these paths with a tool that preserves permissions and ownership (for example `rsync -a` or `tar`). The Synapse files are owned by UID 991, the bridge data is owned by UID 1337, and the signing key must be kept: replacing it changes the server identity. Back up `bridges/` together with the rest of the data so a restored bridge keeps its login session and message history.

## Database migration (optional, extra tool)

This section documents `scripts/pg_insert_migrate.sh`, a standalone helper for moving an existing PostgreSQL-based Synapse/bridge installation onto this stack. It is not required for a fresh install, for upgrades, or for normal backups — use the [Backups](#backups) section for those. `setup.sh` never calls this script.

The helper exports each database as schema plus `INSERT` statements, loads it into an empty database, resets sequence values afterwards, and also writes a `pg_dump -Fc` copy as a fallback.

### When to use it

Only when the old host stores Synapse and its bridges in PostgreSQL databases such as `matrix`, `signal`, `telegram`, and `whatsapp`, and you want to keep that data. A stock install of this stack uses a single `synapse` database and SQLite bridge databases, so none of this runs automatically.

### Export on the old host

Stop Synapse and all bridges first so the dumps share a consistent state:

```bash
docker compose stop synapse bridge-telegram bridge-whatsapp bridge-signal
# If they run as system services instead:
# systemctl stop matrix-synapse mautrix-telegram mautrix-whatsapp mautrix-signal

export PGHOST=127.0.0.1 PGPORT=5432 PGUSER=postgres PGPASSWORD='...'
./scripts/pg_insert_migrate.sh export ./pg-inserts
```

The script needs `psql` and `pg_dump` on the old host. If they are only available inside the PostgreSQL container, run the script there or mount the output directory into that container.

### Import on the new host

Create empty target databases first. The script refuses to import into a database that already contains tables, so do not start Synapse on the new host before the import:

```bash
docker compose up -d postgres

docker compose cp scripts/pg_insert_migrate.sh postgres:/tmp/
docker compose cp ./pg-inserts postgres:/tmp/pg-inserts

docker compose exec -T postgres createdb -U synapse matrix
docker compose exec -T postgres createdb -U synapse signal
docker compose exec -T postgres createdb -U synapse telegram
docker compose exec -T postgres createdb -U synapse whatsapp

docker compose exec -T -e PGUSER=synapse \
  -e DB_MAP="matrix:synapse signal:signal telegram:telegram whatsapp:whatsapp" \
  postgres bash /tmp/pg_insert_migrate.sh import /tmp/pg-inserts
```

`DB_MAP` is optional and maps each source database to a target database. Without it, both sides must use the same name. Dump files are named after the source database, so the mapping only matters at import time.

Run the import as a superuser (the default `synapse` role of the bundled image is one) because it temporarily disables foreign-key and trigger checks.

### Notes and limits

- Use `DB_MAP="source:target ..."` when a database is named differently on the new host. For example, this stack names the Synapse database `synapse`, so `DB_MAP="matrix:synapse"` imports `matrix` into `synapse`. Entries are independent, so bridges can keep their names: `DB_MAP="matrix:synapse signal:signal telegram:telegram whatsapp:whatsapp"`. `DBS` remains the shorthand when source and target names are identical.
- The old schema is applied as-is. Do not let the new Synapse version create its schema first, or the restored `schema_version` rows will no longer match the tables. Synapse applies any remaining migrations on first start.
- The generated bridge config uses SQLite. To keep the imported `signal`/`telegram`/`whatsapp` data, set each bridge's `database` block to `type: postgres` with a matching `uri`. Remember that `./setup.sh bootstrap` re-renders `bridges/<name>/config.yaml` from the template, so persist the change there.
- The database is only part of the state. Copy `synapse-data/signing.key` (the server identity), `synapse-data/media_store/`, `.env`, and the bridge session files as well. Keep the old server running until the new one is verified.
- `pg_dump` from the August 2025 PostgreSQL releases onwards emits `\restrict`/`\unrestrict`, which older `psql` clients reject with `invalid command \restrict`. The importer strips these meta-commands automatically, so it works with any client; set `SANITIZE_RESTRICT=0` to keep them. With the pinned `POSTGRES_VERSION=19` the bundled client is new enough and does not need this, but it matters if you pin an older image such as `16.4`.
- `POSTGRES_VERSION` is pinned to a major (currently `19`). If `postgres-data/` was initialized by an older major, the container refuses to start; see [PostgreSQL major upgrade (18 to 19)](#postgresql-major-upgrade-18-to-19) for the dump/restore procedure.

## PostgreSQL major upgrade (18 to 19)

PostgreSQL 18+ Docker images store the data directory in a major-specific
subdirectory (`PGDATA=/var/lib/postgresql/<major>/docker`). The compose file
therefore mounts the parent directory, `./postgres-data:/var/lib/postgresql`,
so the mount path stays stable across future major upgrades. With
`POSTGRES_VERSION=19`, a fresh install initializes its cluster at
`postgres-data/19/docker`.

A data directory initialized by PostgreSQL 18 cannot be read by PostgreSQL 19,
and the image entrypoint refuses to start when it detects data at the old
path:

> Error: in 18+, these Docker images are configured to store database data in
> a format which is compatible with pg_ctlcluster ... Counter to that, there
> appears to be PostgreSQL data in: /var/lib/postgresql/18/docker

Upgrades between majors require `pg_upgrade` or dump/restore; they never
happen by just changing the image tag. This stack uses dump/restore because
the bundled database is small (the `synapse` database only; bridges use
SQLite).

### Check whether your data directory needs migrating

The old layout places the cluster root directly in `postgres-data/`, the new
layout nests it per major version:

```bash
# Old layout: prints a major such as "18" (needs migration)
sudo cat postgres-data/PG_VERSION
# New layout: no such file; the cluster lives at postgres-data/<major>/docker
sudo ls postgres-data
```

If your `docker-compose.yml` still mounts
`./postgres-data:/var/lib/postgresql/18/docker`, update it to
`./postgres-data:/var/lib/postgresql` first (the current compose file already
does this), then migrate the data as follows.

### Migrate an 18 data directory to 19

All commands run from the project root; prefix `docker compose` with `sudo`
if you normally use `./setup.sh`. Nothing below overwrites
`postgres-data/` — it is moved aside as `postgres-data-18` and kept until you
verify the restore, so every step is reversible.

1. Make sure `.env` pins the new major: `POSTGRES_VERSION=19`.

2. Dump the old cluster. Start a temporary `postgres:18` container on the old
   data (the stack must be stopped first so nothing writes to it):

   ```bash
   sudo ./setup.sh down

   docker run --rm -d --name postgres18-tmp \
     -v ./postgres-data:/var/lib/postgresql/18/docker \
     postgres:18

   docker exec postgres18-tmp \
     pg_dumpall -U synapse --no-role-passwords > postgres-18-full.sql

   docker stop postgres18-tmp
   ```

   `--no-role-passwords` matters: the fresh 19 cluster gets the `synapse`
   role password from `POSTGRES_PASSWORD` in `.env`, and `homeserver.yaml` is
   rendered from that same value. Restoring old role passwords could desync
   the two and lock Synapse out of the database.

3. Move the old data aside and let the 19 image initialize a fresh cluster:

   ```bash
   sudo mv postgres-data postgres-data-18
   sudo docker compose up -d postgres
   ```

   The container initializes a new cluster with
   `POSTGRES_INITDB_ARGS=--encoding=UTF8 --locale=C` from `docker-compose.yml`,
   which Synapse requires. Wait for the `postgres` healthcheck to pass
   (`docker compose ps`).

4. Restore the dump. "Already exists" errors for the `synapse` role and
   database are benign (the fresh cluster already contains both because
   `POSTGRES_USER`/`POSTGRES_DB` create them); anything else is a real
   failure:

   ```bash
   sudo docker compose exec -T postgres \
     psql -U synapse -d postgres < postgres-18-full.sql
   ```

5. Verify before deleting anything:

   ```bash
   # Row count of a known table
   sudo docker compose exec postgres psql -U synapse -d synapse -tAc \
     "select count(*) from users"
   # Table count: compare with `grep -c "CREATE TABLE" postgres-18-full.sql`
   sudo docker compose exec postgres psql -U synapse -d synapse -c '\dt'
   # Collation must be C for Synapse. (SHOW lc_collate no longer exists in
   # PostgreSQL 15+, so query pg_database instead.)
   sudo docker compose exec postgres psql -U synapse -d synapse -tAc \
     "select datcollate, datctype from pg_database where datname='synapse'"
   ```

   Then start the rest of the stack and confirm Synapse is healthy:

   ```bash
   sudo ./setup.sh up
   sudo ./setup.sh ps
   sudo docker compose logs -f synapse
   ```

6. Only after verification, remove the old data and the dump:

   ```bash
   sudo rm -rf postgres-data-18 postgres-18-full.sql
   ```

   If verification fails, roll back instead: `sudo ./setup.sh down`,
   `sudo mv postgres-data-18 postgres-data`, set `POSTGRES_VERSION=18` in
   `.env`, and `sudo ./setup.sh up` — the original cluster is untouched.



### postgres refuses to start: "Error: in 18+, these Docker images are configured to store database data ..."

PostgreSQL 18+ images keep the cluster in a major-specific subdirectory
(`/var/lib/postgresql/<major>/docker`) and refuse to start when the mounted
directory already contains PostgreSQL data from another layout or major.
This happens when `postgres-data/` was initialized by an older image or the
old compose mount (`./postgres-data:/var/lib/postgresql/18/docker`) is still
in place. Follow [PostgreSQL major upgrade (18 to 19)](#postgresql-major-upgrade-18-to-19)
to dump the old cluster, initialize a fresh one, and restore.

### A bridge does not start or does not respond

Check the bridge log first:

```bash
./setup.sh bridge-logs <name>
./setup.sh bridges
```

Common causes:

- **Telegram:** `BRIDGE_TELEGRAM_API_ID`/`BRIDGE_TELEGRAM_API_HASH` are missing or the API ID is not numeric. Set them in `.env` and run `./setup.sh bridge-enable telegram`.
- **Synapse cannot reach the bridge:** confirm the bridge container is running and that its registration is listed in `synapse-data/homeserver.yaml` under `app_service_config_files`. Run `./setup.sh bootstrap` after changing bridge settings.
- **Bridge generates a default config or says "Didn't find a registration file":** the container is not mounting `bridges/<name>/`. Files in `compose-files/` must use `../bridges/<name>:/data`, because Compose resolves relative paths against the included file's directory. Run `./setup.sh check` after changing Compose files.
- **Login session lost after moving data:** restore the whole `bridges/<name>/` directory, not just `config.yaml`; the SQLite database stores the remote login and encryption state.
- **Container was disabled:** `./setup.sh bridge-disable <name>` also removes the container. Re-enable it with `./setup.sh bridge-enable <name>`; the data directory is kept.

### Synapse fails with "Database has incorrect collation"

Synapse requires PostgreSQL to use the `C` collation, but PostgreSQL only
applies the locale when it initialises the data directory. If `postgres-data/`
was created before the `POSTGRES_INITDB_ARGS` setting was added to
`docker-compose.yml`, it stays on the old locale.

For a fresh installation without data, recreate the database directory:

```bash
sudo ./setup.sh down
sudo rm -rf postgres-data
sudo ./setup.sh up
```

This deletes all Matrix data. If the server already contains data, dump the
database first, recreate it with `LC_COLLATE='C' LC_CTYPE='C'`, and restore the
dump instead.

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

## License

This project is provided as-is for self-hosted Matrix deployments.
