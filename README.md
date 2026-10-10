# Matrix Server Setup

The repository includes a guided first-run installer. It asks for the base domain, public server IP, and timezone, generates strong random passwords and TURN secrets locally, renders the service configuration, validates it, and starts Docker Compose.

## Guided installation

```bash
chmod +x setup.sh
a ./setup.sh
```

The installer will:

1. Check Docker and Docker Compose v2.
2. Prompt for any missing deployment values, including the base domain.
3. Generate PostgreSQL, MariaDB, and TURN secrets using `openssl rand` (with `/dev/urandom` fallback).
4. Write a permission-protected `.env` file (`0600`).
5. Generate Synapse, Coturn, and Element configuration.
6. Validate the environment and Compose file.
7. Start the stack.

To only create the environment file:

```bash
./setup.sh init
```

To rerun individual steps:

```bash
./setup.sh bootstrap
./setup.sh validate
./setup.sh check
./setup.sh up
```

The script does not create automated backups. Protect the generated `.env` and Docker volumes yourself.

## DNS and Nginx Proxy Manager

Create DNS records for the base domain and these hostnames before requesting certificates:

```text
example.com
matrix.example.com
web.example.com
admin.example.com
```

Nginx Proxy Manager is available on port `81`. Configure proxy hosts for Synapse (`synapse:8008`), Element (`element:80`), and Synapse Admin (the port exposed by the selected image), then request Let's Encrypt certificates. Add Matrix `.well-known` responses on the base-domain proxy host.

## Commands

```bash
./setup.sh install
./setup.sh bootstrap
./setup.sh validate
./setup.sh check
./setup.sh up
./setup.sh down
./setup.sh logs
./setup.sh ps
./setup.sh shell-synapse
./setup.sh shell-npm
./setup.sh adduser
./setup.sh help
./setup.sh help-synapse
```

## Create a Matrix admin user

After startup:

```bash
bash setup.sh adduser
```

Promote the account through Synapse Admin after the Matrix proxy host is available.
