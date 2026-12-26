# Maintenance Operations

Run maintenance commands from the installation directory (usually `/opt/matrix-server`). `setup.sh` re-runs itself with `sudo`, and it invokes `docker compose` as root; hand-written `docker compose` commands may need `sudo` if your user is not in the `docker` group.

## Service Management

### Starting and Stopping Services

```bash
# Start (or update) the stack: bootstrap, validate, then compose up
./setup.sh up

# Stop all services
./setup.sh down

# Show container status
./setup.sh ps

# Follow logs from all services (Ctrl+C to exit)
./setup.sh logs
```

For a single service, use `docker compose` directly. Optional services use Compose profiles, so include the matching `--profile` flag:

```bash
sudo docker compose logs -f synapse
sudo docker compose logs -f postgres
sudo docker compose --profile coturn logs -f coturn   # when Coturn is enabled
sudo docker compose --profile npm logs -f npm         # when NPM is enabled
```

A bridge's logs can be followed with `./setup.sh bridge-logs <name>` (for example `./setup.sh bridge-logs telegram`).

Other useful commands:

```bash
./setup.sh shell-synapse   # shell in the Synapse container
./setup.sh shell-npm       # shell in the NPM container (NPM must be enabled)
./setup.sh validate        # validate .env and generated configuration
./setup.sh check           # validate the Compose configuration
./setup.sh help-synapse    # show Synapse's command-line help
```

### Updating the Stack

1. Pull the latest repository changes in your clone:

   ```bash
   git pull
   ```

2. Copy updated stack files into the installation:

   ```bash
   ./setup.sh sync
   ```

   From the clone, `./setup.sh sync` lists modified, new, and installation-only files and asks for confirmation before copying anything. On a terminal you can request a diff of each changed file first. Without a terminal, it only lists the differences and does not modify the installation. Running `./setup.sh` from the clone also syncs files before continuing with the guided setup.

3. Apply configuration changes and restart/recreate the stack:

   ```bash
   ./setup.sh up
   ```

4. To update Docker images to newer versions of their tags (for example `latest`), pull them before starting. Pull the core services, and pull each optional service with its profile:

   ```bash
   sudo docker compose pull
   sudo docker compose --profile npm pull                  # if NPM is enabled
   sudo docker compose --profile coturn pull               # if Coturn is enabled
   sudo docker compose --profile bridge-telegram pull      # repeat per enabled bridge
   sudo ./setup.sh up
   ```

Pin the image versions in `.env` after a successful deployment so updates are deliberate. Upgrading PostgreSQL across major versions requires a dump/restore procedure; see [PostgreSQL major upgrade (18 to 19)](POSTGRESQL_UPGRADE.md). Generated runtime files (config, `.env`, data directories) are not touched by `sync`.

## User Management

### Adding Users

Registration is disabled. Create users with:

```bash
./setup.sh adduser
```

The command prompts for a username (localpart or full `@user:DOMAIN` ID), asks whether the user should be a Synapse admin, and, if bridges are enabled, asks whether to grant bridge admin permission. It uses Synapse's `register_new_matrix_user` tool with the registration shared secret from `homeserver.yaml`. If the user already exists, registration is skipped and only the requested bridge admin permission is applied.

There is no bulk-user-add command; create each user with `./setup.sh adduser`.

### Bridge Admin Management

```bash
# Grant bridge admin permission to an existing user
./setup.sh add-bridge-admin <user>

# Grant while creating a new user
./setup.sh adduser
```

`add-bridge-admin` accepts a localpart (`alice`) or full user ID (`@alice:example.com`) and requires the user to exist and the stack to be running. It adds the user to `BRIDGE_ADMIN_USERS` in `.env`, regenerates the bridge configuration, and restarts running bridges.

There is no remove command. To remove bridge admin permission, delete the user ID from `BRIDGE_ADMIN_USERS` in `.env`, run `./setup.sh bootstrap`, and restart the enabled bridges (or run `./setup.sh bridge-disable <name>` followed by `./setup.sh bridge-enable <name>`). Bridge admin permission is separate from the Synapse admin flag.

## Backup and Recovery

This repository does not include automated backup scripts. Data is stored in bind-mounted local directories under the installation directory, not in named Docker volumes. Back up:

- `postgres-data/` — PostgreSQL data directory. For a consistent database dump:

  ```bash
  sudo docker compose exec -T postgres pg_dump -U synapse synapse > synapse.sql
  ```

- `synapse-data/` — Synapse config, signing key (`signing.key`), media store, and bridge registrations
- `.env` and `config/generated/` — secrets and rendered configuration
- `bridges/` — bridge configs, login sessions, and SQLite databases (only when bridges are enabled)
- `npm/data/` and `npm/letsencrypt/` — only when NPM is enabled
- `coturn/` — only when Coturn is enabled

Copy the installation directory or these paths with a tool that preserves permissions and ownership (for example `rsync -a` or `tar`). Synapse files are owned by UID 991, bridge data by UID 1337, and Coturn's config by UID 65534. Keep `synapse-data/signing.key` and the bridge pickle keys (in `.env`): replacing the signing key changes the server identity, and changing a pickle key makes the bridge unable to decrypt stored sessions.

To restore, stop the stack, restore the files and ownership, then start it again with `./setup.sh up`. Restore `bridges/<name>/` completely, not just `config.yaml`, so the login session and message history are preserved.

## Troubleshooting

### Common Issues

1. **Connection problems** — Check DNS records, firewall ports (`80/tcp` and `443/tcp`), and reverse proxy routing. Do not expose port `8008`; port `8448` is not required. See [Firewall](FIREWALL.md).
2. **Bridge failures** — Check `./setup.sh bridge-logs <name>` and `./setup.sh bridges`. Verify Telegram API credentials and that the bridge container is running.
3. **Service crashes** — Review logs with `./setup.sh logs` or `sudo docker compose logs -f <service>`, then run `./setup.sh validate` and `./setup.sh check`.

See [docs/TROUBLESHOOTING.md](TROUBLESHOOTING.md) for detailed diagnostics.
