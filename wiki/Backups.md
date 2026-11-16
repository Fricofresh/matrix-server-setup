# Backups

Back up the database, `.env`, and the bind-mounted data directories:

```bash
docker compose exec -T postgres pg_dump -U synapse synapse > synapse.sql
```

Important paths:

- `postgres-data/` — PostgreSQL data directory
- `synapse-data/` — Synapse config, signing key, media store, and bridge registrations
- `bridges/` — bridge configs, login sessions, and SQLite databases (only when bridges are enabled)
- `npm/data/` and `npm/letsencrypt/` — only when NPM is enabled
- `.env` and `config/generated/` — secrets and rendered configuration

Copy the project directory or these paths with a tool that preserves permissions and ownership (for example `rsync -a` or `tar`). The Synapse files are owned by UID 991, the bridge data is owned by UID 1337, and the signing key must be kept: replacing it changes the server identity. Back up `bridges/` together with the rest of the data so a restored bridge keeps its login session and message history.

## See also

- [Database Migration](Database-Migration) — moving an existing installation instead of restoring a backup
- [Troubleshooting](Troubleshooting) — common restore problems
