# Database Migration

`scripts/pg_insert_migrate.sh` is a standalone helper for moving an existing PostgreSQL-based Synapse/bridge installation onto this stack. It is not required for a fresh install, for upgrades, or for normal backups — use [Backups](Backups) for those. `setup.sh` never calls this script.

The helper exports each database as schema plus `INSERT` statements, loads it into an empty database, resets sequence values afterwards, and also writes a `pg_dump -Fc` copy as a fallback.

## When to use it

Only when the old host stores Synapse and its bridges in PostgreSQL databases such as `matrix`, `signal`, `telegram`, and `whatsapp`, and you want to keep that data. A stock install of this stack uses a single `synapse` database and SQLite bridge databases, so none of this runs automatically.

## Export on the old host

Stop Synapse and all bridges first so the dumps share a consistent state:

```bash
docker compose stop synapse bridge-telegram bridge-whatsapp bridge-signal
# If they run as system services instead:
# systemctl stop matrix-synapse mautrix-telegram mautrix-whatsapp mautrix-signal

export PGHOST=127.0.0.1 PGPORT=5432 PGUSER=postgres PGPASSWORD='...'
./scripts/pg_insert_migrate.sh export ./pg-inserts
```

The script needs `psql` and `pg_dump` on the old host. If they are only available inside the PostgreSQL container, run the script there or mount the output directory into that container.

## Import on the new host

Create empty target databases first. The script refuses to import into a database that already contains tables, so do not start Synapse on the new host before the import:

```bash
docker compose up -d postgres

docker compose cp scripts/pg_insert_migrate.sh postgres:/tmp/
docker compose cp ./pg-inserts postgres:/tmp/pg-inserts

docker compose exec -T postgres createdb -U synapse matrix
docker compose exec -T postgres createdb -U synapse signal
docker compose exec -T postgres createdb -U synapse telegram
docker compose exec -T postgres createdb -U synapse whatsapp

docker compose exec -T -e PGUSER=synapse \
  -e DB_MAP="matrix:synapse signal:signal telegram:telegram whatsapp:whatsapp" \
  postgres bash /tmp/pg_insert_migrate.sh import /tmp/pg-inserts
```

`DB_MAP` is optional and maps each source database to a target database. Without it, both sides must use the same name. Dump files are named after the source database, so the mapping only matters at import time.

Run the import as a superuser (the default `synapse` role of the bundled image is one) because it temporarily disables foreign-key and trigger checks.

## Notes and limits

- Use `DB_MAP="source:target ..."` when a database is named differently on the new host. For example, this stack names the Synapse database `synapse`, so `DB_MAP="matrix:synapse"` imports `matrix` into `synapse`. Entries are independent, so bridges can keep their names: `DB_MAP="matrix:synapse signal:signal telegram:telegram whatsapp:whatsapp"`. `DBS` remains the shorthand when source and target names are identical.
- The old schema is applied as-is. Do not let the new Synapse version create its schema first, or the restored `schema_version` rows will no longer match the tables. Synapse applies any remaining migrations on first start.
- The generated bridge config uses SQLite. To keep the imported `signal`/`telegram`/`whatsapp` data, set each bridge's `database` block to `type: postgres` with a matching `uri`. Remember that `./setup.sh bootstrap` re-renders `bridges/<name>/config.yaml` from the template, so persist the change there (see [Custom configuration](https://github.com/Fricofresh/matrix-server-setup#custom-configuration)).
- The database is only part of the state. Copy `synapse-data/signing.key` (the server identity), `synapse-data/media_store/`, `.env`, and the bridge session files as well. Keep the old server running until the new one is verified.
- `pg_dump` from the August 2025 PostgreSQL releases onwards emits `\restrict`/`\unrestrict`, which older `psql` clients reject with `invalid command \restrict`. The importer strips these meta-commands automatically, so it works with any client; set `SANITIZE_RESTRICT=0` to keep them. With the default `POSTGRES_VERSION=latest` the bundled client is new enough and does not need this, but it matters if you pin an older image such as `16.4`.
- `POSTGRES_VERSION=latest` follows the newest PostgreSQL major. If `postgres-data/` was already initialized by an older major, the container will refuse to start. For a migration the target database is empty anyway: stop the stack, remove `postgres-data/`, and let the current image initialize it. Pin a specific version if you need to keep an existing data directory.
