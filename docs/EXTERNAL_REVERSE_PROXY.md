# Using an External Reverse Proxy

Set `NPM_ENABLED=false` (the default) when another reverse proxy already owns ports 80 and 443. The stack then runs Synapse, PostgreSQL, Element, Ketesa, and the well-known service without starting NPM.

## Routing

Route these hostnames to the Matrix services:

| Source host | Upstream (host port) | Notes |
| --- | --- | --- |
| `DOMAIN` | `127.0.0.1:8083` | Serves `/.well-known/matrix/server` and `/.well-known/matrix/client` |
| `matrix.DOMAIN` | `127.0.0.1:8008` | Enable WebSockets; set `client_max_body_size 0;` for media uploads |
| `web.DOMAIN` | `127.0.0.1:8081` | Element Web |
| `admin.DOMAIN` | `127.0.0.1:8082` | Ketesa admin UI |

When `NPM_ENABLED` is not `true`, `setup.sh` generates `docker-compose.override.yml` from `config/compose/external-proxy.override.yml`. Compose auto-loads that file, so after running `./setup.sh` once you can start the stack with plain `docker compose up -d`. The override publishes Element, Ketesa, and the well-known service using the host ports above. They are intended to be localhost-only for a reverse proxy on the same host, but the current override maps the ports without a `127.0.0.1:` prefix; restrict them with a firewall or add the prefix in `config/compose/external-proxy.override.yml` (and regenerate the override). Synapse is published on host port `8008`; block port 8008 from the internet at the firewall and reach it through the reverse proxy on port 443.

## Localhost Ports

The localhost ports are configurable in `.env` if they conflict with something else:

| Variable | Default | Service |
| --- | --- | --- |
| `WELLKNOWN_PORT` | `8083` | `well-known` |
| `ELEMENT_PORT` | `8081` | Element Web |
| `KETESA_PORT` | `8082` | Ketesa admin UI |

If the reverse proxy itself runs in a container on the same Docker host, attach it to the Compose network (`matrix_matrix` by default) and forward to `well-known:80`, `synapse:8008`, `element:80`, and `ketesa:8080` instead.

Keep the published ports restricted to `127.0.0.1` (or blocked by the firewall) so they are not reachable from the internet. The well-known service sends `Content-Type: application/json` and `Access-Control-Allow-Origin: *`; make sure your proxy preserves those response headers.

If you enable NPM later, run `./setup.sh bootstrap` (or `./setup.sh up`) so the override file is removed. When NPM is enabled, use `./setup.sh up` because NPM runs behind a Compose profile.

## Related Documentation

- [Nginx Proxy Manager Configuration](NGINX_PROXY_MANAGER.md) — the optional bundled reverse proxy
- [Firewall](FIREWALL.md) — required ports and ports to keep private
- [Configuration](CONFIGURATION.md) — `NPM_ENABLED`, `ELEMENT_PORT`, `KETESA_PORT`, and `WELLKNOWN_PORT`
