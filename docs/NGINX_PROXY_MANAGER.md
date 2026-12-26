# Nginx Proxy Manager Configuration

This guide applies when `NPM_ENABLED=true`. If you use your own reverse proxy, see [Using an external reverse proxy](EXTERNAL_REVERSE_PROXY.md).

## Proxy Hosts

Create these proxy hosts in the NPM UI and request a TLS certificate for each hostname:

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

## NPM Admin UI (optional)

The NPM admin UI port (`81`) is commented out in `compose-files/docker-compose.npm.yml` by default. To use it:

1. Uncomment `- "81:81"` in the `npm` service.
2. Run `sudo ./setup.sh up`.
3. Open `http://SERVER_IP:81` and change the default `admin@example.com` / `changeme` credentials immediately.
4. Restrict port 81 to trusted IPs, or disable it again when finished.

## Related Documentation

- [External Reverse Proxy](EXTERNAL_REVERSE_PROXY.md) — use an existing reverse proxy instead of NPM
- [Firewall](FIREWALL.md) — required ports and ports to keep private
- [DNS Records](../README.md#dns-records) — hostnames and TLS prerequisites
- [Configuration](CONFIGURATION.md) — `NPM_*` environment variables
