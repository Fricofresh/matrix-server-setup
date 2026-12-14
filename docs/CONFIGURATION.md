# Configuration Guide

## Environment Variables

The `.env.example` file contains all configuration parameters needed for your Matrix server setup. During installation, this template is copied to `.env` and filled with deployment-specific values.

### Basic Parameters

DOMAIN=example.com
SERVER_IP=
DEFAULT_TIMEZONE=UTC

### Optional Components

COTURN_ENABLED=false
NPM_ENABLED=false
NPM_DB_HOST=
NPM_DB_PORT=3306
NPM_DB_USER=npm
NPM_DB_NAME=npm

### Bridge Configurations

BRIDGE_TELEGRAM_ENABLED=false
BRIDGE_WHATSAPP_ENABLED=false
BRIDGE_SIGNAL_ENABLED=false
BRIDGE_SLACK_ENABLED=false
BRIDGE_IRC_ENABLED=false

BRIDGE_TELEGRAM_API_ID=
BRIDGE_TELEGRAM_API_HASH=

BRIDGE_ADMIN_USERS=

### Advanced Settings

AUTO_BRIDGE_PORTAL_CREATION=false
BRIDGE_DOUBLEPUPPET_ENABLED=false
BRIDGE_E2BE_ENABLED=true

# Pickle keys for bridge encryption (automatically generated)
BRIDGE_TELEGRAM_PICKLE_KEY=change-me
BRIDGE_WHATSAPP_PICKLE_KEY=change-me  
BRIDGE_SIGNAL_PICKLE_KEY=change-me
BRIDGE_SLACK_PICKLE_KEY=change-me
BRIDGE_IRC_PICKLE_KEY=change-me

# Appservice tokens (automatically generated)
BRIDGE_DOUBLEPUPPET_AS_TOKEN=change-me
BRIDGE_DOUBLEPUPPET_HS_TOKEN=change-me
BRIDGE_TELEGRAM_AS_TOKEN=change-me
BRIDGE_TELEGRAM_HS_TOKEN=change-me
BRIDGE_WHATSAPP_AS_TOKEN=change-me
BRIDGE_WHATSAPP_HS_TOKEN=change-me
BRIDGE_SIGNAL_AS_TOKEN=change-me
BRIDGE_SIGNAL_HS_TOKEN=change-me
BRIDGE_SLACK_AS_TOKEN=change-me
BRIDGE_SLACK_HS_TOKEN=change-me
BRIDGE_IRC_AS_TOKEN=change-me
BRIDGE_IRC_HS_TOKEN=change-me

# Docker image versions (recommended to pin)
SYNAPSE_VERSION=latest
POSTGRES_VERSION=19
ELEMENT_VERSION=latest
NPM_VERSION=latest
COTURN_VERSION=latest
KETESA_VERSION=latest
NGINX_VERSION=alpine
BRIDGE_TELEGRAM_VERSION=latest
BRIDGE_WHATSAPP_VERSION=latest
BRIDGE_SIGNAL_VERSION=latest
BRIDGE_SLACK_VERSION=latest
BRIDGE_IRC_VERSION=latest