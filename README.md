# Matrix Server Setup

A modern self-hosted Matrix stack built with Docker Compose, PostgreSQL, Element Web, Coturn, Synapse Admin, and Nginx Proxy Manager.

## Overview

This repository is designed to replace the older "edit Docker volumes by hand" workflow with a cleaner, repeatable deployment model:

- Synapse runs as a dedicated service
- PostgreSQL stores Matrix data
- Element Web provides the web client
- Coturn handles STUN/TURN for voice and video
- Nginx Proxy Manager handles TLS and reverse proxying
- Synapse Admin provides a browser-based admin UI

## Architecture

```text
Internet
  ├── 80/443 -> Nginx Proxy Manager
  │   ├── matrix.example.com -> Synapse:8008
  │   ├── web.example.com -> Element Web:80
  │   ├── admin.example.com -> Synapse Admin:80
  │   └── /.well-known/matrix/* -> NPM static routing
  │
  └── 3478/5349 + UDP relay range -> Coturn
```

## Requirements

- Docker Engine
- Docker Compose v2 (`docker compose`)
- Public VPS/server with ports 80 and 443 open
- Valid domain with DNS records configured

Example DNS:

```text
example.com
matrix.example.com
web.example.com
admin.example.com
```

## Quick start

1. Clone the repository
2. Copy `.env.example` to `.env`
3. Update the values for your domain and secrets
4. Run the setup script

```bash
git clone https://github.com/Fricofresh/matrix-server-setup.git
cd matrix-server-setup
cp .env.example .env
# edit .env
bash setup.sh bootstrap
bash setup.sh validate
bash setup.sh up
```

## Commands

The project now uses a single bash entrypoint instead of Makefiles:

```bash
bash setup.sh bootstrap
bash setup.sh validate
bash setup.sh check
bash setup.sh up
a bash setup.sh down
bash setup.sh logs
bash setup.sh ps
bash setup.sh shell-synapse
bash setup.sh shell-npm
bash setup.sh help
```

## Environment variables

The main variables are defined in `.env`:

```dotenv
DOMAIN=example.com
SERVER_IP=203.0.113.10
DEFAULT_TIMEZONE=UTC

POSTGRES_PASSWORD=change-me
NPM_DB_PASSWORD=change-me
NPM_DB_ROOT_PASSWORD=change-me
TURN_SHARED_SECRET=change-me

SYNAPSE_VERSION=v1.131.0
POSTGRES_VERSION=16.4
ELEMENT_VERSION=v1.11.92
NPM_VERSION=2.12.3
MARIADB_VERSION=11.4
COTURN_VERSION=4.6.2
SYNAPSE_ADMIN_VERSION=latest
```

## Services

### Synapse

Synapse listens on the Docker network and is routed through Nginx Proxy Manager.

- Public homeserver URL: `https://matrix.${DOMAIN}`
- Internal address: `http://synapse:8008`

### Element Web

- Client URL: `https://web.${DOMAIN}`

### Synapse Admin

- Admin URL: `https://admin.${DOMAIN}`

### Coturn

- STUN/TURN: `3478`
- TLS TURN: `5349`
- Relay port range: `49160-49200`

### Nginx Proxy Manager

- Admin UI: `http://SERVER_IP:81`
- Domains and SSL are configured through NPM

## Create an initial admin user

After the stack is running, create a Matrix account:

```bash
docker compose exec synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008
```

Then promote the user through the Synapse Admin UI or the admin API as needed.

## Useful Docker commands

```bash
docker compose up -d
docker compose logs -f synapse
docker compose logs -f npm
docker compose ps
docker compose down
docker compose down -v
```

## Security checklist

- Use a real domain and valid DNS entries
- Keep the NPM admin UI restricted to trusted IPs
- Use strong random secrets in `.env`
- Do not expose your homeserver directly without reverse proxying
- Prefer access lists and IP restrictions for the admin panel
- Keep Docker and images up to date

## Notes

The project uses a single bash entrypoint (`./setup.sh`) instead of a Makefile. This keeps setup and maintenance simple and shell-native.

## License

This project is provided as-is for self-hosted Matrix deployments.
