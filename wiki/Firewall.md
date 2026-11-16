# Firewall

Allow at least:

```text
80/tcp
443/tcp
```

If Coturn is enabled, also allow:

```text
3478/tcp
3478/udp
49160-49200/udp
```

The NPM admin port `81` should not be open to the internet. Bridges do not require any inbound firewall rules; they only need outbound HTTPS access.

## See also

- [DNS Records](DNS-Records) — records and ports needed before requesting TLS certificates
- [Nginx Proxy Manager](Nginx-Proxy-Manager) — admin UI exposure
- [README](https://github.com/Fricofresh/matrix-server-setup#requirements) — deployment requirements
