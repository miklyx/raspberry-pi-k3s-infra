#!/bin/bash
# Kubernetes configuration refresh script
# Pulls latest configs from git and applies them to K3s
# Usage: ./refresh.sh [service] [--dry-run]

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SERVICE="${1:-all}"
DRY_RUN="${2:---apply}"

# Logging
log() { echo "[$(date +'%Y-%m-%d %H:%M:%S')] $*"; }
error() { echo "[$(date +'%Y-%m-%d %H:%M:%S')] ERROR: $*" >&2; }
success() { echo "[$(date +'%Y-%m-%d %H:%M:%S')] ✓ $*"; }

# Config
KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
SERVICES=("berlin-stats" "flat-service" "postgres" "gitea" "start" "android-reminder" "monitoring")

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Validate kubectl access
if ! sudo kubectl cluster-info &>/dev/null; then
    error "Cannot access Kubernetes cluster. Check KUBECONFIG and permissions."
    exit 1
fi

# Parse arguments
show_help() {
    cat << EOF
Usage: ./refresh.sh [service] [--dry-run|--apply]

Services:
  all                  Update all services (default)
  berlin-stats         Update Berlin Stats deployment
  flat-service         Update flat service deployment
  postgres             Update PostgreSQL statefulset
  gitea                Update Gitea
  start                Update the services start page
  android-reminder     Update Android Reminder deployment
  monitoring           Update Prometheus + Grafana ingress

Options:
  --dry-run           Show what would be applied (default)
  --apply             Actually apply changes to cluster

Examples:
  ./refresh.sh berlin-stats --apply     # Apply Berlin Stats changes
  ./refresh.sh postgres --dry-run       # Preview PostgreSQL changes
  ./refresh.sh all --apply              # Apply all services

EOF
    exit 0
}

if [[ "$SERVICE" == "-h" || "$SERVICE" == "--help" ]]; then
    show_help
fi

# Parse dry-run flag
if [[ "$DRY_RUN" == "--dry-run" ]]; then
    DRY_RUN_MODE=1
    KUBECTL_CMD="kubectl"
elif [[ "$DRY_RUN" == "--apply" ]]; then
    DRY_RUN_MODE=0
    KUBECTL_CMD="kubectl"
else
    DRY_RUN_MODE=1  # Default to dry-run
    KUBECTL_CMD="kubectl"
fi

log "Starting K3s configuration refresh"
log "Service: $SERVICE | Mode: $([ $DRY_RUN_MODE -eq 1 ] && echo 'DRY-RUN' || echo 'APPLY')"

# Update git repo
log "Updating git repository..."
if ! cd "$REPO_DIR" && git pull origin main 2>&1; then
    error "Failed to pull latest configs from git"
    exit 1
fi
success "Git repository updated"

# Function to apply configs for a service
apply_service() {
    local svc="$1"
    local config_dir="$REPO_DIR/$svc"
    
    if [[ ! -d "$config_dir" ]]; then
        error "Config directory not found: $config_dir"
        return 1
    fi
    
    log "Processing $svc..."

    if [[ "$svc" == "gitea" || "$svc" == "start" ]]; then
        if [[ $DRY_RUN_MODE -eq 1 ]]; then
            sudo $KUBECTL_CMD apply -k "$config_dir" --dry-run=client -o yaml
        else
            sudo $KUBECTL_CMD apply -k "$config_dir"
        fi
        return $?
    fi
    
    # Find all YAML files
    local yaml_files=$(find "$config_dir" -maxdepth 1 -name "*.yaml" -o -name "*.yml" | sort)
    
    if [[ -z "$yaml_files" ]]; then
        error "No YAML files found in $config_dir"
        return 1
    fi
    
    for yaml_file in $yaml_files; do
        if [[ "$svc" == "monitoring" && "$(basename "$yaml_file")" == "values.yaml" ]]; then
            continue
        fi
        log "  - Processing: $(basename "$yaml_file")"
        
        if [[ $DRY_RUN_MODE -eq 1 ]]; then
            # Dry-run: show what would be applied
            echo -e "${YELLOW}[DRY-RUN]${NC} kubectl apply -f $(basename "$yaml_file")"
            sudo $KUBECTL_CMD apply -f "$yaml_file" --dry-run=client -o yaml 2>&1 | head -20
            echo "    ..."
        else
            # Apply changes
            if sudo $KUBECTL_CMD apply -f "$yaml_file" 2>&1; then
                success "  Applied: $(basename "$yaml_file")"
            else
                error "  Failed to apply: $(basename "$yaml_file")"
                return 1
            fi
        fi
    done
    
    return 0
}

# Function to restart deployment/statefulset
restart_service() {
    local svc="$1"
    local namespace="$2"
    local resource_type="$3"  # deployment or statefulset
    
    if [[ $DRY_RUN_MODE -eq 1 ]]; then
        log "  [DRY-RUN] Would restart $resource_type/$svc in namespace $namespace"
        return 0
    fi
    
    log "  Restarting $resource_type/$svc in namespace $namespace..."
    if sudo $KUBECTL_CMD -n "$namespace" rollout restart "$resource_type/$svc" 2>&1; then
        success "  Restarted $resource_type/$svc"
        
        # Wait for rollout to complete
        if sudo $KUBECTL_CMD -n "$namespace" rollout status "$resource_type/$svc" --timeout=5m 2>&1; then
            success "  Rollout complete for $resource_type/$svc"
        else
            error "  Rollout timeout for $resource_type/$svc"
            return 1
        fi
    else
        error "  Failed to restart $resource_type/$svc"
        return 1
    fi
}

# Main execution
failed_services=()
successful_services=()

case "$SERVICE" in
    all)
        for svc in "${SERVICES[@]}"; do
            if apply_service "$svc"; then
                successful_services+=("$svc")
                # Restart after applying
                case "$svc" in
                    berlin-stats)
                        restart_service "berlin-stats" "berlin-stats" "deployment"
                        ;;
                    flat-service)
                        restart_service "flat-service" "flat-service" "deployment"
                        ;;
                    postgres)
                        restart_service "postgres" "postgres" "statefulset"
                        ;;
                    gitea)
                        restart_service "gitea" "gitea" "deployment"
                        ;;
                    start)
                        restart_service "start-page" "start" "deployment"
                        ;;
                    android-reminder)
                        restart_service "android-reminder" "android-reminder" "deployment"
                        ;;
                esac
            else
                failed_services+=("$svc")
            fi
        done
        ;;
    berlin-stats|flat-service|postgres|gitea|start|android-reminder|monitoring)
        if apply_service "$SERVICE"; then
            successful_services+=("$SERVICE")
            case "$SERVICE" in
                berlin-stats)
                    restart_service "berlin-stats" "berlin-stats" "deployment"
                    ;;
                flat-service)
                    restart_service "flat-service" "flat-service" "deployment"
                    ;;
                postgres)
                    restart_service "postgres" "postgres" "statefulset"
                    ;;
                gitea)
                    restart_service "gitea" "gitea" "deployment"
                    ;;
                start)
                    restart_service "start-page" "start" "deployment"
                    ;;
                android-reminder)
                    restart_service "android-reminder" "android-reminder" "deployment"
                    ;;
                monitoring)
                    # Monitoring doesn't need restart
                    ;;
                monitoring)
                    # Monitoring doesn't need restart, just apply ingress
                    ;;
            esac
        else
            failed_services+=("$SERVICE")
        fi
        ;;
    *)
        error "Unknown service: $SERVICE"
        show_help
        ;;
esac

# Summary
echo ""
log "========== Refresh Summary =========="
if [[ ${#successful_services[@]} -gt 0 ]]; then
    echo -e "${GREEN}✓ Successful:${NC} ${successful_services[*]}"
fi
if [[ ${#failed_services[@]} -gt 0 ]]; then
    echo -e "${RED}✗ Failed:${NC} ${failed_services[*]}"
    exit 1
else
    success "All services refreshed successfully!"
    exit 0
fi
