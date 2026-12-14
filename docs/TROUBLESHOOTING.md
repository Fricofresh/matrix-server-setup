# Troubleshooting Guide

## Common Issues and Solutions

### Connection Problems  

**Issue**: Unable to connect to Matrix server  
**Cause**: Network configuration issues or firewall blocking ports  
**Solution**: Verify public IP, check port availability (80/443), ensure firewall allows connections

### Bridge Failures

**Issue**: Bridges not connecting properly
**Cause**: Invalid API credentials or token expiration  
**Solution**: Regenerate bridge tokens, verify service credentials

### Database Issues

**Issue**: PostgreSQL connection failures  
**Cause**: Volume mount issues or database corruption
**Solution**: Check volume permissions and restart services

## Log Analysis

### Viewing Logs  

```bash
# View synapse logs
./setup.sh logs synapse

# View Coturn logs (if enabled)
./setup.sh logs coturn

# View bridge logs  
./setup.sh logs telegram-bridge
```

### Error Patterns

Common error messages:
- "Connection refused" - Check service status with `ps`
- "Permission denied" - Verify file permissions 
- "Database connection failed" - Restart PostgreSQL container

## Diagnostic Commands

```bash
# Check system resources
df -h
free -m
top

# Verify Docker containers are running
./setup.sh ps

# Test connectivity  
ping example.com
telnet example.com 80
```

## Contact Support

If issues persist after following troubleshooting steps, please:
1. Review recent logs 
2. Document exact error messages
3. File an issue on GitHub with system details