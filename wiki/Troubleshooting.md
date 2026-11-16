# Troubleshooting

## A bridge does not start or does not respond

Check the bridge log first:

```bash
./setup.sh bridge-logs <name>
./setup.sh bridges
```

Common causes:

- **Telegram:** `BRIDGE_TELEGRAM_API_ID`/`BRIDGE_TELEGRAM_API_HASH` are missing or the API ID is not numeric. Set them in `.env` and run `./setup.sh bridge-enable telegram`.
- **Synapse cannot reach the bridge:** confirm the bridge container is running and that its registration is listed in `synapse-data/homeserver.yaml` under `app_service_config_files`. Run `./setup.sh bootstrap` after changing bridge settings.
- **Bridge generates a default config or says "Didn't find a registration file":** the container is not mounting `bridges/<name>/`. Files in `compose-files/` must use `../bridges/<name>:/data`, because Compose resolves relative paths against the included file's directory. Run `./setup.sh check` after changing Compose files.
- **Login session lost after moving data:** restore the whole `bridges/<name>/` directory, not just `config.yaml`; the SQLite database stores the remote login and encryption state.
- **Container was disabled:** `./setup.sh bridge-disable <name>` also removes the container. Re-enable it with `./setup.sh bridge-enable <name>`; the data directory is kept.

## Synapse fails with "Database has incorrect collation"

Synapse requires PostgreSQL to use the `C` collation, but PostgreSQL only
applies the locale when it initialises the data directory. If `postgres-data/`
was created before the `POSTGRES_INITDB_ARGS` setting was added to
`docker-compose.yml`, it stays on the old locale.

For a fresh installation without data, recreate the database directory:

```bash
sudo ./setup.sh down
sudo rm -rf postgres-data
sudo ./setup.sh up
```

This deletes all Matrix data. If the server already contains data, dump the
database first, recreate it with `LC_COLLATE='C' LC_CTYPE='C'`, and restore the
dump instead.

## See also

- [Matrix Bridges](Matrix-Bridges) — bridge setup and login
- [Backups](Backups) — what to save before recreating `postgres-data/`
- [Database Migration](Database-Migration) — moving data between hosts
