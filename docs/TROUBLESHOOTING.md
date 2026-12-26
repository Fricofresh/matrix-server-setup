# Troubleshooting Guide

Run commands from the installation directory (usually `/opt/matrix-server`). `setup.sh` runs `docker compose` as root; prefix manual `docker compose` commands with `sudo` if your user is not in the `docker` group.

## Common Issues and Solutions

### Connection Problems

**Issue:** Unable to connect to the Matrix server

**Cause:** DNS, firewall, or reverse proxy configuration issues

**Solution:**

1. Verify DNS records for `DOMAIN`, `matrix.DOMAIN`, `web.DOMAIN`, and `admin.DOMAIN` point to the server's public IPv4 address. See [DNS records](../README.md#dns-records).
2. Confirm ports `80/tcp` and `443/tcp` are open in the firewall and forwarded correctly. Port `8448` is not required; port `8008` should be blocked from the internet and reached through the reverse proxy.
3. Check that the reverse proxy (NPM or external) routes each hostname to the correct service and has valid TLS certificates.
4. Verify the containers are running with `./setup.sh ps`.
5. Check `./setup.sh logs` or `sudo docker compose logs -f synapse` for errors.

### Federation Problems

**Issue:** Federation does not work

**Cause:** Well-known files are not reachable, DNS is incorrect, or ports are blocked

**Solution:**

```bash
curl https://DOMAIN/.well-known/matrix/server
curl https://DOMAIN/.well-known/matrix/client
```

Both should return JSON. Confirm `https://DOMAIN/.well-known/matrix/server` advertises `matrix.DOMAIN:443`, and that `matrix.DOMAIN` is reachable on port `443` from the internet. No separate port `8448` rule or SRV record is required, although an optional `_matrix-fed._tcp` SRV record is supported.

### Bridge Failures

**Issue:** A bridge is not connecting or not responding

**Cause:** Missing credentials, bridge container stopped, configuration not regenerated, or lost session data

**Solution:**

1. Check the bridge log and status:

   ```bash
   ./setup.sh bridges
   ./setup.sh bridge-logs <name>
   ```

2. **Telegram:** Verify `BRIDGE_TELEGRAM_API_ID` is numeric and `BRIDGE_TELEGRAM_API_HASH` is set in `.env`. Set them and run `./setup.sh bridge-enable telegram` (or `./setup.sh bootstrap` and restart the bridge).
3. **Synapse cannot reach the bridge:** Confirm the bridge container is running and its registration is listed in `synapse-data/homeserver.yaml` under `app_service_config_files`. Run `./setup.sh bootstrap` after changing bridge settings.
4. **Bridge generates a default config or cannot find its registration file:** Confirm `bridges/<name>/` exists and is mounted at `/data` in the bridge container. The Compose files under `compose-files/` must reference `../bridges/<name>:/data`; run `./setup.sh check` after changing Compose files.
5. **Login session lost after moving data:** Restore the entire `bridges/<name>/` directory, not only `config.yaml`. The SQLite database stores the remote login and encryption state.
6. **Bridge was disabled:** `bridge-disable` removes the container but keeps `bridges/<name>/`. Re-enable it with `./setup.sh bridge-enable <name>`.

For login steps, see [docs/BRIDGES.md](BRIDGES.md).

### Database Issues

**Issue:** PostgreSQL connection failures

**Cause:** Database container not healthy, wrong credentials, or file permission problems

**Solution:**

```bash
./setup.sh ps
sudo docker compose logs -f postgres
sudo docker compose exec postgres pg_isready -U synapse -d synapse
```

Confirm `POSTGRES_PASSWORD` in `.env` matches the rendered `homeserver.yaml` (run `./setup.sh bootstrap` after changing it). Check that `postgres-data/` is owned/writable as required by the PostgreSQL image.

**Issue:** Synapse fails with `Database has incorrect collation`

**Cause:** The PostgreSQL data directory was initialized without the required `C` locale. PostgreSQL only applies the locale when it initializes a data directory; the Compose file sets `POSTGRES_INITDB_ARGS: "--encoding=UTF8 --locale=C"` for fresh clusters.

For a fresh installation without data, stop the stack, remove `postgres-data/`, and start again (this deletes all Matrix data):

```bash
sudo ./setup.sh down
sudo rm -rf postgres-data
sudo ./setup.sh up
```

If the database has data, dump it first, recreate the database cluster with `LC_COLLATE='C' LC_CTYPE='C'`, and restore the dump.

**Issue:** PostgreSQL refuses to start with `Error: in 18+, these Docker images are configured to store database data ...`

**Cause:** The data directory was created by a different PostgreSQL major version or layout. Changing the image tag alone cannot migrate it.

**Solution:** Follow [PostgreSQL major upgrade (18 to 19)](POSTGRESQL_UPGRADE.md) to dump the old cluster, initialize a fresh one, and restore.

**Issue:** Synapse startup complains about `signing.key` format

**Solution:** Run `./setup.sh bootstrap`. Bootstrap repairs the legacy key format while preserving the existing seed, or generates a new key if none exists.

### Configuration Validation Failures

Run the validators to see the specific problem:

```bash
./setup.sh validate
./setup.sh check
```

Common causes:

- `DOMAIN` is still `example.com` or is not a bare hostname (no scheme, path, port, or wildcard).
- A required secret is still `change-me` or `.env` has permissions looser than `600` (`chmod 600 .env`).
- `COTURN_ENABLED=true` without `SERVER_IP` or `TURN_SHARED_SECRET`.
- `NPM_ENABLED=true` without `NPM_DB_HOST` or `NPM_DB_PASSWORD`.
- A bridge is enabled but its tokens/pickle key are missing (run `./setup.sh bootstrap`) or its Telegram credentials are missing/invalid.
- Generated runtime files are stale or missing; run `./setup.sh bootstrap`.

## Log Analysis

### Viewing Logs

```bash
# Follow logs from all services (Ctrl+C to exit)
./setup.sh logs

# Follow one service directly
sudo docker compose logs -f synapse
sudo docker compose logs -f postgres
sudo docker compose --profile coturn logs -f coturn   # if Coturn is enabled
sudo docker compose --profile npm logs -f npm         # if NPM is enabled

# Follow a bridge container
./setup.sh bridge-logs telegram
./setup.sh bridge-logs whatsapp
```

`./setup.sh logs` does not take a service name; use `docker compose logs` for a single service or `./setup.sh bridge-logs <name>` for bridges. Optional services (NPM, Coturn, bridges) use Compose profiles, so include the matching `--profile` flag when invoking `docker compose` manually.

### Error Patterns

- `Connection refused` — Check container status with `./setup.sh ps` and service logs.
- `Permission denied` — Verify file ownership and permissions. Synapse files should be owned by UID `991`, bridge data by UID `1337`, and Coturn config by UID `65534`. Run `./setup.sh bootstrap` as root to restore ownership.
- `Database connection failed` — Check `sudo docker compose logs postgres` and the healthcheck; confirm the password in `.env` and `homeserver.yaml` match.
- `Database has incorrect collation` — See [Database Issues](#database-issues).

## Diagnostic Commands

```bash
# Check system resources
df -h
free -m
top

# Verify container status and health
./setup.sh ps
sudo docker compose ps

# Validate configuration
./setup.sh validate
./setup.sh check

# Test HTTPS endpoints and well-known files
curl -I https://DOMAIN
curl https://DOMAIN/.well-known/matrix/server
curl https://DOMAIN/.well-known/matrix/client
```

## Contact Support

If issues persist after following these steps:

1. Review recent logs (`./setup.sh logs` or per-service logs).
2. Run `./setup.sh validate` and `./setup.sh check`.
3. Document exact error messages and your environment details.
4. File an issue on GitHub with system details
