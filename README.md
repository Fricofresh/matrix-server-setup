# Matrix Server Setup

A self-hosted Matrix stack built with Docker Compose: Synapse, PostgreSQL, Element Web, optional Coturn, Ketesa (the successor to Synapse Admin), optional Matrix bridges, and optional Nginx Proxy Manager.

## Quick Start

```bash
chmod +x setup.sh
./setup.sh
```

## Documentation

For complete documentation, please see the [Wiki](https://github.com/Fricofresh/matrix-server-setup/wiki) or check the `docs/` directory in this repository.

## Features

- **Core Components**: Synapse, PostgreSQL, Element Web
- **Optional Components**: Coturn (STUN/TURN), Nginx Proxy Manager, Matrix bridges  
- **Guided Installation**: Easy setup with interactive prompts
- **Bridge Support**: Telegram, WhatsApp, Signal, Slack, IRC bridges
- **Security Features**: Automatic SSL, encryption support

## Repository Structure

This repository includes:
- `setup.sh` - Interactive installation script
- Docker Compose configuration files 
- `.env.example` - Configuration template
- Documentation in the `/docs/` directory for wiki pages

## License

MIT License - See LICENSE file.