# Matrix Server Setup

A modern Docker-based Matrix deployment with:

- Synapse homeserver
- PostgreSQL database
- Element Web client
- Nginx Proxy Manager for TLS and reverse proxying
- Coturn for WebRTC voice/video
- Synapse Admin UI

This repository replaces the older manual volume-editing approach with a cleaner, more maintainable setup based on Docker Compose, mounted config files, and environment variables.

## Architecture

```text
Internet
  ├── 80/443 -> Nginx Proxy Manager
  │   ├── matrix.example.com -> Synapse:8008
  │   ├── web.example.com -> Element Web:80
  │   ├── admin.example.com -> Synapse Admin:80
  │   └── /.well-known/matrix/* -> NPM static config
  │
  └── 3478/5349/UDP -> Coturn
```

## Requirements

- Docker Engine
- Docker Compose v2 (`docker compose`)
- A public server or VPS with ports 80 and 443 open
- A valid domain with DNS records configured

Example DNS:

```text
example.com
matrix.example.com
web.example.com
admin.example.com
```

## Quick start

1. Clone the repo
2. Copy `.env.example` to `.env`
3. Update the values for your domain and secrets
4. Start the stack

```bash
git clone https://github.com/Fricofresh/matrix-server-setup.git
cd matrix-server-setup
cp .env.example .env
# edit .env

docker compose up -d
```

## Environment variables

The following variables are expected in `.env`:

```dotenv
DOMAIN=example.com
SERVER_IP=203.0.113.10
POSTGRES_PASSWORD=change-me
NPM_DB_PASSWORD=change-me
NPM_DB_ROOT_PASSWORD=change-me
TURN_SHARED_SECRET=change-me
```

## Services

### Synapse

Synapse runs on the Docker network and is exposed only through the proxy manager.

- Public homeserver URL: `https://matrix.${DOMAIN}`
- Internal listener: `http://synapse:8008`

### Element Web

- Client URL: `https://web.${DOMAIN}`

### Synapse Admin

- Admin URL: `https://admin.${DOMAIN}`

### Coturn

- STUN/TURN port: `3478`
- TLS TURN: `5349`
- Relay range: `49160-49200`

### Nginx Proxy Manager

- Admin UI: `http://<server-ip>:81`
- Proxy hosts and Let's Encrypt are configured from the NPM UI

## Create a Matrix admin user

After startup, create a user and then promote it if needed:

```bash
docker compose exec synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008
```

Then open the Synapse Admin UI and sign in with the user you created, or promote the account via the Synapse admin API.

## Useful commands

```bash
docker compose up -d

docker compose logs -f synapse
docker compose logs -f npm

docker compose down
docker compose down -v
```

## Security notes

- Use strong passwords and random secrets
- Avoid exposing the admin UI to the public without access restrictions
- Keep the docker network internal and route traffic through NPM only
- Do not use `latest` tags in production if you want deterministic upgrades

## Next improvements

This repo is intentionally a clean starting point. Follow-on improvements may include:

- automatic secret generation
- backup scripts for Postgres and NPM data
- health checks and restart policies
- optional SSO and OIDC integration
- GitHub Actions CI validation

## License

This project is provided as-is for self-hosting and local deployment experiments.
