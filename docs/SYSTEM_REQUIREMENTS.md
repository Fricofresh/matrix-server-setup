# System Requirements

## Hardware Specifications

### Minimum Requirements

- CPU: 2 cores (4 threads)
- RAM: 4 GB
- Storage: 20 GB available space
- Network: public IPv4 address

### Recommended Specifications

- CPU: 4 cores (8 threads)
- RAM: 8 GB
- Storage: 50 GB available space
- Network: public IPv4 address

Storage needs grow with media uploads, message history, and bridge data. Monitor disk usage and adjust the volume size accordingly.

## Operating System

A modern Linux distribution with a current Docker Engine and the `docker compose` command. Examples of supported distributions:

- Ubuntu Server 22.04 LTS or newer
- Debian 12 (Bookworm) or newer
- Rocky Linux / AlmaLinux 9 or newer
- Other systemd-based Linux distributions with supported Docker packages

## Software Dependencies

### Required

- Docker Engine (current supported release)
- The `docker compose` command, v2.20 or newer (required for the `include` directive in `docker-compose.yml`)
- Root/sudo access (`setup.sh` re-runs itself with `sudo`)
- Bash and standard Linux utilities:
  - `awk`, `base64`, `dd`, `od`
- `git` to clone the repository (the installer only uses git for version comparison when available)

### Optional

- `openssl` for secret generation. If missing, `setup.sh` falls back to `/dev/urandom`.
- `jq` or `python3` for extra JSON/YAML validation in `./setup.sh validate`. Without them, JSON/YAML validation is skipped with a warning.
- `curl` or `dig` for verifying endpoints and DNS during setup.

`curl` and `wget` are not required on the host to run the installer.

## Network Requirements

- Public IPv4 address for clients and federation to reach the server. When Coturn is enabled, this public IPv4 address is also used as `external-ip=` in `turnserver.conf`.
- DNS records for `DOMAIN`, `matrix.DOMAIN`, `web.DOMAIN`, and `admin.DOMAIN` pointing at the server (see [DNS records](../README.md#dns-records)).
- Optional AAAA records only if the server has public IPv6 and Docker/NPM are configured for IPv6.
- Inbound firewall ports:
  - `80/tcp` — HTTP (ACME/Let's Encrypt and redirects)
  - `443/tcp` — HTTPS for clients, Element, Ketesa, and federation
  - If Coturn is enabled: `3478/tcp`, `3478/udp`, and `49160-49200/udp`
- Outbound access:
  - `443/tcp` for federation and bridge connections
  - Docker registry access for pulling images
- Do not expose port `8008` (Synapse) or the NPM admin port (`81`) to the internet.
- Port `8448` is not used by this stack; federation is delegated to `matrix.DOMAIN:443` through the well-known files.

If NPM is enabled, an external MySQL/MariaDB database must be reachable from the `npm` container. No database container is bundled for NPM.

## Database Requirements

- PostgreSQL is run by the stack using the image tag in `POSTGRES_VERSION` (pinned to major `19`). The data directory is initialized with `--encoding=UTF8 --locale=C`, which Synapse requires. Postgres major versions cannot share a data directory; see [PostgreSQL major upgrade (18 to 19)](POSTGRESQL_UPGRADE.md).
- Bridges use per-bridge SQLite databases under `bridges/<name>/`; they do not need a PostgreSQL database.
- NPM, when enabled, uses the external MySQL/MariaDB database configured by `NPM_DB_*`.

## Logging and Resource Usage

- Docker services use the `json-file` logging driver with rotation (`max-size: 10m`, `max-file: 3`).
- Synapse also writes a rotating log file (`/data/homeserver.log`, 100 MB per file, 10 backups); both are configured in `config/templates/log.config.template`.
- PostgreSQL runs with the default image configuration plus the required locale/encoding settings; this stack does not apply custom PostgreSQL performance tuning.

## Security Considerations

- Use a reverse proxy for TLS; do not expose Synapse port `8008` directly.
- Keep `.env` and secret-bearing configuration files at mode `600`.
- Registration is disabled by default; create users explicitly with `./setup.sh adduser`.
- Back up `.env`, `synapse-data/signing.key`, the database, and bridge data. No automated backup scripts are included.
- See [docs/SECURITY.md](SECURITY.md) and [Firewall](FIREWALL.md) for details.
