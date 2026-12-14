# Matrix Server Installation

## Overview

This repository provides a self-hosted Matrix stack built with Docker Compose including:
- Synapse (Matrix homeserver)
- PostgreSQL database  
- Element Web client
- Optional components: Coturn, Ketesa, Nginx Proxy Manager, Matrix bridges

## Quick Start

```bash
chmod +x setup.sh
./setup.sh
```

The guided installer will:
1. Ask for installation directory below `/opt/`
2. Prompt for domain name and server IP  
3. Configure optional components (Coturn, NPM)
4. Set up Matrix bridges with API credentials
5. Generate all necessary configuration files
6. Start Docker Compose services

## Installation Requirements

- Docker Engine v20+ 
- Docker Compose v2+
- Public IPv4 address (required for Coturn)
- Domain name pointing to server IP
- Basic Linux command line knowledge

## Detailed Configuration Process

The installation script handles:
- Environment variable validation
- File permissions and ownership  
- Service port mapping
- Bridge configuration generation
- Automated security setup