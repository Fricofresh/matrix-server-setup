# Matrix Server Setup Wiki

Detailed guides for [matrix-server-setup](https://github.com/Fricofresh/matrix-server-setup). The [README](https://github.com/Fricofresh/matrix-server-setup#readme) covers installation, commands, and the core configuration.

## Guides

- [DNS Records](DNS-Records) — required records, SRV delegation, example zone, verification
- [Nginx Proxy Manager](Nginx-Proxy-Manager) — proxy hosts, WebSocket and upload settings, admin UI
- [External Reverse Proxy](External-Reverse-Proxy) — localhost ports, container routing, headers
- [Matrix Bridges](Matrix-Bridges) — generated files, double puppeting, bridge admins, logins
- [Firewall](Firewall) — ports for the core stack, Coturn, and NPM
- [Backups](Backups) — database dump, paths, ownership, restore notes
- [Database Migration](Database-Migration) — moving a PostgreSQL-based installation onto this stack
- [Troubleshooting](Troubleshooting) — bridge failures and the PostgreSQL collation error

---

These pages are maintained in the [`wiki/` directory](https://github.com/Fricofresh/matrix-server-setup/tree/main/wiki) of the repository. Run `scripts/publish-wiki.sh` to copy them to the GitHub wiki.
