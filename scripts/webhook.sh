#!/bin/bash
# GitHub Actions webhook for Berlin Stats deployment refresh
# This script can be called from GitHub Actions when berlin_stats code is pushed
# Usage: bash webhook.sh berlin-stats

set -e

SERVICE="${1:-berlin-stats}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
KUBECONFIG="/etc/rancher/k3s/k3s.yaml"

log() { echo "[$(date +'%Y-%m-%d %H:%M:%S')] $*"; }
success() { echo "[$(date +'%Y-%m-%d %H:%M:%S')] ✓ $*"; }
error() { echo "[$(date +'%Y-%m-%d %H:%M:%S')] ✗ $*" >&2; }

log "Webhook received for service: $SERVICE"

# Update git repo
cd "$REPO_DIR"
if git pull origin main; then
    success "Git repository updated"
else
    error "Failed to update git repository"
    exit 1
fi

# Apply configs
log "Applying K8s configs for $SERVICE..."
if "$REPO_DIR/scripts/refresh.sh" "$SERVICE" --apply; then
    success "Successfully deployed $SERVICE"
    
    # Verify pods are healthy
    log "Waiting for pods to be ready..."
    if sudo kubectl -n "$SERVICE" rollout status deployment/"$SERVICE" --timeout=5m 2>/dev/null; then
        success "Deployment healthy!"
    else
        error "Deployment may have issues. Check logs with: kubectl -n $SERVICE logs deployment/$SERVICE"
        exit 1
    fi
else
    error "Failed to apply K8s configs"
    exit 1
fi

log "Webhook deployment completed successfully!"
