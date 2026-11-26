# Raspberry Pi K3s Infrastructure

Centralized Kubernetes configuration for all services on Raspberry Pi K3s cluster (192.168.178.29).

## Services

- **Berlin Stats** - Polizei & meeting statistics scraper
  - Code: https://github.com/miklyx/berlin_stats
  - Auto-updates when code is pushed (via imagePullPolicy: Always)

- **Postgres** - Shared PostgreSQL database for all services

- **Monitoring** - Prometheus + Grafana (kube-prometheus-stack via Helm)

- **PiHole** - DNS filtering

- **Android Reminder** - Android reminder service

## Directory Structure

```
.
├── berlin-stats/              # Berlin Stats deployment config
│   ├── manifest.yaml          # Deployment, Service, Ingress
│   ├── cronjob.yaml           # Backup scraping job (12h intervals)
│   └── ...monitoring files
├── postgres/                  # Shared PostgreSQL
│   └── postgres.yaml
├── monitoring/                # Prometheus + Grafana
│   └── values.yaml            # kube-prometheus-stack Helm values
├── pihole/                    # PiHole DNS
├── android-reminder/          # Android Reminder app
├── scripts/
│   ├── refresh.sh             # Apply K8s configs to cluster
│   └── webhook.sh             # GitHub webhook handler (optional)
├── BERLIN_STATS_DEPLOYMENT.md # Berlin Stats deployment guide
└── README.md
```

## Quick Start

### 1. SSH to Raspberry Pi

```bash
ssh kuliki@192.168.178.29
cd ~/k3s-infra  # or clone: git clone https://github.com/miklyx/raspberry-pi-k3s-infra.git ~/k3s-infra
```

### 2. Refresh Berlin Stats Config

```bash
# Preview changes
./scripts/refresh.sh berlin-stats --dry-run

# Apply changes
./scripts/refresh.sh berlin-stats --apply

# Monitor rollout
kubectl -n berlin-stats rollout status deployment/berlin-stats
```

### 3. Auto-Update on Code Push

When you push to `miklyx/berlin_stats`:
1. ✅ GitHub Actions builds image → `ghcr.io/miklyx/berlin_stats:latest`
2. 🔄 K3s pulls new image (imagePullPolicy: Always)
3. 🚀 Pods restart automatically

**Expected time:** 5-10 minutes

## Usage

### Manual Config Updates

```bash
# Update specific service
./scripts/refresh.sh berlin-stats --apply
./scripts/refresh.sh postgres --apply
./scripts/refresh.sh monitoring --apply

# Update all services
./scripts/refresh.sh all --apply

# Dry-run to preview
./scripts/refresh.sh all --dry-run

# Help
./scripts/refresh.sh --help
```

### Verify Deployment

```bash
# Check pod status
kubectl -n berlin-stats get pods

# Check health
curl -H 'X-Password: acabdata' http://192.168.178.29/berlin-stats/health/scraper | jq .

# Check logs
kubectl -n berlin-stats logs deployment/berlin-stats -f
```

### Auto-Sync via Cron (Optional)

```bash
# Add to crontab to sync every 30 minutes
crontab -e

# Add line:
*/30 * * * * cd ~/k3s-infra && git pull origin main && ./scripts/refresh.sh >> /tmp/k3s-refresh.log 2>&1
```

## Workflow

### For Berlin Stats Development

1. **Code changes** → Push to `miklyx/berlin_stats`
2. **GitHub Actions** → Builds Docker image (arm64)
3. **Image registry** → Pushed to `ghcr.io/miklyx/berlin_stats:latest`
4. **K3s cluster** → Automatically pulls new image (imagePullPolicy: Always)
5. **Pods restart** → New code is running

### For Infrastructure Changes

1. **Config changes** → Edit files in this repo
2. **Test locally** → `./scripts/refresh.sh berlin-stats --dry-run`
3. **Apply to cluster** → `./scripts/refresh.sh berlin-stats --apply`
4. **Commit to git** → `git add . && git commit -m "..."` 
5. **Push** → `git push origin main`

## Important Notes

### Separation of Concerns

- **Code (miklyx/berlin_stats)** - Application code, Dockerfile, CI/CD
  - Contains: `main.py`, `scrap.py`, `Dockerfile`, `.github/workflows/`
  - K8s files: Only `k8s/manifest.yaml` for berlin-stats deployment
  
- **Infrastructure (miklyx/raspberry-pi-k3s-infra)** - All K8s configs
  - Contains: Deployment configs for all services
  - Manages: Postgres, monitoring, networking, refreshing

### Auto-Update Mechanism

```yaml
# In berlin-stats/manifest.yaml:
imagePullPolicy: Always    # Always pull latest image
```

This ensures that when new image is pushed to registry, K3s will:
1. Detect the new tag with `:latest`
2. Pull the new image
3. Restart pods with new code

**Note:** Set `imagePullPolicy: IfNotPresent` if you want to manually trigger updates.

## Secrets Management

⚠️ Secrets are NOT stored in git. Create manually:

```bash
# Berlin Stats
kubectl -n berlin-stats create secret generic berlin-stats \
  --from-literal=SECRET_PASSWORD='your-secret'

kubectl -n berlin-stats create secret generic berlin-stats-db \
  --from-literal=DATABASE_URL='postgresql://...'

# PostgreSQL
kubectl -n postgres create secret generic postgres-auth \
  --from-literal=POSTGRES_PASSWORD='your-password'

# Docker registry (GitHub Packages)
kubectl create secret docker-registry ghcr-secret \
  --docker-server=ghcr.io \
  --docker-username=YOUR_USERNAME \
  --docker-password=YOUR_TOKEN
```

## Monitoring

Access monitoring stack:

### Prometheus
```bash
# Via kubectl port-forward
kubectl port-forward -n default svc/monitoring-kube-prometheus-prometheus 9090:9090

# Then navigate to: http://localhost:9090
```

### Grafana  
```bash
# Via kubectl port-forward
kubectl port-forward -n default svc/monitoring-grafana 3000:80

# Then navigate to: http://localhost:3000
# Default credentials: admin/admin
```

### Alertmanager
```bash
# Via kubectl port-forward
kubectl port-forward -n default svc/monitoring-kube-prometheus-alertmanager 9093:9093

# Then navigate to: http://localhost:9093
```

**Note:** Prometheus and Alertmanager are deployed but accessed via port-forward due to Traefik routing complexity with their URL path patterns. Grafana is intentionally not exposed via public ingress for security.

### Prometheus Queries
Common metrics for Berlin Stats:
- `up{job="berlin-stats"}` - Service up/down status
- `rate(http_requests_total[5m])` - Request rate
- `container_memory_usage_bytes{pod=~"berlin-stats.*"}` - Memory usage

## Troubleshooting

### Pods Not Restarting After Code Push

```bash
# Check image pull status
kubectl -n berlin-stats describe pod <pod-name>

# Manually restart if needed
kubectl -n berlin-stats rollout restart deployment/berlin-stats

# Monitor progress
kubectl -n berlin-stats rollout status deployment/berlin-stats --timeout=5m
```

### Config Apply Failed

```bash
# Preview with dry-run
./scripts/refresh.sh berlin-stats --dry-run

# Check kubectl syntax
kubectl apply -f berlin-stats/manifest.yaml --dry-run=server

# View detailed error
kubectl apply -f berlin-stats/manifest.yaml --validate=true
```

### Monitoring Components Not Responding

```bash
# Check if monitoring namespace/pods exist
kubectl get pods -n default | grep monitoring

# Restart monitoring stack
helm upgrade monitoring prometheus-community/kube-prometheus-stack -n default -f monitoring/values.yaml
```

See [BERLIN_STATS_DEPLOYMENT.md](./BERLIN_STATS_DEPLOYMENT.md) for detailed troubleshooting.
