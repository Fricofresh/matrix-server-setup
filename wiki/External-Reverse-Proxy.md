# External Reverse Proxy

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

## See also

- [DNS Records](DNS-Records) — records and TLS prerequisites
- [Nginx Proxy Manager](Nginx-Proxy-Manager) — the bundled alternative
- [README](https://github.com/Fricofresh/matrix-server-setup#compose-file-layout) — Compose file layout and override template
