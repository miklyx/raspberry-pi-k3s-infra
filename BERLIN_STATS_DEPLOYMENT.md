# Berlin Stats Deployment Guide

## Overview

Documentation examples use reserved or placeholder values. Replace them with
your cluster address, login, and repository owner before running commands.

When you push to `your-github-username/berlin_stats` repository:

1. ✅ GitHub Actions builds Docker image for arm64 (Raspberry Pi)
2. ✅ Image pushed to `ghcr.io/your-github-username/berlin_stats:latest`
3. 🔄 K3s pulls new image (imagePullPolicy: Always)
4. 🚀 Pods restart with new code

## Automatic Deployment

### Current Status
- Deployment replicas: 3
- Image pull policy: `Always` (automatically pulls latest)
- Liveness probe: Every 30 seconds
- Readiness probe: Every 10 seconds

### Image Build Pipeline

```
Push to berlin_stats → GitHub Actions
                    → Build arm64 image
                    → Run tests
                    → Push to ghcr.io/your-github-username/berlin_stats:latest
                    → K3s DetectsPull (imagePullPolicy: Always)
                    → Pods restart automatically
```

**Expected time:** 5-10 minutes from push to new code running

## Manual Refresh Options

### Option 1: Force Pod Restart (Fastest)
```bash
# SSH to Raspberry Pi
ssh pi-user@192.0.2.10

# Trigger rollout restart
sudo kubectl -n berlin-stats rollout restart deployment/berlin-stats

# Monitor progress
kubectl -n berlin-stats rollout status deployment/berlin-stats

# Verify new pods
kubectl -n berlin-stats get pods -o wide
```

### Option 2: Update Config from This Repo
```bash
# SSH to Raspberry Pi
ssh pi-user@192.0.2.10

# Navigate to K3s infra repo
cd ~/k3s-infra

# Preview changes
./scripts/refresh.sh berlin-stats --dry-run

# Apply new configs
./scripts/refresh.sh berlin-stats --apply

# Pods will auto-restart if any config changed
```

### Option 3: Manual kubectl apply
```bash
# SSH to Raspberry Pi
ssh pi-user@192.0.2.10

# Apply latest configs
sudo kubectl apply -f ~/k3s-infra/berlin-stats/manifest.yaml

# Watch pods restart
kubectl -n berlin-stats get pods -w
```

## Verify Deployment

### Check Pod Status
```bash
# SSH to Raspberry Pi
ssh pi-user@192.0.2.10

# Check if all 3 pods are running
kubectl -n berlin-stats get pods

# Expected output:
# NAME                            READY   STATUS    RESTARTS   AGE
# berlin-stats-8577b86599-hfjrv   1/1     Running   0          5m
# berlin-stats-8577b86599-pf7rn   1/1     Running   0          5m
# berlin-stats-8577b86599-xgqq8   1/1     Running   0          5m
```

### Check Health Endpoint
```bash
# From your machine (requires network access to 192.0.2.10)
curl -H 'X-Password: YOUR_SECRET_PASSWORD' http://192.0.2.10/berlin-stats/health/scraper | jq .

# Expected response:
{
  "status": "healthy",
  "last_poll": "2026-11-26T22:00:00Z",
  "hours_since_poll": 0.3,
  "last_result": [120, 2456]
}
```

### Check Recent Logs
```bash
# SSH to Raspberry Pi
ssh pi-user@192.0.2.10

# View pod logs
kubectl -n berlin-stats logs deployment/berlin-stats --tail=100 -f

# Or get specific pod logs
kubectl -n berlin-stats logs <pod-name> --tail=50

# Example pod name:
# kubectl -n berlin-stats logs berlin-stats-8577b86599-hfjrv --tail=50
```

### Check Image Version
```bash
# SSH to Raspberry Pi
ssh pi-user@192.0.2.10

# Check currently running image
kubectl -n berlin-stats get deployment berlin-stats -o yaml | grep image:

# Check image pull status
kubectl -n berlin-stats describe pod <pod-name> | grep -A 5 "Image:"
```

## Troubleshooting

### Pods Not Starting

**Check pod status:**
```bash
kubectl -n berlin-stats describe pod <pod-name>

# Look for:
# - ImagePullBackOff: GitHub auth issue
# - CrashLoopBackOff: Code error or config issue
# - Pending: Resource constraints
```

**Common issues:**

1. **ImagePullBackOff** - GitHub Container Registry authentication
   ```bash
   # Verify secret exists
   kubectl -n berlin-stats get secrets ghcr-secret
   
   # Recreate secret if needed
   kubectl create secret docker-registry ghcr-secret \
     --docker-server=ghcr.io \
     --docker-username=YOUR_USERNAME \
     --docker-password=YOUR_TOKEN \
     -n berlin-stats
   ```

2. **CrashLoopBackOff** - Code error or missing dependency
   ```bash
   # Check logs for errors
   kubectl -n berlin-stats logs <pod-name> --previous
   
   # Verify environment variables
   kubectl -n berlin-stats get deployment berlin-stats -o yaml | grep -A 20 "env:"
   
   # Check database connectivity
   kubectl -n berlin-stats exec <pod-name> -- curl postgres.postgres:5432
   ```

3. **Database Connection Error**
   ```bash
   # Verify postgres is running
   kubectl -n postgres get pods
   
   # Check postgres service
   kubectl -n postgres get svc
   
   # Test connection from berlin-stats pod
   kubectl -n berlin-stats exec <pod-name> -- \
     psql -h postgres.postgres.svc.cluster.local -U berlin_stats -d berlin_stats -c "SELECT 1"
   ```

### High Memory/CPU Usage

```bash
# Check resource usage
kubectl -n berlin-stats top pods

# View current resource limits
kubectl -n berlin-stats get deployment berlin-stats -o yaml | grep -A 10 "resources:"

# Adjust if needed in berlin-stats/manifest.yaml:
# resources:
#   requests:
#     cpu: 50m
#     memory: 128Mi
#   limits:
#     memory: 384Mi
```

### Latest Data Not Updating

```bash
# Check if scraper is running
kubectl -n berlin-stats logs deployment/berlin-stats | grep -i "poll\|scrape"

# Check health endpoint
curl -H 'X-Password: YOUR_SECRET_PASSWORD' http://192.0.2.10/berlin-stats/health/scraper

# Check database last update time
kubectl -n postgres exec postgres-0 -- \
  psql -U berlin_stats -d berlin_stats -c \
  "SELECT MAX(time) FROM polizei; SELECT MAX(von) FROM meeting;"
```

## Configuration Files

Configuration files for Berlin Stats are stored in [berlin-stats/](./berlin-stats/) folder:

- **manifest.yaml** - Main deployment config (Namespace, Service, Ingress, Deployment)
- **cronjob.yaml** - Backup scheduled scraping job (runs every 12h)
- **postgres.yaml** - PostgreSQL database config
- **postgres-servicemonitor.yaml** - Prometheus scraping config
- **postgres-exporter.yaml** - Database metrics exporter

## Modifying Configs

If you need to change Berlin Stats configuration:

1. Edit files in [berlin-stats/](./berlin-stats/)
2. Test with `--dry-run`:
   ```bash
   cd ~/k3s-infra
   ./scripts/refresh.sh berlin-stats --dry-run
   ```
3. Apply changes:
   ```bash
   ./scripts/refresh.sh berlin-stats --apply
   ```
4. Commit and push to this repo:
   ```bash
   git add berlin-stats/
   git commit -m "Update Berlin Stats config"
   git push origin main
   ```

## Monitoring

### Real-time Monitoring
```bash
# Watch pod restarts
watch -n 1 'kubectl -n berlin-stats get pods'

# Watch events
kubectl -n berlin-stats get events -w

# Monitor resource usage
watch -n 5 'kubectl -n berlin-stats top pods'
```

### Logs
```bash
# Real-time log streaming
kubectl -n berlin-stats logs -f deployment/berlin-stats

# Last 50 lines
kubectl -n berlin-stats logs deployment/berlin-stats --tail=50

# All logs since pod started
kubectl -n berlin-stats logs deployment/berlin-stats
```

### Metrics
Access Prometheus and Grafana:
- Prometheus: http://192.0.2.10/prometheus
- Grafana: http://192.0.2.10/grafana

Look for `berlin_stats_*` metrics.
