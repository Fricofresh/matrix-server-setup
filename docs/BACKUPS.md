# Backups

This repository does not create automated backups. Back up the database, `.env`, and the bind-mounted data directories yourself:

```bash
sudo docker compose exec -T postgres pg_dump -U synapse synapse > synapse.sql
```

## Important Paths

Paths are relative to the installation directory:

- `postgres-data/` — PostgreSQL data directory
- `synapse-data/` — Synapse config, signing key, media store, and bridge registrations
- `bridges/` — bridge configs, login sessions, and SQLite databases (only when bridges are enabled)
- `npm/data/` and `npm/letsencrypt/` — only when NPM is enabled
- `coturn/` — only when Coturn is enabled
- `.env` and `config/generated/` — secrets and rendered configuration

Copy these paths with a tool that preserves permissions and ownership (for example `rsync -a` or `tar`). Synapse files are owned by UID 991, bridge data by UID 1337, and Coturn's config by UID 65534. The signing key must be kept: replacing it changes the server identity. Back up `bridges/` together with the rest of the data so a restored bridge keeps its login session and message history, and keep the bridge pickle keys from `.env` so encrypted sessions can still be decrypted.

## Restore

Stop the stack, restore the files and their ownership, then start it again with `./setup.sh up`. Restore `bridges/<name>/` completely, not only `config.yaml`.

## Related Documentation

- [Maintenance](MAINTENANCE.md) — service management, updates, and user administration
- [PostgreSQL Major Upgrade (18 to 19)](POSTGRESQL_UPGRADE.md) — dump/restore procedure for major upgrades
- [Security](SECURITY.md) — secrets and file ownership guidance
