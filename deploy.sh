#!/bin/bash

# deploy.sh - Automated Docker Deployment Script
# HNG DevOps Intern Stage 1 Task

set -euo pipefail

# Script metadata
SCRIPT_NAME="deploy.sh"
SCRIPT_VERSION="1.0"
CURRENT_DATE=$(date '+%Y%m%d')
LOG_FILE="deploy_${CURRENT_DATE}.log"

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Global variables
GIT_REPO_URL=""
GIT_PAT=""
BRANCH_NAME="main"
REMOTE_USER=""
REMOTE_IP=""
SSH_KEY_PATH=""
APP_PORT=""
REPO_NAME=""
CLEANUP_FLAG=false

# Initialize logging
init_logging() {
    echo "=== Deployment Script Started: $(date) ===" > "$LOG_FILE"
    log_info "Script: $SCRIPT_NAME v$SCRIPT_VERSION"
}

# Logging functions
log_info() {
    local message="$1"
    echo -e "${BLUE}[INFO]${NC} $message"
    echo "[INFO] $message" >> "$LOG_FILE"
}

log_success() {
    local message="$1"
    echo -e "${GREEN}[SUCCESS]${NC} $message"
    echo "[SUCCESS] $message" >> "$LOG_FILE"
}

log_warning() {
    local message="$1"
    echo -e "${YELLOW}[WARNING]${NC} $message"
    echo "[WARNING] $message" >> "$LOG_FILE"
}

log_error() {
    local message="$1"
    echo -e "${RED}[ERROR]${NC} $message"
    echo "[ERROR] $message" >> "$LOG_FILE"
}

# Error handling
handle_error() {
    log_error "Script failed at line $1 with exit code $2"
    exit "$2"
}

trap 'handle_error ${LINENO} $?' ERR

# Validation functions
validate_git_url() {
    local url="$1"
    if [[ ! "$url" =~ ^https://.+ ]]; then
        log_error "Invalid Git repository URL format. Must be HTTPS"
        return 1
    fi
    return 0
}

validate_ip() {
    local ip="$1"
    if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        log_error "Invalid IP address format"
        return 1
    fi
    return 0
}

validate_port() {
    local port="$1"
    if [[ ! "$port" =~ ^[0-9]+$ ]] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
        log_error "Invalid port number. Must be between 1 and 65535"
        return 1
    fi
    return 0
}

validate_ssh_key() {
    local key_path="$1"
    if [ ! -f "$key_path" ]; then
        log_error "SSH key file not found: $key_path"
        return 1
    fi
    if [ ! -r "$key_path" ]; then
        log_error "SSH key file is not readable: $key_path"
        return 1
    fi
    return 0
}

# Extract repo name from URL
get_repo_name() {
    local url="$1"
    REPO_NAME=$(basename "$url" .git)
    log_info "Repository name: $REPO_NAME"
}

# Collect user input
collect_user_input() {
    log_info "Collecting deployment parameters..."
    
    # Git Repository URL
    while true; do
        read -p "Enter Git Repository URL (HTTPS): " GIT_REPO_URL
        if validate_git_url "$GIT_REPO_URL"; then
            break
        fi
    done
    
    # Personal Access Token
    while true; do
        read -s -p "Enter Personal Access Token: " GIT_PAT
        echo
        if [ -n "$GIT_PAT" ]; then
            break
        else
            log_error "Personal Access Token cannot be empty"
        fi
    done
    
    # Branch name
    read -p "Enter branch name [main]: " input_branch
    BRANCH_NAME="${input_branch:-main}"
    log_info "Using branch: $BRANCH_NAME"
    
    # Remote server details
    while true; do
        read -p "Enter remote server username: " REMOTE_USER
        if [ -n "$REMOTE_USER" ]; then
            break
        else
            log_error "Username cannot be empty"
        fi
    done
    
    while true; do
        read -p "Enter remote server IP address: " REMOTE_IP
        if validate_ip "$REMOTE_IP"; then
            break
        fi
    done
    
    while true; do
        read -p "Enter SSH key path: " SSH_KEY_PATH
        if validate_ssh_key "$SSH_KEY_PATH"; then
            break
        fi
    done
    
    # Application port
    while true; do
        read -p "Enter application port: " APP_PORT
        if validate_port "$APP_PORT"; then
            break
        fi
    done
    
    get_repo_name "$GIT_REPO_URL"
    
    # Confirm details
    echo
    log_info "Deployment Summary:"
    echo "  Git Repo: $GIT_REPO_URL"
    echo "  Branch: $BRANCH_NAME"
    echo "  Server: $REMOTE_USER@$REMOTE_IP"
    echo "  SSH Key: $SSH_KEY_PATH"
    echo "  App Port: $APP_PORT"
    echo "  Repo Name: $REPO_NAME"
    echo
    
    read -p "Proceed with deployment? (y/n): " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        log_info "Deployment cancelled by user"
        exit 0
    fi
}

# Clone or pull repository
clone_repository() {
    log_info "Setting up repository..."
    
    # Construct authenticated URL
    local auth_url="${GIT_REPO_URL/https:\/\//https://${GIT_PAT}@}"
    
    if [ -d "$REPO_NAME" ]; then
        log_info "Repository exists, pulling latest changes..."
        cd "$REPO_NAME"
        git remote set-url origin "$auth_url"
        
        # Stash local changes if any
        if git diff --quiet; then
            log_info "No local changes detected"
        else
            log_warning "Local changes detected, stashing them"
            git stash
        fi
        
        git fetch origin
        git checkout "$BRANCH_NAME"
        git pull origin "$BRANCH_NAME"
        log_success "Repository updated successfully"
    else
        log_info "Cloning repository..."
        git clone -b "$BRANCH_NAME" "$auth_url" "$REPO_NAME"
        cd "$REPO_NAME"
        log_success "Repository cloned successfully"
    fi
    
    # Verify Docker configuration exists
    if [ ! -f "Dockerfile" ] && [ ! -f "docker-compose.yml" ]; then
        log_error "No Dockerfile or docker-compose.yml found in repository"
        exit 1
    fi
    
    if [ -f "Dockerfile" ]; then
        log_success "Dockerfile found"
    fi
    if [ -f "docker-compose.yml" ]; then
        log_success "docker-compose.yml found"
    fi
}

# SSH command helper
run_remote() {
    local command="$1"
    ssh -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no -o ConnectTimeout=10 \
        "$REMOTE_USER@$REMOTE_IP" "$command"
}

# Test SSH connection
test_ssh_connection() {
    log_info "Testing SSH connection to $REMOTE_USER@$REMOTE_IP..."
    
    if run_remote "echo 'SSH connection successful'"; then
        log_success "SSH connection established"
        return 0
    else
        log_error "SSH connection failed"
        return 1
    fi
}

# Prepare remote environment
prepare_remote_env() {
    log_info "Preparing remote server environment..."
    
    # Update system packages
    log_info "Updating system packages..."
    run_remote "sudo apt-get update -y"
    
    # Install Docker if not present
    if ! run_remote "command -v docker" > /dev/null 2>&1; then
        log_info "Installing Docker..."
        run_remote "curl -fsSL https://get.docker.com -o get-docker.sh && sudo sh get-docker.sh"
        run_remote "sudo usermod -aG docker $REMOTE_USER"
    else
        log_info "Docker already installed"
    fi
    
    # Install Docker Compose if not present
    if ! run_remote "command -v docker-compose" > /dev/null 2>&1; then
        log_info "Installing Docker Compose..."
        run_remote "sudo curl -L \"https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)\" -o /usr/local/bin/docker-compose"
        run_remote "sudo chmod +x /usr/local/bin/docker-compose"
    else
        log_info "Docker Compose already installed"
    fi
    
    # Install Nginx if not present
    if ! run_remote "command -v nginx" > /dev/null 2>&1; then
        log_info "Installing Nginx..."
        run_remote "sudo apt-get install -y nginx"
    else
        log_info "Nginx already installed"
    fi
    
    # Start and enable services
    run_remote "sudo systemctl enable docker"
    run_remote "sudo systemctl start docker"
    run_remote "sudo systemctl enable nginx"
    run_remote "sudo systemctl start nginx"
    
    # Verify installations
    log_info "Verifying installations..."
    run_remote "docker --version"
    run_remote "docker-compose --version"
    run_remote "nginx -v"
    
    log_success "Remote environment prepared successfully"
}

# Transfer files to remote server
transfer_files() {
    log_info "Transferring project files to remote server..."
    
    # Create project directory on remote
    run_remote "mkdir -p ~/projects/$REPO_NAME"
    
    # Transfer files using rsync if available, else scp
    if command -v rsync > /dev/null 2>&1; then
        rsync -avz -e "ssh -i $SSH_KEY_PATH -o StrictHostKeyChecking=no" \
            --exclude '.git' \
            --exclude 'node_modules' \
            ./ "$REMOTE_USER@$REMOTE_IP:~/projects/$REPO_NAME/"
    else
        scp -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no -r \
            --exclude '.git' \
            --exclude 'node_modules' \
            ./* "$REMOTE_USER@$REMOTE_IP:~/projects/$REPO_NAME/"
    fi
    
    log_success "Files transferred successfully"
}

# Deploy application on remote server
deploy_application() {
    log_info "Deploying application on remote server..."
    
    # Stop and remove existing containers
    log_info "Cleaning up existing containers..."
    run_remote "cd ~/projects/$REPO_NAME && docker-compose down --remove-orphans 2>/dev/null || true"
    
    # Build and run based on available configuration
    if run_remote "test -f ~/projects/$REPO_NAME/docker-compose.yml"; then
        log_info "Using docker-compose for deployment..."
        run_remote "cd ~/projects/$REPO_NAME && docker-compose up -d --build"
    else
        log_info "Using Dockerfile for deployment..."
        # Build image
        run_remote "cd ~/projects/$REPO_NAME && docker build -t $REPO_NAME ."
        # Stop existing container if running
        run_remote "docker stop $REPO_NAME 2>/dev/null || true"
        run_remote "docker rm $REPO_NAME 2>/dev/null || true"
        # Run new container
        run_remote "docker run -d --name $REPO_NAME -p $APP_PORT:$APP_PORT $REPO_NAME"
    fi
    
    # Wait for containers to be healthy
    log_info "Waiting for containers to start..."
    sleep 10
    
    # Check container status
    if run_remote "cd ~/projects/$REPO_NAME && docker-compose ps 2>/dev/null || docker ps --filter name=$REPO_NAME"; then
        log_success "Application deployed successfully"
    else
        log_error "Application deployment failed"
        return 1
    fi
}

# Configure Nginx reverse proxy
configure_nginx() {
    log_info "Configuring Nginx reverse proxy..."
    
    local nginx_config="/etc/nginx/sites-available/$REPO_NAME"
    local nginx_enabled="/etc/nginx/sites-enabled/$REPO_NAME"
    
    # Create Nginx configuration
    local config_content="server {
    listen 80;
    server_name $REMOTE_IP;
    
    location / {
        proxy_pass http://127.0.0.1:$APP_PORT;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}"
    
    # Deploy Nginx config
    run_remote "echo '$config_content' | sudo tee $nginx_config > /dev/null"
    run_remote "sudo ln -sf $nginx_config $nginx_enabled"
    
    # Remove default Nginx config if it exists
    run_remote "sudo rm -f /etc/nginx/sites-enabled/default 2>/dev/null || true"
    
    # Test and reload Nginx
    if run_remote "sudo nginx -t"; then
        run_remote "sudo systemctl reload nginx"
        log_success "Nginx configured successfully"
    else
        log_error "Nginx configuration test failed"
        return 1
    fi
}

# Validate deployment
validate_deployment() {
    log_info "Validating deployment..."
    
    # Check Docker services
    log_info "Checking Docker services..."
    if run_remote "docker ps --format 'table {{.Names}}\t{{.Status}}' | grep $REPO_NAME"; then
        log_success "Docker containers are running"
    else
        log_error "Docker containers are not running properly"
        return 1
    fi
    
    # Check Nginx status
    log_info "Checking Nginx status..."
    if run_remote "sudo systemctl is-active nginx"; then
        log_success "Nginx is running"
    else
        log_error "Nginx is not running"
        return 1
    fi
    
    # Test application accessibility
    log_info "Testing application accessibility..."
    local max_attempts=10
    local attempt=1
    
    while [ $attempt -le $max_attempts ]; do
        if run_remote "curl -f -s http://localhost:$APP_PORT > /dev/null || curl -f -s http://localhost:80 > /dev/null"; then
            log_success "Application is accessible internally"
            break
        fi
        
        if [ $attempt -eq $max_attempts ]; then
            log_warning "Application not immediately accessible, checking logs..."
            run_remote "cd ~/projects/$REPO_NAME && docker-compose logs 2>/dev/null || docker logs $REPO_NAME 2>/dev/null || echo 'No logs available'"
            log_warning "Application might be starting slowly, please check manually"
            break
        fi
        
        log_info "Waiting for application to start... (attempt $attempt/$max_attempts)"
        sleep 10
        attempt=$((attempt + 1))
    done
    
    # Test external access
    log_info "Testing external access via Nginx..."
    if curl -f -s --connect-timeout 10 "http://$REMOTE_IP" > /dev/null; then
        log_success "✅ Deployment validated successfully! Application is accessible at http://$REMOTE_IP"
    else
        log_warning "⚠️  Application might be starting or there might be network issues"
        log_info "Please check http://$REMOTE_IP manually in a few moments"
    fi
}

# Cleanup function
cleanup_deployment() {
    log_info "Starting cleanup..."
    
    if run_remote "test -d ~/projects/$REPO_NAME"; then
        log_info "Removing application containers..."
        run_remote "cd ~/projects/$REPO_NAME && docker-compose down --remove-orphans 2>/dev/null || true"
        run_remote "docker stop $REPO_NAME 2>/dev/null || true"
        run_remote "docker rm $REPO_NAME 2>/dev/null || true"
        
        log_info "Removing project files..."
        run_remote "rm -rf ~/projects/$REPO_NAME"
        
        log_info "Removing Nginx configuration..."
        run_remote "sudo rm -f /etc/nginx/sites-available/$REPO_NAME /etc/nginx/sites-enabled/$REPO_NAME 2>/dev/null || true"
        run_remote "sudo systemctl reload nginx"
        
        log_success "Cleanup completed successfully"
    else
        log_info "No deployment found to clean up"
    fi
}

# Help function
show_help() {
    echo -e "${CYAN}Automated Docker Deployment Script${NC}"
    echo
    echo "Usage: ./deploy.sh [OPTIONS]"
    echo
    echo "Options:"
    echo "  -h, --help     Show this help message"
    echo "  -c, --cleanup  Remove all deployed resources"
    echo
    echo "This script automates the deployment of Dockerized applications to remote servers."
    echo "It handles Git cloning, Docker setup, Nginx configuration, and deployment validation."
}

# Parse command line arguments
parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                show_help
                exit 0
                ;;
            -c|--cleanup)
                CLEANUP_FLAG=true
                shift
                ;;
            *)
                log_error "Unknown option: $1"
                show_help
                exit 1
                ;;
        esac
    done
}

# Main deployment function
main_deployment() {
    log_info "Starting main deployment process..."
    
    collect_user_input
    test_ssh_connection
    clone_repository
    prepare_remote_env
    transfer_files
    deploy_application
    configure_nginx
    validate_deployment
    
    log_success "🎉 Deployment completed successfully!"
    log_info "Application should be accessible at: http://$REMOTE_IP"
    log_info "Detailed logs available in: $LOG_FILE"
}

# Main execution
main() {
    init_logging
    
    parse_arguments "$@"
    
    if [ "$CLEANUP_FLAG" = true ]; then
        # For cleanup, we need minimal input
        if [ -z "$REMOTE_USER" ] || [ -z "$REMOTE_IP" ] || [ -z "$SSH_KEY_PATH" ]; then
            log_info "Collecting cleanup parameters..."
            read -p "Enter remote server username: " REMOTE_USER
            read -p "Enter remote server IP: " REMOTE_IP
            read -p "Enter SSH key path: " SSH_KEY_PATH
            read -p "Enter repository name to cleanup: " REPO_NAME
        fi
        
        test_ssh_connection
        cleanup_deployment
    else
        main_deployment
    fi
}

# Run main function
main "$@"
