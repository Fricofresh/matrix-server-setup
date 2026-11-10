# Matrix Server Setup

A self-hosted Matrix stack built with Docker Compose: Synapse, PostgreSQL, Element Web, optional Coturn, Ketesa (the successor to Synapse Admin), and Nginx Proxy Manager.

The repository also includes a guided first-run installer. It asks for the base domain, public server IP, timezone, and whether to enable Coturn, generates strong random passwords (and a TURN secret when Coturn is enabled) locally, renders the service configuration, validates it, and starts Docker Compose.

## Guided installation

```bash
chmod +x setup.sh
./setup.sh
```

The installer will:

1. Check Docker and Docker Compose v2.
2. Prompt for any missing deployment values, including the base domain.
3. Ask whether to enable Coturn. The default is **No**, so you must explicitly answer `y` to include it.
4. Generate PostgreSQL, MariaDB, and (if enabled) TURN secrets using `openssl rand` (with `/dev/urandom` fallback).
5. Write a permission-protected `.env` file (`0600`).
6. Generate Synapse, Element, and (if enabled) Coturn configuration.
7. Validate the environment and Compose file.
8. Start the stack.

Coturn is disabled unless `COTURN_ENABLED=true` in `.env`. You can change this later and rerun `./setup.sh up`; use `./setup.sh down` first when disabling it.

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

The script does not create automated backups. Protect the generated `.env` and Docker volumes yourself.

## Overview

This repository replaces the older "edit Docker volumes by hand" workflow with a repeatable deployment model:

- Synapse runs as a dedicated service with a generated, version-controlled config
- PostgreSQL stores Matrix data
- Element Web provides the web client
- Coturn (optional) handles STUN/TURN for voice and video
- Nginx Proxy Manager handles TLS and reverse proxying
- Ketesa provides a browser-based admin UI
- A small static service serves the federation `/.well-known` files

## Architecture

```text
Internet
  ├── 80/443 -> Nginx Proxy Manager
  │   ├── DOMAIN             -> well-known:80        (/.well-known/matrix/*)
  │   ├── matrix.DOMAIN      -> synapse:8008
  │   ├── web.DOMAIN         -> element:80
  │   └── admin.DOMAIN       -> ketesa:8080
  │
  └── 3478 TCP/UDP + UDP 49160-49200 -> Coturn (optional)
```

The homeserver is `matrix.DOMAIN`, while the Matrix `server_name` is `DOMAIN`. Federation discovery uses the well-known files served at `https://DOMAIN/.well-known/matrix/server` and `https://DOMAIN/.well-known/matrix/client`.

## Requirements

- Docker Engine
- Docker Compose v2 (`docker compose`)
- A public VPS/server with ports 80 and 443 open
- If Coturn is enabled: ports 3478 (TCP/UDP) and 49160-49200/UDP open
- A valid domain with the [DNS records](#dns-records) configured
- Standard Linux utilities (`awk`, `base64`, `dd`, `od`) and optionally `openssl` for secret generation
- Optional: `jq` or `python3` for extra JSON/YAML validation
- Root access (the scripts use `sudo`; the deploying user does not need to be in the `docker` group)

## DNS records

Create the DNS records before running the installer. Replace `DOMAIN` with your base domain (for example `example.com`) and `SERVER_IP` with the public IPv4 address of the server. All hostnames point at the same server: Nginx Proxy Manager routes each one to the correct container based on the `Host` header.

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
- **TLS certificates depend on DNS.** Nginx Proxy Manager issues certificates over HTTP-01, so all four names must resolve to the server and ports 80/443 must be reachable before you request a certificate.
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
2. Optionally copy `.env.example` to `.env` and set `DOMAIN` and `SERVER_IP` (bootstrap creates `.env` automatically if it is missing). `SERVER_IP` is only required when Coturn is enabled; otherwise it is an optional hint for the DNS A records.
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

`bootstrap` prompts for missing values and generates random secrets. It also generates the Synapse signing key, log config, and the federation well-known files. `up` runs `bootstrap`, validates the result, and starts the stack.

## Commands

```bash
./setup.sh install         # guided setup, generate config, validate, and start
./setup.sh init            # create .env interactively with random secrets
./setup.sh bootstrap       # generate .env and config/generated/*
./setup.sh validate        # validate env vars and generated config
./setup.sh check           # validate docker-compose.yml
./setup.sh up              # bootstrap + validate + start
./setup.sh down            # stop the stack
./setup.sh logs            # tail logs from all services
./setup.sh ps              # show container status
./setup.sh shell-synapse   # shell in the Synapse container
./setup.sh shell-npm       # shell in the Nginx Proxy Manager container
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

POSTGRES_PASSWORD=change-me
NPM_DB_PASSWORD=change-me
NPM_DB_ROOT_PASSWORD=change-me
TURN_SHARED_SECRET=change-me
SYNAPSE_MACAROON_SECRET=change-me
SYNAPSE_FORM_SECRET=change-me
SYNAPSE_REGISTRATION_SECRET=change-me

SYNAPSE_VERSION=latest
POSTGRES_VERSION=latest
ELEMENT_VERSION=latest
NPM_VERSION=latest
MARIADB_VERSION=latest
COTURN_VERSION=latest
KETESA_VERSION=latest
NGINX_VERSION=alpine
```

`change-me` values are replaced with random secrets by `bootstrap`. `.env` is written with mode `600`. `TURN_SHARED_SECRET` is only required and only rendered into the configuration when `COTURN_ENABLED=true`; the guided setup asks before enabling Coturn and defaults to No.

`DEFAULT_TIMEZONE` must be an IANA time zone name such as `Europe/Berlin` or `America/New_York`. The guided installer detects the host's time zone and uses it as the prompt default, but it always asks before writing the value. Avoid POSIX offset strings such as `GMT+2`: glibc and Docker interpret them with the opposite sign (`GMT+2` means UTC-2).

> **Tip:** pin the image versions after the first successful deployment. `latest` is convenient for setup but a major PostgreSQL or MariaDB upgrade can make the data directory incompatible.

## Nginx Proxy Manager configuration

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

## Services

### Synapse

- Public homeserver URL: `https://matrix.DOMAIN`
- Internal address: `http://synapse:8008`
- Config: `config/generated/homeserver.yaml` (owned by UID 991, mode `600`)
- Signing key: `config/generated/signing.key` (owned by UID 991, mode `600`)
- Registration is disabled. Create users with `./setup.sh adduser`.

### Element Web

- Client URL: `https://web.DOMAIN`

### Ketesa

- Admin URL: `https://admin.DOMAIN`
- Config: `config/generated/ketesa-config.json` (restricts the UI to `https://matrix.DOMAIN`)

### Coturn (optional)

Coturn is disabled by default. Enable it with `COTURN_ENABLED=true` in `.env` and run `./setup.sh up`; when disabling it again, run `./setup.sh down` first. Without Coturn, Synapse has no TURN configuration and clients rely on direct connections or other relays.

- STUN/TURN: `3478` TCP and UDP
- Relay port range: `49160-49200/UDP`
- TLS is disabled in this stack (`no-tls`) because no certificate is mounted. DTLS is opt-in in Coturn 4.18 and later. If you need `turns:`, mount a certificate/key into Coturn, remove `no-tls`, and re-add the `turns:` URIs in `config/templates/homeserver.yaml.template`.
- The telnet CLI and multicast peers are disabled; relay to loopback peers is disabled by default.

### Nginx Proxy Manager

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

The generated well-known files are served by the `well-known` service. Create the `DOMAIN` proxy host as described above, then verify:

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

Back up both the database and the volumes:

```bash
docker compose exec -T postgres pg_dump -U synapse synapse > synapse.sql
```

Important volumes: `postgres_data`, `synapse_data`, `npm_data`, `npm_letsencrypt`, `npm_db_data`.

## Useful Docker commands

```bash
docker compose up -d
docker compose logs -f synapse
docker compose logs -f npm
docker compose ps
docker compose down
docker compose down -v   # also deletes data volumes
```

The scripts run `docker compose` as root (via `sudo`), so prefix commands with `sudo` if you run them by hand.

## Security checklist

- Use a real domain and valid DNS entries
- Keep the NPM admin UI disabled or restricted to trusted IPs
- Use strong random secrets in `.env` (generated by bootstrap)
- `.env` and secret-bearing config files are mode `600`
- Registration is disabled; create users explicitly
- Do not expose Synapse directly without the reverse proxy
- Keep Docker and images up to date
- Back up the database and volumes regularly

## Notes

The project uses a single bash entrypoint (`./setup.sh`) instead of a Makefile. This keeps setup and maintenance simple and shell-native.

## License

This project is provided as-is for self-hosted Matrix deployments.
