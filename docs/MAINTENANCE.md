# Maintenance Operations

## Service Management

### Starting and Stopping Services

```bash
# Start all services
./setup.sh up

# Stop all services
./setup.sh down

# Check service status  
./setup.sh ps

# View logs for a specific container
./setup.sh logs synapse
```

### Updating the Stack

To update to newer versions:
1. Pull latest changes from repository
2. Run `./setup.sh` again 
3. Services will be updated automatically

## User Management

### Adding Users

```bash
# Add new Matrix users
./setup.sh adduser

# Bulk user creation (if supported)
./setup.sh bulk-add-users <file>
```

### Bridge Admin Management  

```bash
# Grant admin privileges to bridge users  
./setup.sh add-bridge-admin <user>

# Remove bridge admin permissions
./setup.sh remove-bridge-admin <user>
```

## Backup and Recovery

### Data Backups

All data is stored in persistent volumes:
- PostgreSQL database backups
- Synapse configuration files
- Bridge user data

Regular backup scripts are provided for automated backups.

## Troubleshooting

### Common Issues

1. **Connection problems** - Check firewall settings, ports, and DNS resolution
2. **Bridge failures** - Verify API credentials and token validity 
3. **Service crashes** - Review logs using `./setup.sh logs`

### Logs Analysis

```bash
# View synapse error logs  
./setup.sh logs synapse --tail 100

# Check bridge status
./setup.sh bridge-status
```