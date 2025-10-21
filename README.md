# Automated Docker Deployment Script

A robust Bash script that automates the deployment of Dockerized applications to remote Linux servers.

## Features

- 🔐 Secure Git authentication with Personal Access Tokens
- 🐳 Automated Docker and Docker Compose setup
- 🔄 Nginx reverse proxy configuration
- 📊 Comprehensive logging and error handling
- ✅ Deployment validation and health checks
- 🧹 Idempotent operations and cleanup functionality

## Prerequisites

### Local Machine
- Bash shell
- SSH client
- Git

### Remote Server
- Ubuntu/Debian Linux (other distros may require adjustments)
- SSH access with key-based authentication
- sudo privileges for the provided user

## Usage

### Basic Deployment
```bash
chmod +x deploy.sh
    ./deploy.sh
