# Firewall

## Required Ports

Allow at least:

```text
80/tcp
443/tcp
```

- `80/tcp` is used for ACME/Let's Encrypt HTTP-01 challenges and HTTP-to-HTTPS redirects.
- `443/tcp` is used for HTTPS client access, the web client, the admin UI, and federation.

## Optional Ports (Coturn)

If Coturn is enabled, also allow:

```text
3478/tcp
3478/udp
49160-49200/udp
```

## Ports to Keep Private

Do not expose these ports to the internet:

- `8008` — Synapse's HTTP port. Route clients and federation through the reverse proxy on port 443.
- `81` — Nginx Proxy Manager admin UI, if you enable it temporarily.
- `8081`, `8082`, `8083` — Element, Ketesa, and the well-known service when NPM is disabled; these are intended for a reverse proxy on the same host.

## Federation Port

Port `8448` is not required by this stack. Federation discovery uses `https://DOMAIN/.well-known/matrix/server`, which delegates to `matrix.DOMAIN:443`. Bridges do not need inbound firewall rules; they only need outbound HTTPS access.

## Related Documentation

- [External Reverse Proxy](EXTERNAL_REVERSE_PROXY.md) — host port mappings
- [Nginx Proxy Manager Configuration](NGINX_PROXY_MANAGER.md) — proxy hosts and admin UI exposure
- [Security](SECURITY.md) — full security guidance
- [DNS Records](../README.md#dns-records) — records and TLS prerequisites
