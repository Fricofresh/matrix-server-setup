# System Requirements

## Hardware Specifications

### Minimum Requirements
- CPU: 2 cores (4 threads)
- RAM: 4 GB 
- Storage: 20 GB available space
- Network: Public IPv4 address  

### Recommended Specifications  
- CPU: 4 cores (8 threads)  
- RAM: 8 GB
- Storage: 50 GB available space
- Network: Public IPv4 address

## Operating System

The Matrix server is tested on:
- Ubuntu Server 20.04 LTS or later
- Debian 10 or later 
- CentOS Stream 8 or later

## Software Dependencies

### Required Packages
- Docker Engine v20+ with containerd
- Docker Compose v2+
- Git client
- curl and wget utilities

### Network Requirements  
- Public IPv4 address (required for Coturn)
- DNS A records pointing to server IP 
- Ports: 80, 443, 53412 (for Coturn)

## Security Considerations

### Firewall Configuration
Required ports:
- TCP 80 (HTTP) - Required for Let's Encrypt  
- TCP 443 (HTTPS) - For secure connections
- UDP 53412 (Coturn) - For STUN/TURN services  

### Container Security
All containers run with non-root privileges.
Security policies are configured automatically during installation.

## Performance Recommendations

### Database Optimization
PostgreSQL is tuned for performance:
- Configured memory allocation
- Connection pooling settings  
- Automatic statistics collection

### Logging Configuration
Logs are managed with rotation to prevent disk space issues.
Log levels are optimized for production environments.