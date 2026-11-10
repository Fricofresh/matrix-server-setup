# Matrix Server Setup

A self-hosted Matrix stack built with Docker Compose: Synapse, PostgreSQL, Element Web, optional Coturn, Ketesa (the successor to Synapse Admin), and optional Nginx Proxy Manager. NPM requires an external MySQL/MariaDB database; if you already run another reverse proxy, leave NPM disabled and point that proxy at the Matrix services.

The repository also includes a guided first-run installer. It asks for the base domain, public server IP, timezone, whether to enable Coturn, and whether to enable NPM, generates strong random passwords (and a TURN secret when Coturn is enabled) locally, renders the service configuration, validates it, and starts Docker Compose.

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
5. Generate PostgreSQL, NPM database, and (if enabled) TURN secrets using `openssl rand` (with `/dev/urandom` fallback).
6. Write a permission-protected `.env` file (`0600`).
7. Generate Synapse, Element, Ketesa, well-known, and (if enabled) Coturn configuration.
8. Validate the environment and Compose file.
9. Start the stack.

Coturn is disabled unless `COTURN_ENABLED=true` in `.env`, and NPM is disabled unless `NPM_ENABLED=true`. You can change this later and rerun `./setup.sh up`; use `./setup.sh down` first when disabling either one.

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
```

With `NPM_ENABLED=false` (the default), put your own reverse proxy in place of Nginx Proxy Manager. See [Using an external reverse proxy](#using-an-external-reverse-proxy).

The homeserver is `matrix.DOMAIN`, while the Matrix `server_name` is `DOMAIN`. Federation discovery uses the well-known files served at `https://DOMAIN/.well-known/matrix/server` and `https://DOMAIN/.well-known/matrix/client`.

## Requirements

- Docker Engine
- Docker Compose v2 (`docker compose`)
- A public VPS/server with ports 80 and 443 open
- If Coturn is enabled: ports 3478 (TCP/UDP) and 49160-49200/UDP open
- If NPM is enabled: an external MySQL/MariaDB database (NPM has no SQLite mode)
- A valid domain with the [DNS records](#dns-records) configured
- Standard Linux utilities (`awk`, `base64`, `dd`, `od`) and optionally `openssl` for secret generation
- Optional: `jq` or `python3` for extra JSON/YAML validation
- Root access (the scripts use `sudo`; the deploying user does not need to be in the `docker` group)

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
2. Optionally copy `.env.example` to `.env` and set `DOMAIN`, `SERVER_IP`, and `NPM_ENABLED` (bootstrap creates `.env` automatically if it is missing). `SERVER_IP` is only required when Coturn is enabled; otherwise it is an optional hint for the DNS A records. If you enable NPM, also set `NPM_DB_HOST` and the database credentials.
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

`bootstrap` prompts for missing values and generates random secrets. It renders the configuration into `config/generated/` and copies it to the runtime paths that are bind-mounted into the containers (`synapse-data/`, `element/`, `ketesa/`, `nginx/`, and `coturn/` when enabled). It also generates the Synapse signing key on first run and preserves it afterwards. `up` runs `bootstrap`, validates the result, and starts the stack.

## Commands

```bash
./setup.sh install         # guided setup, generate config, validate, and start
./setup.sh init            # create .env interactively with random secrets
./setup.sh bootstrap       # generate .env, config/generated/*, and runtime copies
./setup.sh validate        # validate env vars and generated config
./setup.sh check           # validate docker-compose.yml
./setup.sh up              # bootstrap + validate + start
./setup.sh down            # stop the stack
./setup.sh logs            # tail logs from all services
./setup.sh ps              # show container status
./setup.sh shell-synapse   # shell in the Synapse container
./setup.sh shell-npm       # shell in the Nginx Proxy Manager container (NPM must be enabled)
./setup.sh adduser         # create a Matrix user (asks about admin)
./setup.sh help            # show this help text
./setup.sh help-synapse    # show Synapse command help
```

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
POSTGRES_VERSION=latest
ELEMENT_VERSION=latest
NPM_VERSION=latest
COTURN_VERSION=latest
KETESA_VERSION=latest
NGINX_VERSION=alpine
```

`change-me` values are replaced with random secrets by `bootstrap`. `.env` is written with mode `600`. `TURN_SHARED_SECRET` is only required and only rendered into the configuration when `COTURN_ENABLED=true`; the guided setup asks before enabling Coturn and defaults to No.

When `NPM_ENABLED=true`, `NPM_DB_HOST` is required. Create the database and user (`NPM_DB_NAME`, `NPM_DB_USER`, `NPM_DB_PASSWORD`) on that server before starting the stack. The database server does not need to be on the Docker host, but it must be reachable from the `npm` container.

When `NPM_ENABLED=false`, `setup.sh` generates `docker-compose.override.yml` from `config/compose/external-proxy.override.yml`. That override publishes Element, Ketesa, and the well-known service on `127.0.0.1` using `ELEMENT_PORT`, `KETESA_PORT`, and `WELLKNOWN_PORT`. Docker Compose loads `docker-compose.override.yml` automatically, so plain `docker compose up` works. When NPM is enabled, `setup.sh` removes the override.

`DEFAULT_TIMEZONE` must be an IANA time zone name such as `Europe/Berlin` or `America/New_York`. The guided installer detects the host's time zone and uses it as the prompt default, but it always asks before writing the value. Avoid POSIX offset strings such as `GMT+2`: glibc and Docker interpret them with the opposite sign (`GMT+2` means UTC-2).

> **Tip:** pin the image versions after the first successful deployment. `latest` is convenient for setup but a major PostgreSQL or MariaDB upgrade can make the data directory incompatible.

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

The NPM admin UI port (`81`) is commented out in `docker-compose.yml` by default. To use it:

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

Because Docker Compose auto-loads `docker-compose.override.yml`, plain `docker compose up` works from the project root without extra `-f` flags. If you enable NPM later, run `./setup.sh bootstrap` (or `./setup.sh up`) so the override is removed. When NPM is enabled, use `./setup.sh up` because NPM runs behind a Compose profile.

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

## Create an initial admin user

After the stack is running:

```bash
./setup.sh adduser
```

The command asks for a username and password and then asks whether the user should be a Synapse admin. It uses Synapse's native `register_new_matrix_user` tool and the `registration_shared_secret` from the generated config.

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

The NPM admin port `81` should not be open to the internet.

## Backups

Back up the database, `.env`, and the bind-mounted data directories:

```bash
docker compose exec -T postgres pg_dump -U synapse synapse > synapse.sql
```

Important paths:

- `postgres-data/` — PostgreSQL data directory
- `synapse-data/` — Synapse config, signing key, and media store
- `npm/data/` and `npm/letsencrypt/` — only when NPM is enabled
- `.env` and `config/generated/` — secrets and rendered configuration

Copy the project directory or these paths with a tool that preserves permissions and ownership (for example `rsync -a` or `tar`). The Synapse files are owned by UID 991, and the signing key must be kept: replacing it changes the server identity.

## Troubleshooting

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
- Keep Docker and images up to date
- Back up the database, `.env`, and the bind-mounted data directories regularly

## Notes

The project uses a single bash entrypoint (`./setup.sh`) instead of a Makefile. This keeps setup and maintenance simple and shell-native.

## License

This project is provided as-is for self-hosted Matrix deployments.
