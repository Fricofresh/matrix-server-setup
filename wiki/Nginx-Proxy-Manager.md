# Nginx Proxy Manager

This guide applies when `NPM_ENABLED=true`. NPM requires a reachable external MySQL/MariaDB database (`NPM_DB_HOST`); the stack does not run one for it. If you use your own reverse proxy instead, see [External Reverse Proxy](External-Reverse-Proxy).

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

## NPM admin UI (optional)

The NPM admin UI port (`81`) is commented out in `compose-files/docker-compose.npm.yml` by default. To use it:

1. Uncomment `- "81:81"` in the `npm` service.
2. Run `./setup.sh up`.
3. Open `http://SERVER_IP:81`.
4. Change the default `admin@example.com` / `changeme` credentials immediately.
5. Prefer keeping the port disabled again (and use a firewall/SSH tunnel) when you are done.

## See also

- [DNS Records](DNS-Records) — the hostnames above must resolve before NPM can issue certificates
- [README](https://github.com/Fricofresh/matrix-server-setup#services) — service overview and `.env` values
