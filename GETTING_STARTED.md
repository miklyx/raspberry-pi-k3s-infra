# K3s Infrastructure Setup Complete! ✅

Documentation examples use reserved or placeholder values. Replace them with
your cluster address, login, and repository owner before running commands.

## What's Done

You now have a **clean separation** between code and infrastructure:

### `your-github-username/berlin_stats` (Code Repository)
- Application code: `main.py`, `scrap.py`, etc.
- Docker config: `Dockerfile`
- CI/CD: `.github/workflows/`
- K8s deployment: `k8s/manifest.yaml` **ONLY** (Berlin Stats app)

### `your-github-username/raspberry-pi-k3s-infra` (Infrastructure Repository)
- Centralized K8s configs for all services
- Berlin Stats: deployment, service, ingress, cronjob
- PostgreSQL, monitoring, PiHole
- Refresh scripts for syncing configs to cluster

---

## How to Trigger Refresh

### 1. **Automatic Refresh (When You Push Code)**

Push to `your-github-username/berlin_stats` → GitHub Actions builds image → K3s auto-pulls → ✅ Done!

```bash
cd ~/berlin_stats
git commit -am "Fix scraper bug"
git push origin main
# Wait 5-10 minutes for:
# - GitHub Actions to build
# - K3s to pull new image
# - Pods to restart
```

**Check status:**
```bash
# From your machine (replace the example address and password)
curl -H 'X-Password: YOUR_SECRET_PASSWORD' http://192.0.2.10/berlin-stats/health/scraper | jq .
```

---

### 2. **Manual Refresh (For Config Changes)**

SSH to Raspberry Pi and run:

```bash
ssh pi-user@192.0.2.10

# Navigate to infra repo
cd ~/k3s-infra

# Preview changes
./scripts/refresh.sh berlin-stats --dry-run

# Apply changes
./scripts/refresh.sh berlin-stats --apply

# Monitor rollout
kubectl -n berlin-stats rollout status deployment/berlin-stats
```

---

### 3. **Force Pods to Restart**

If you need to restart immediately without changing configs:

```bash
ssh pi-user@192.0.2.10

# Restart deployment
sudo kubectl -n berlin-stats rollout restart deployment/berlin-stats

# Monitor progress
kubectl -n berlin-stats rollout status deployment/berlin-stats --timeout=5m
```

---

## Workflow Going Forward

### For Code Changes (Application Updates)

```
1. Edit code in your-github-username/berlin_stats
2. Test locally
3. Push to GitHub
4. GitHub Actions builds Docker image
5. K3s auto-pulls new image
6. Pods restart automatically ✅
```

**Example:**
```bash
cd ~/berlin_stats
git add scrap.py
git commit -m "Fix parsing error"
git push
# Check status after 5-10 minutes
```

### For Infrastructure Changes (Config Updates)

```
1. Edit K8s configs in your-github-username/raspberry-pi-k3s-infra
2. Test with --dry-run on Pi
3. Apply with --apply
4. Commit and push to GitHub
```

**Example:**
```bash
cd ~/k3s-infra

# Edit config
nano berlin-stats/manifest.yaml

# Test
./scripts/refresh.sh berlin-stats --dry-run

# Apply
./scripts/refresh.sh berlin-stats --apply

# Commit
git add berlin-stats/manifest.yaml
git commit -m "Increase memory limit"
git push
```

---

## Verify Everything Works

### 1. Check Pods are Running
```bash
ssh pi-user@192.0.2.10
kubectl -n berlin-stats get pods

# Should show 3 running pods
```

### 2. Check Health Endpoint
```bash
curl -H 'X-Password: YOUR_SECRET_PASSWORD' http://192.0.2.10/berlin-stats/health/scraper | jq .
```

### 3. Check Recent Logs
```bash
kubectl -n berlin-stats logs deployment/berlin-stats --tail=20
```

---

## Important Files

### In `your-github-username/berlin_stats`:
- **k8s/manifest.yaml** - Deployment, Service, Ingress for Berlin Stats
  - Should ONLY define berlin-stats app
  - No postgres, no grafana, no unrelated services

### In `your-github-username/raspberry-pi-k3s-infra`:
- **berlin-stats/manifest.yaml** - Same content, but managed here
- **berlin-stats/cronjob.yaml** - Backup scraping job
- **scripts/refresh.sh** - Apply K8s configs to cluster
- **README.md** - Full documentation
- **SETUP_AUTO_REFRESH.md** - Setup instructions

---

## Troubleshooting

### "Pods not restarting after push"
1. Check GitHub Actions build: https://github.com/your-github-username/berlin_stats/actions
2. Wait for build to complete (5-10 minutes)
3. Pods will auto-restart when image is available
4. If still stuck: `kubectl -n berlin-stats rollout restart deployment/berlin-stats`

### "ImagePullBackOff error"
```bash
# GitHub auth issue, check secret:
sudo kubectl -n berlin-stats get secrets ghcr-secret

# If missing, create:
sudo kubectl create secret docker-registry ghcr-secret \
  --docker-server=ghcr.io \
  --docker-username=YOUR_USERNAME \
  --docker-password=YOUR_TOKEN \
  -n berlin-stats
```

### "Database connection error"
```bash
# Check PostgreSQL is running:
sudo kubectl -n postgres get pods

# Should show postgres-0 running
```

---

## Next Steps

1. ✅ Repos are set up and pushed to GitHub
2. ✅ K3s infrastructure on Pi is configured
3. ✅ Refresh mechanism is in place

### To complete setup on Raspberry Pi:

```bash
ssh pi-user@192.0.2.10

# Already done during setup:
# cd ~/k3s-infra
# chmod +x scripts/refresh.sh

# Optional: Add to crontab for periodic sync
crontab -e
# Add: */30 * * * * cd ~/k3s-infra && git pull origin main >> /tmp/k3s-sync.log 2>&1
```

### To test everything works:

```bash
# From your machine
curl -H 'X-Password: YOUR_SECRET_PASSWORD' http://192.0.2.10/berlin-stats/health/scraper | jq .

# Should show:
# {
#   "status": "healthy",
#   "last_poll": "2026-11-26T22:00:00Z",
#   ...
# }
```

---

## Summary

✅ **Code and infrastructure are now separated**
- berlin_stats repo: Application code only
- raspberry-pi-k3s-infra repo: K8s configs only

✅ **Auto-refresh works**
- Push code → GitHub Actions builds → K3s pulls → Pods restart
- Takes 5-10 minutes automatically

✅ **Manual refresh available**
- Use `./scripts/refresh.sh` on Pi for config changes
- Use `kubectl rollout restart` for immediate restart

✅ **Everything is documented**
- README.md: Overview and quick start
- SETUP_AUTO_REFRESH.md: Complete setup guide
- BERLIN_STATS_DEPLOYMENT.md: Detailed troubleshooting

🎉 **You're all set!**
