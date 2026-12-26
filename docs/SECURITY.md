# Security

## Overview

This document describes the security model of this Matrix stack and recommended hardening steps for a production deployment.

## Network and Firewall

Only expose the ports needed by your reverse proxy and optional Coturn. The exact inbound rules depend on whether you use Nginx Proxy Manager or an external reverse proxy.

### Required Inbound Ports

| Port | Protocol | Purpose |
| --- | --- | --- |
| `80` | TCP | HTTP, used for ACME/Let's Encrypt HTTP-01 challenges and HTTP-to-HTTPS redirects |
| `443` | TCP | HTTPS for client access, the web client, admin UI, and federation |

### Optional Inbound Ports

| Port | Protocol | Purpose |
| --- | --- | --- |
| `3478` | TCP and UDP | Coturn STUN/TURN, only when `COTURN_ENABLED=true` |
| `49160-49200` | UDP | Coturn relay range, only when `COTURN_ENABLED=true` |

### Ports That Must Not Be Exposed

- **`8008` (TCP)** — Synapse's internal HTTP port. `docker-compose.yml` publishes `8008:8008`; block it at the firewall (or change the mapping to `127.0.0.1:8008:8008`) and route clients/federation through the reverse proxy on port `443`.
- **`8081`, `8082`, `8083` (TCP)** — Element, Ketesa, and the well-known service when `NPM_ENABLED=false`. These are intended to be localhost-only ports for an external reverse proxy on the same host. Their current Compose override maps them on the host without a `127.0.0.1:` prefix, so restrict them with the firewall or explicitly bind them to `127.0.0.1` in `config/compose/external-proxy.override.yml` (or the generated `docker-compose.override.yml`).
- **`81` (TCP)** — Nginx Proxy Manager admin UI. It is commented out in `compose-files/docker-compose.npm.yml` by default. If you enable it, restrict it to trusted IPs or use an SSH tunnel.

### Federation Port

Port `8448` is **not** required by this stack. The well-known file served at `https://DOMAIN/.well-known/matrix/server` delegates federation to `matrix.DOMAIN:443`, and Synapse's federation listener is reached through the reverse proxy on port `443`. No service in `docker-compose.yml` or `compose-files/` publishes port `8448`.

### Outbound Access

- Allow outbound HTTPS (`443/tcp`) for federation and package/image pulls.
- Bridges only need outbound HTTPS to their remote services; no inbound ports are required for bridges.
- Coturn needs its configured relay range available for outbound UDP if clients are behind restrictive NATs.

## TLS and Reverse Proxy

- Terminate TLS at Nginx Proxy Manager (`NPM_ENABLED=true`) or your own reverse proxy (`NPM_ENABLED=false`).
- Obtain valid certificates for `DOMAIN`, `matrix.DOMAIN`, `web.DOMAIN`, and `admin.DOMAIN`.
- Do not expose Synapse on port `8008` directly to the internet; always place it behind the reverse proxy on port `443`.
- Enable WebSockets on the `matrix.DOMAIN` proxy host and set `client_max_body_size 0;` so media uploads are not rejected.
- Preserve the `Content-Type: application/json` and `Access-Control-Allow-Origin: *` headers from the well-known service.
- If you use Cloudflare, keep `DOMAIN` and `matrix.DOMAIN` on "DNS only" (grey cloud); proxying can interfere with federation, WebSockets, and TURN.

See [Using an external reverse proxy](EXTERNAL_REVERSE_PROXY.md) and [Nginx Proxy Manager configuration](NGINX_PROXY_MANAGER.md).

## Secrets and Configuration Files

- `.env` contains database passwords, Synapse secrets, appservice tokens, and bridge pickle keys. It is created with mode `0600`; keep it that way and never commit it.
- Secret-bearing runtime files (for example `synapse-data/homeserver.yaml`, `turnserver.conf`, signing keys, and bridge registration files) are mode `600` and owned by the user the container runs as.
- Treat `BRIDGE_*_AS_TOKEN`, `BRIDGE_*_HS_TOKEN`, and `BRIDGE_DOUBLEPUPPET_*` as credentials: they grant appservice access to Synapse.
- `synapse-data/signing.key` is the server identity. Back it up and never replace it casually.
- Bridge pickle keys (`BRIDGE_<NAME>_PICKLE_KEY`) decrypt stored bridge encryption state. Do not lose or rotate them.
- `POSTGRES_PASSWORD` is rendered into `homeserver.yaml`. If you change it in `.env`, run `./setup.sh bootstrap` and recreate/update the database role accordingly.

## Authentication and Access Control

- Registration is disabled (`enable_registration: false`). Create users explicitly with `./setup.sh adduser`.
- The installer can create the first user; answer the prompt or run `adduser` afterwards.
- Synapse admin status and bridge admin status are separate:
  - Synapse admins are chosen when creating a user with `./setup.sh adduser`.
  - Bridge admins are listed in `BRIDGE_ADMIN_USERS` and get the mautrix `admin` permission on every enabled bridge. Manage them with `./setup.sh adduser` or `./setup.sh add-bridge-admin <user>`.
- NPM's default admin credentials (`admin@example.com` / `changeme`) must be changed immediately if you enable the admin UI.
- NPM requires an external MySQL/MariaDB database; secure that database and use a dedicated user for NPM.

## Bridge Security

- Enable only the bridges you actually need. Each enabled bridge stores a live remote-account session in `bridges/<name>/`.
- End-to-bridge encryption is enabled by default (`BRIDGE_E2BE_ENABLED=true`) and works alongside unencrypted rooms.
- Automatic double puppeting is disabled by default (`BRIDGE_DOUBLEPUPPET_ENABLED=false`). Enabling it creates a shared appservice that can act as local users' accounts; enable it only if you understand the implications.
- Back up `bridges/<name>/` and `.env` together so restored bridges keep their login sessions and can still decrypt stored sessions.
- See [docs/BRIDGES.md](BRIDGES.md) for configuration and login details.

## Container and Host Security

- The stack uses bind-mounted local directories under the installation directory rather than named volumes. Protect their permissions and ownership:
  - Synapse files: UID/GID `991`
  - Bridge files: UID/GID `1337`
  - Coturn config: UID/GID `65534`
- The `synapse-init` one-shot service runs as root only to fix `/data` ownership before Synapse starts. Do not remove it unless you manage ownership yourself.
- Containers use `restart: unless-stopped`, healthchecks where available, and Docker's `json-file` logging driver with rotation (`max-size: 10m`, `max-file: 3`).
- Keep Docker Engine (including the `docker compose` command) and pinned container images up to date. Pull updated images deliberately and review changes before restarting.
- Container images are not automatically scanned or hardened with read-only root filesystems or capability drops by this stack. Apply additional Docker/host hardening if your threat model requires it.

## Backups and Recovery

- This repository does not provide automated backup scripts. Back up the database, `.env`, `config/generated/`, and the bind-mounted data directories yourself; see [Backups](BACKUPS.md) and [docs/MAINTENANCE.md](MAINTENANCE.md).
- Test restores and keep an offline copy of `.env` and `synapse-data/signing.key`.
- Encrypt backups at rest and restrict access to them.

## Monitoring and Maintenance

- Monitor container health and logs (`./setup.sh ps`, `./setup.sh logs`, `sudo docker compose logs -f <service>`).
- Run `./setup.sh validate` and `./setup.sh check` after configuration changes.
- Review firewall rules after enabling or disabling NPM or Coturn.
- Apply host OS and Docker security updates regularly.
