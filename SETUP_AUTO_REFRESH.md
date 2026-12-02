# Refreshing Berlin Stats

Documentation examples use reserved or placeholder values. Replace them with
your cluster address, login, and repository owner before running commands.

When you push code to `your-github-username/berlin_stats`, you want it to auto-update on the K3s cluster.

## How It Works

```
Push to berlin_stats
    ↓
GitHub Actions builds image
    ↓
Image pushed to ghcr.io/your-github-username/berlin_stats:latest
    ↓
Restart the deployment
    ↓
K3s pulls the new image when pods start
```

`imagePullPolicy: Always` does not restart running pods. The Berlin Stats
deployment must currently be restarted after the image is published.
The flat service has separate image-rollout automation.

## Manual Refresh (If Needed)

SSH to Raspberry Pi and trigger refresh:

```bash
ssh pi-user@192.0.2.10

# Navigate to K3s infra repo
cd ~/k3s-infra

# Preview changes
./scripts/refresh.sh berlin-stats --dry-run

# Apply changes
./scripts/refresh.sh berlin-stats --apply

# Monitor pods restarting
kubectl -n berlin-stats rollout status deployment/berlin-stats
```

## Setup on Raspberry Pi (First Time)

### 1. Clone the K3s Infrastructure Repository

```bash
ssh pi-user@192.0.2.10

git clone https://github.com/your-github-username/raspberry-pi-k3s-infra.git ~/k3s-infra
cd ~/k3s-infra
chmod +x scripts/refresh.sh
```

### 2. Verify Kubernetes Access

```bash
# Test kubectl access
sudo kubectl -n berlin-stats get pods

# Should show 3 running pods:
# NAME                            READY   STATUS    RESTARTS   AGE
# berlin-stats-8577b86599-hfjrv   1/1     Running   0          5m
# berlin-stats-8577b86599-pf7rn   1/1     Running   0          5m
# berlin-stats-8577b86599-xgqq8   1/1     Running   0          5m
```

### 3. Test Refresh Script

```bash
# Dry-run to see what would happen
./scripts/refresh.sh berlin-stats --dry-run

# If it works, you're good!
```

### 4. Optional: Setup Automatic Sync via Cron

If you want to periodically pull latest configs:

```bash
# Edit crontab
crontab -e

# Add this line to check for updates every 30 minutes:
*/30 * * * * cd ~/k3s-infra && git pull origin main >> /tmp/k3s-sync.log 2>&1

# View sync logs:
tail -f /tmp/k3s-sync.log
```

## Verifying the Deployment

### Check Pod Status

```bash
kubectl -n berlin-stats get pods -o wide

# Look for:
# - All pods in "Running" state
# - No "ImagePullBackOff" or "CrashLoopBackOff"
# - Age should be recent if just updated
```

### Check Health Endpoint

From your machine (requires network access to 192.0.2.10):

```bash
curl -H 'X-Password: YOUR_SECRET_PASSWORD' http://192.0.2.10/berlin-stats/health/scraper | jq .

# Expected response:
{
  "status": "healthy",
  "last_poll": "2026-11-26T22:00:00Z",
  "hours_since_poll": 0.3,
  "last_result": [120, 2456]
}
```

### View Recent Logs

```bash
# Real-time logs
kubectl -n berlin-stats logs -f deployment/berlin-stats

# Last 50 lines
kubectl -n berlin-stats logs deployment/berlin-stats --tail=50
```

## Troubleshooting

### Pods Not Restarting After Push

**Problem:** You pushed code but pods didn't restart.

**Solution:**
```bash
# Check if image was built
# Go to: https://github.com/your-github-username/berlin_stats/actions
# Wait for "Build and push Docker image" workflow to complete

# Once built, restart the deployment to pull the new image:
sudo kubectl -n berlin-stats rollout restart deployment/berlin-stats

# Monitor progress
kubectl -n berlin-stats rollout status deployment/berlin-stats --timeout=5m
```

### ImagePullBackOff Error

**Problem:** Pods are stuck in ImagePullBackOff state.

**Solution:**
```bash
# Check secret for GitHub Container Registry
sudo kubectl -n berlin-stats get secrets ghcr-secret

# If secret doesn't exist, create it:
sudo kubectl create secret docker-registry ghcr-secret \
  --docker-server=ghcr.io \
  --docker-username=YOUR_GITHUB_USERNAME \
  --docker-password=YOUR_GITHUB_TOKEN \
  -n berlin-stats

# Then restart deployment
sudo kubectl -n berlin-stats rollout restart deployment/berlin-stats
```

### Database Connection Error

**Problem:** App logs show "Cannot connect to database".

**Solution:**
```bash
# Check if PostgreSQL is running
sudo kubectl -n postgres get pods

# Should show postgres-0 running

# Test connection from berlin-stats pod:
POD=$(sudo kubectl -n berlin-stats get pods -o name | head -1)
sudo kubectl -n berlin-stats exec $POD -- \
  psql -h postgres.postgres.svc.cluster.local \
  -U berlin_stats -d berlin_stats -c "SELECT 1"

# If that fails, check postgres secret:
sudo kubectl -n postgres get secrets postgres-auth
```

## Git Workflow

Each time you want to update K8s configs:

```bash
# 1. Make changes to files in this repo
# 2. Test locally (optional):
./scripts/refresh.sh berlin-stats --dry-run

# 3. Apply to cluster:
./scripts/refresh.sh berlin-stats --apply

# 4. Commit and push:
git add .
git commit -m "Update Berlin Stats config: ..."
git push origin main
```

## Monitoring

### Real-Time Pod Restarts
```bash
watch -n 2 'kubectl -n berlin-stats get pods'
```

### Events
```bash
kubectl -n berlin-stats get events -w
```

### Resource Usage
```bash
kubectl -n berlin-stats top pods
```

### Application Metrics
Access Prometheus and Grafana:
- Prometheus: http://192.0.2.10/prometheus
- Grafana: http://192.0.2.10/grafana

Look for `berlin_stats_*` metrics.
