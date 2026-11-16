# DNS Records

Create the DNS records before running the installer. Replace `DOMAIN` with your base domain (for example `example.com`) and `SERVER_IP` with the public IPv4 address of the server. All hostnames point at the same server; the reverse proxy routes each one to the correct container based on the `Host` header.

| Type | Name | Value | Required | Purpose |
| --- | --- | --- | --- | --- |
| `A` | `DOMAIN` | `SERVER_IP` | Yes | Federation discovery files at `/.well-known/matrix/*` |
| `A` | `matrix.DOMAIN` | `SERVER_IP` | Yes | Synapse client/federation API (port 443); also TURN (port 3478) when Coturn is enabled |
| `A` | `web.DOMAIN` | `SERVER_IP` | Yes | Element Web |
| `A` | `admin.DOMAIN` | `SERVER_IP` | Yes | Ketesa admin UI |
| `AAAA` | same names as above | Public IPv6 address | Only if the server has IPv6 | IPv6 clients, if NPM and Docker are configured for IPv6 |
| `SRV` | `_matrix-fed._tcp.DOMAIN` | `10 0 443 matrix.DOMAIN.` | Optional | Federation discovery without `/.well-known` |

Example zone file (TTL `3600`):

```bind
; Replace SERVER_IP with the public IPv4 address of your server.
$ORIGIN example.com.
@                     IN A     SERVER_IP
matrix                IN A     SERVER_IP
web                   IN A     SERVER_IP
admin                 IN A     SERVER_IP

; Optional: federation discovery without the well-known file.
_matrix-fed._tcp      IN SRV   10 0 443 matrix.example.com.
; Older homeservers may still query the legacy record name.
_matrix._tcp          IN SRV   10 0 443 matrix.example.com.
```

## Notes

- **No separate `turn.DOMAIN` record is needed.** When Coturn is enabled, it uses `matrix.DOMAIN` with `realm=matrix.DOMAIN` and advertises `turn:matrix.DOMAIN:3478` in the generated Synapse config.
- **TLS certificates depend on DNS.** If you use Nginx Proxy Manager, it issues certificates over HTTP-01, so all four names must resolve to the server and ports 80/443 must be reachable before you request a certificate. With an external reverse proxy, obtain the certificates there instead.
- **Keep the records public.** The well-known files and Synapse must be reachable from the internet for federation. If you use Cloudflare, use "DNS only" (grey cloud) for `DOMAIN` and `matrix.DOMAIN`; the proxy mode can interfere with federation, WebSockets, and TURN.
- **The SRV record only covers federation.** Element and other clients still look up `https://DOMAIN/.well-known/matrix/client`, so keep the `DOMAIN` proxy host and well-known service running even when you use SRV delegation.
- **A wildcard record (`*.DOMAIN`) is optional.** It can replace the three subdomain `A` records, but certificates still have to be requested for each hostname (or a wildcard certificate issued via DNS-01).
- **Reverse DNS (PTR) is not required** for this stack.

## Verify

```bash
dig +short DOMAIN
dig +short matrix.DOMAIN
dig +short web.DOMAIN
dig +short admin.DOMAIN
dig +short _matrix-fed._tcp.DOMAIN SRV   # only if you created the SRV record
```

Federation discovery is also described in the [README](https://github.com/Fricofresh/matrix-server-setup#federation).
