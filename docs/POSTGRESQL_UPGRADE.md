# PostgreSQL Major Upgrade (18 to 19)

PostgreSQL 18+ Docker images store the data directory in a major-specific subdirectory (`PGDATA=/var/lib/postgresql/<major>/docker`). The Compose file mounts the parent directory, `./postgres-data:/var/lib/postgresql`, so a fresh install with `POSTGRES_VERSION=19` stores its cluster at `postgres-data/19/docker`.

A data directory initialized by PostgreSQL 18 cannot be read by PostgreSQL 19, and the image entrypoint refuses to start when it detects data at the old path:

> Error: in 18+, these Docker images are configured to store database data in a format which is compatible with pg_ctlcluster ... Counter to that, there appears to be PostgreSQL data in: /var/lib/postgresql/18/docker

Upgrades between majors require `pg_upgrade` or dump/restore; changing the image tag alone is not enough. This stack uses dump/restore because the bundled `synapse` database is small (bridges use SQLite).

## Check Whether Your Data Directory Needs Migrating

```bash
# Old layout: prints a major such as "18" (needs migration)
sudo cat postgres-data/PG_VERSION
# New layout: no such file; the cluster lives at postgres-data/<major>/docker
sudo ls postgres-data
```

If your `docker-compose.yml` still mounts `./postgres-data:/var/lib/postgresql/18/docker`, update it to `./postgres-data:/var/lib/postgresql` first, then migrate.

## Migrate an 18 Data Directory to 19

Run these commands from the installation directory; prefix `docker compose` with `sudo` if you normally use `./setup.sh`.

1. Make sure `.env` pins the new major: `POSTGRES_VERSION=19`.

2. Stop the stack and dump the old cluster with a temporary `postgres:18` container:

   ```bash
   sudo ./setup.sh down

   docker run --rm -d --name postgres18-tmp \
     -v ./postgres-data:/var/lib/postgresql/18/docker \
     postgres:18

   docker exec postgres18-tmp \
     pg_dumpall -U synapse --no-role-passwords > postgres-18-full.sql

   docker stop postgres18-tmp
   ```

   `--no-role-passwords` matters: the fresh 19 cluster gets the `synapse` role password from `POSTGRES_PASSWORD` in `.env`, and `homeserver.yaml` is rendered from the same value.

3. Move the old data aside and let the 19 image initialize a fresh cluster:

   ```bash
   sudo mv postgres-data postgres-data-18
   sudo docker compose up -d postgres
   ```

   Wait for the `postgres` healthcheck to pass (`sudo docker compose ps`).

4. Restore the dump. "Already exists" errors for the `synapse` role and database are benign (the fresh cluster already has both); anything else is a real failure:

   ```bash
   sudo docker compose exec -T postgres \
     psql -U synapse -d postgres < postgres-18-full.sql
   ```

5. Verify before deleting anything:

   ```bash
   sudo docker compose exec postgres psql -U synapse -d synapse -tAc \
     "select count(*) from users"
   sudo docker compose exec postgres psql -U synapse -d synapse -c '\dt'
   sudo docker compose exec postgres psql -U synapse -d synapse -tAc \
     "select datcollate, datctype from pg_database where datname='synapse'"
   ```

   `datcollate` and `datctype` must be `C` for Synapse. Start the stack and confirm Synapse is healthy:

   ```bash
   sudo ./setup.sh up
   sudo ./setup.sh ps
   sudo docker compose logs -f synapse
   ```

6. Only after verification, remove the old data and dump:

   ```bash
   sudo rm -rf postgres-data-18 postgres-18-full.sql
   ```

   To roll back instead: `sudo ./setup.sh down`, `sudo mv postgres-data-18 postgres-data`, set `POSTGRES_VERSION=18` in `.env`, and run `sudo ./setup.sh up`.

If `postgres` refuses to start with the error above but you have no data to preserve, you can instead stop the stack, remove `postgres-data/`, and run `sudo ./setup.sh up` to initialize a fresh cluster with the required `C` locale. This deletes all Matrix data.

## Related Documentation

- [Backups](BACKUPS.md) — what to save before major changes
- [Configuration](CONFIGURATION.md) — `POSTGRES_VERSION` and other image versions
- [Troubleshooting](TROUBLESHOOTING.md) — database error diagnostics
