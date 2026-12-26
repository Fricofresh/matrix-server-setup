# Matrix Server Installation

## Overview

This repository provides a self-hosted Matrix stack deployed with Docker and `docker compose`, including:

- Synapse (Matrix homeserver)
- PostgreSQL database
- Element Web client
- Ketesa (the successor to Synapse Admin)
- A `well-known` service for federation discovery (`/.well-known/matrix/*`)
- Optional components: Coturn (STUN/TURN), Nginx Proxy Manager (NPM), and Matrix bridges (Telegram, WhatsApp, Signal, Slack, IRC)

## Requirements

- A Linux server with Docker Engine and the `docker compose` command (v2.20 or newer; the Compose files use the `include` directive).
- Root/sudo access. `setup.sh` re-runs itself with `sudo`.
- A public IPv4 address and a domain name pointing at the server. DNS records are listed in [the README](../README.md#dns-records).
- Inbound ports `80/tcp` and `443/tcp` open in the firewall.
- If Coturn is enabled: inbound `3478/tcp`, `3478/udp`, and `49160-49200/udp`, plus the server's public IPv4 address for `external-ip=`.
- If NPM is enabled: an external MySQL/MariaDB database reachable from the `npm` container (NPM does not bundle a database).
- If the Telegram bridge is enabled: an API ID and API hash from <https://my.telegram.org/apps>.
- Standard Linux utilities (`awk`, `base64`, `dd`, `od`). `openssl` is optional (secret generation falls back to `/dev/urandom`). `jq` or `python3` are optional for extra JSON/YAML validation.
- Basic Linux command line knowledge.

## Quick Start

Clone the repository and run the installer:

```bash
git clone https://github.com/Fricofresh/matrix-server-setup.git
cd matrix-server-setup
./setup.sh
```

The guided installer will:

1. Check Docker and `docker compose`.
2. Ask for an installation subdirectory below `/opt/` (default: `matrix-server`) and copy the stack files there.
3. Ask for the base domain and server timezone.
4. Ask whether to enable Coturn (default: No). If enabled, ask for the public server IPv4 address.
5. Ask whether to enable Nginx Proxy Manager (default: No). If enabled, ask for the external database host.
6. Ask whether to enable each Matrix bridge (default: No). If Telegram is enabled, ask for its API ID and API hash.
7. Generate random secrets and write `.env` with mode `0600`.
8. Render the configuration files for Synapse, Element, Ketesa, well-known, and any enabled optional components.
9. Validate the environment, generated configuration, and Compose configuration.
10. Start the compose services.
11. On a fresh installation, offer to create the first Matrix user with `./setup.sh adduser`.

After installation, the stack files and `.env` live in the chosen directory (usually `/opt/matrix-server`). Run maintenance commands from that directory, for example:

```bash
cd /opt/matrix-server
./setup.sh ps
```

## Installation Directory

The installer copies the runtime files (`setup.sh`, `README.md`, `docker-compose.yml`, `.env.example`, `compose-files/`, `config/templates/`, `config/nginx/`, `config/compose/`, and `scripts/`) into `/opt/<subdirectory>`. Existing runtime data, generated configuration, and an existing `.env` are preserved, so running the installer or `./setup.sh sync` can also update an existing installation.

When the installer detects an existing installation with differing files, it lists the changed files and asks for confirmation before copying anything. Without a terminal it only lists the differences and does not modify the installation.

The `docs/` directory and the wiki links in `README.md` are documentation for the repository clone; the installer does not copy `docs/` into the installation directory.

## Post-Installation

- **DNS and TLS:** Configure the records described in [the README](../README.md#dns-records), then either configure proxy hosts in NPM ([NPM configuration](NGINX_PROXY_MANAGER.md)) or point your external reverse proxy at the localhost ports ([external reverse proxy](EXTERNAL_REVERSE_PROXY.md)).
- **First user:** Registration is disabled. Create users explicitly with `./setup.sh adduser`.
- **NPM admin UI:** Port `81` is commented out by default in `compose-files/docker-compose.npm.yml`. See [NPM admin UI](NGINX_PROXY_MANAGER.md#npm-admin-ui-optional) before enabling it.
- **Firewall:** Allow `80/tcp` and `443/tcp`, plus the Coturn ports if enabled. Do not expose Synapse port `8008` or the NPM admin port to the internet. Port `8448` is not required. See [Firewall](FIREWALL.md) and [docs/SECURITY.md](SECURITY.md).
- **Updates:** Pull repository changes and run `./setup.sh sync` to copy updated files into the installation after review, then `./setup.sh up`. See [docs/MAINTENANCE.md](MAINTENANCE.md).

For more details, see:

- [docs/CONFIGURATION.md](CONFIGURATION.md) — environment variables and generated files
- [docs/BRIDGES.md](BRIDGES.md) — enabling bridges, bridge admins, and logins
- [docs/MAINTENANCE.md](MAINTENANCE.md) — service management, updates, users, and backups
- [docs/TROUBLESHOOTING.md](TROUBLESHOOTING.md) — common problems and diagnostics
