# Matrix Bridges

## Overview

The Matrix server setup includes support for multiple bridges to connect with external messaging services.

## Supported Bridges

### Telegram Bridge
- Connects your Matrix server to Telegram 
- Requires Telegram API credentials (API ID and API Hash)
- Supports message forwarding, user management, and bridge admin permissions

### WhatsApp Bridge  
- Enables communication between Matrix and WhatsApp
- Requires WhatsApp bridge configuration
- Uses end-to-bridge encryption for security

### Signal Bridge
- Connects Matrix with Signal service
- Requires Signal bridge authentication credentials
- Provides secure messaging integration

### Slack Bridge
- Allows Matrix users to communicate via Slack channels
- Supports bridge admin privileges for managing connections

### IRC Bridge
- Enables Matrix-IRC interoperability
- Configurable with various IRC servers and channels

## Bridge Configuration

Each bridge requires:
1. API tokens and credentials from respective services  
2. Bridge-specific environment variables in .env file
3. Admin permissions management for bridge users

## Bridge Management Commands

```bash
# Enable a specific bridge
./setup.sh bridge-enable telegram

# Disable a specific bridge  
./setup.sh bridge-disable whatsapp

# Add admin user for bridges
./setup.sh add-bridge-admin <user>

# View bridge status
./setup.sh bridge-status
```

## Security Considerations

All bridges support end-to-bridge encryption which ensures:
- Messages remain private between Matrix and external services
- Bridge admins can manage permissions effectively  
- Automatic double puppeting for seamless user experience

For more detailed configuration information, see the [Bridge Configuration Guide](https://github.com/yourusername/matrix-server-setup/wiki/Bridge-Configuration-Guide).