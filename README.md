# Matrix Server Setup

A self-hosted Matrix stack deployed with Docker and `docker compose`: Synapse, PostgreSQL, Element Web, Ketesa (the successor to Synapse Admin), a small `well-known` service for federation discovery, optional Coturn, optional Matrix bridges, and optional Nginx Proxy Manager (NPM).

NPM requires an external MySQL/MariaDB database (no database container is bundled). It is disabled by default so you can use an existing reverse proxy instead.

> **Notice:** This repository was almost completly created with AI. Not every script and configuration file is has been reviewed, so use with your own risk.

## Documentation

For complete documentation, please see the [Wiki](https://github.com/Fricofresh/matrix-server-setup/wiki).

## Requirements

- A Linux server with Docker Engine and the `docker compose` command (v2.20 or newer; the Compose files use the `include` directive).
- Root/sudo access. `setup.sh` re-runs itself with `sudo`.
- A public IPv4 address and a domain name pointing at the server (see [DNS records](#dns-records)).
- Inbound ports `80/tcp` and `443/tcp` open in the firewall.
- If Coturn is enabled: inbound `3478/tcp`, `3478/udp`, and `49160-49200/udp`.
- If NPM is enabled: an external MySQL/MariaDB database reachable from the `npm` container.
- If the Telegram bridge is enabled: an API ID and API hash from <https://my.telegram.org/apps>.
- Standard Linux utilities (`awk`, `base64`, `dd`, `od`). `openssl` is optional (secret generation falls back to `/dev/urandom`). `jq` or `python3` are optional for extra JSON/YAML validation.

## Quick start

```bash
git clone https://github.com/Fricofresh/matrix-server-setup.git
cd matrix-server-setup
./setup.sh
```

The guided installer:

1. Checks Docker and `docker compose`.
2. Asks for an installation subdirectory under `/opt/` (default: `/opt/matrix-server`) and copies the stack files there.
3. Asks for the base domain and the server timezone.
4. Asks whether to enable Coturn (default: **No**). If enabled, asks for the public IPv4 address used as `external-ip=` in `turnserver.conf`.
5. Asks whether to enable Nginx Proxy Manager (default: **No**). If enabled, asks for the host of an external MySQL/MariaDB database.
6. Asks whether to enable each optional bridge (default: **No**). If Telegram is enabled, asks for its API ID and API hash.
7. Writes `.env` with mode `0600` and random secrets.
8. Renders the Synapse, Element, Ketesa, well-known, and optional Coturn/bridge configuration, validates it, and starts the stack.
9. On a fresh installation, offers to create the first Matrix user with `./setup.sh adduser`.

After installation, run commands from the installation directory (usually `/opt/matrix-server`). For example:

```bash
cd /opt/matrix-server
./setup.sh ps
```

You can also run only individual steps:

```bash
./setup.sh init       # create .env interactively
./setup.sh bootstrap  # render configuration from .env
./setup.sh validate   # validate .env and generated configuration
./setup.sh check      # validate the Compose configuration
./setup.sh up         # bootstrap, validate, and start/update the stack
```

Detailed instructions are available on the [Wiki](https://github.com/Fricofresh/matrix-server-setup/wiki).

## DNS records

Create these DNS records before requesting TLS certificates or starting federation. Replace `DOMAIN` with your base domain (for example `example.com`) and `SERVER_IP` with the server's public IPv4 address:

| Type   | Name                      | Value                     | Required                    | Purpose                                                                            |
| ------ | ------------------------- | ------------------------- | --------------------------- | ---------------------------------------------------------------------------------- |
| `A`    | `DOMAIN`                  | `SERVER_IP`               | Yes                         | Serves `/.well-known/matrix/*` for client and federation discovery                 |
| `A`    | `matrix.DOMAIN`           | `SERVER_IP`               | Yes                         | Synapse client/federation API (via HTTPS on 443); also TURN when Coturn is enabled |
| `A`    | `web.DOMAIN`              | `SERVER_IP`               | Yes                         | Element Web                                                                        |
| `A`    | `admin.DOMAIN`            | `SERVER_IP`               | Yes                         | Ketesa admin UI                                                                    |
| `AAAA` | same names                | Public IPv6 address       | Only if the server has IPv6 | IPv6 access (if NPM/firewall are configured for IPv6)                              |
| `SRV`  | `_matrix-fed._tcp.DOMAIN` | `10 0 443 matrix.DOMAIN.` | Optional                    | Federation discovery without `/.well-known/matrix/server`                          |

Example zone file:

```bind
$ORIGIN example.com.
@                 IN A     SERVER_IP
matrix            IN A     SERVER_IP
web               IN A     SERVER_IP
admin             IN A     SERVER_IP

; Optional federation records:
_matrix-fed._tcp  IN SRV   10 0 443 matrix.example.com.
_matrix._tcp      IN SRV   10 0 443 matrix.example.com.   ; legacy name
```

Notes:

- No separate `turn.DOMAIN` record is needed. When Coturn is enabled it uses `matrix.DOMAIN` (`turn:matrix.DOMAIN:3478`).
- TLS certificates depend on DNS. NPM issues certificates over HTTP-01, so all hostnames must resolve to the server and ports 80/443 must be reachable before requesting a certificate.
- Keep the records public. If you use Cloudflare, use "DNS only" (grey cloud) for `DOMAIN` and `matrix.DOMAIN`; proxying can interfere with federation, WebSockets, and TURN.
- The SRV record only covers federation. Clients still fetch `https://DOMAIN/.well-known/matrix/client`, so keep the `DOMAIN` proxy host and well-known service running.
- A wildcard `*.DOMAIN` record can replace the subdomain A records, but certificates still need to be issued for each hostname (or as a wildcard certificate via DNS-01).

Verify the records:

```bash
dig +short DOMAIN
dig +short matrix.DOMAIN
dig +short web.DOMAIN
dig +short admin.DOMAIN
```

## Commands

```bash
./setup.sh install          # guided setup: copy to /opt, generate config, validate, start
./setup.sh sync             # review and copy repository updates into an existing installation
./setup.sh init             # create .env interactively with random secrets
./setup.sh bootstrap        # generate runtime configuration from .env
./setup.sh validate         # validate .env and generated configuration
./setup.sh check            # validate Compose configuration
./setup.sh up               # bootstrap, validate, and start the stack
./setup.sh down             # stop the stack
./setup.sh logs             # follow logs from all services
./setup.sh ps               # show container status
./setup.sh shell-synapse    # open a shell in the Synapse container
./setup.sh shell-npm        # open a shell in the Nginx Proxy Manager container (NPM must be enabled)
./setup.sh adduser          # create a Matrix user (optionally Synapse/bridge admin)
./setup.sh add-bridge-admin USER  # grant bridge admin permission to an existing user
./setup.sh bridges          # show bridge status and management commands
./setup.sh bridge-enable NAME     # enable, configure, and start a bridge
./setup.sh bridge-disable NAME    # disable a bridge and remove its container (data is kept)
./setup.sh bridge-logs NAME       # follow a bridge container's logs
./setup.sh help             # show all commands
./setup.sh help-synapse     # show Synapse command help
```

Bridge names are `telegram`, `whatsapp`, `signal`, `slack`, and `irc`. `./setup.sh bridge-status` is an alias for `./setup.sh bridges`.

## License

MIT License - See LICENSE file.