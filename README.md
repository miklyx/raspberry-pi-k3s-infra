# Raspberry Pi K3s Infrastructure

Centralized Kubernetes configuration for all services on Raspberry Pi K3s cluster (192.168.178.29).

## Services

- **Berlin Stats** - Polizei & meeting statistics scraper
  - Code: https://github.com/miklyx/berlin_stats
  - Auto-updates when code is pushed (via imagePullPolicy: Always)

- **Flat service** - Telegram flat listings
  - Code: https://github.com/miklyx/flat_service_alternative
  - API: http://192.168.178.29/flat_service/docs

- **Postgres** - Shared PostgreSQL database for all services

- **Monitoring** - Prometheus + Grafana (kube-prometheus-stack via Helm)

- **PiHole** - DNS filtering

- **Android Reminder** - Android reminder service

## PostgreSQL storage

PostgreSQL uses the retained `postgres-storage` local PV at
`/mnt/storage/k3s/postgres` on node `kuliki`. The `Storage` disk must be mounted
there before the pod starts. The 5 GiB PV capacity is not a filesystem
quota. Its PVC and StatefulSet are defined in `postgres/storage.yaml` and
`postgres/postgres.yaml`.

The previous `data-postgres-0` PVC remains on the system disk as a
pre-migration copy; its PV has `Retain` reclaim policy. It does not contain
writes made after the migration and is not a substitute for regular backups.

## Flat service

The service uses the `flats` database on the shared PostgreSQL server and an
in-cluster Redis cache. Redis is ephemeral; PostgreSQL is the source of truth.
The deployment uses a single replica to avoid concurrent Telegram sessions.
On an empty database, the first refresh records the latest Telegram message as
the starting point without importing older listings. Later refreshes run every
15 minutes.

Before deploying, create the `flats` database and its dedicated login, and
create `flat-service-auth` in the `flat-service` namespace with
`FLATS_ACCU_PG`, `PY_API_ID`, `PY_API_HASH`, `PY_SESSION`,
`PY_CHANNEL_USERNAME`, and `PY_CHANNEL_USERNAME_EXTRA`. Create a
`ghcr-secret` image pull Secret in the same namespace. Keep all credentials
out of Git. The application repository provides `telegram_login.py` to
authorize a local session.

Apply `flat-service/manifest.yaml` and `monitoring/metrics.yaml` after creating
the prerequisites, then apply `flat-service/rollout.yaml`. The API and
documentation are available at `/flat_service/` and `/flat_service/docs`.
After GitHub Actions publishes an image, a Kubernetes CronJob checks GHCR every
five minutes and updates the deployment to the image digest. It does nothing
when the digest is unchanged. Check its most recent jobs with:

```bash
kubectl -n flat-service get jobs
kubectl -n flat-service rollout status deployment/flat-service
```

## Directory Structure

```
.
├── berlin-stats/              # Berlin Stats deployment config
│   ├── manifest.yaml          # Deployment, Service, Ingress
│   ├── cronjob.yaml           # Backup scraping job (12h intervals)
│   └── ...monitoring files
├── flat-service/              # Flat service, Redis, and ingress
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
curl -H "X-Password: $SECRET_PASSWORD" http://192.168.178.29/berlin-stats/health/scraper | jq .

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
# Open http://192.168.178.29/grafana/
```

The **Services and database** dashboard shows service availability, HTTP
requests routed through Traefik, database sizes, table row estimates and
PostgreSQL statement executions. Metrics start accumulating after their
collectors are installed. Internal HTTP requests that bypass Traefik are not
counted. Service availability is also measured with TCP probes from inside
the cluster, including Pi-hole; these do not validate HTTP or SQL responses.
Add new services to the `service-connectivity` Probe in `monitoring/metrics.yaml`.
Table row counts and their changes are estimates; statement counts
can be affected by PostgreSQL statistics resets or eviction.

The PostgreSQL exporters connect to `berlin_stats` and `flats` respectively
and report table metrics for each database. Database sizes and statement
counts cover the PostgreSQL server. Adding another database with tables
requires configuring a separate exporter target.

Prometheus stores its history on the `Storage` disk at
`/mnt/storage/k3s/prometheus`, using the retained 10 GiB local PV in
`monitoring/storage.yaml`. The chart configures 30-day and 8 GB retention.
The local PV size is not a filesystem quota; WAL and other files can use
additional space. The disk must be mounted there on node `kuliki` before
Prometheus starts. Existing history from before this volume was attached
was stored temporarily and is not preserved.

The exporter uses the `postgres-exporter-auth` Secret in the `postgres`
namespace and the PostgreSQL role `prometheus_exporter` with `pg_monitor`.
The Secret is not stored in Git. Its SQL metric requires `pg_stat_statements`
to be preloaded by PostgreSQL and installed in `berlin_stats`. The current
server has `shared_preload_libraries` set via `ALTER SYSTEM`, which persists
in its data volume. On a replacement database, configure that setting,
restart PostgreSQL, create the extension, and recreate the role and Secret
before applying `monitoring/metrics.yaml`.

For a fresh PostgreSQL instance with no other preloaded libraries, initialize
the monitoring prerequisites once (these commands create a new role and
Secret and restart PostgreSQL):

```bash
password="$(openssl rand -hex 32)"
printf '%s' "$password" | kubectl -n postgres create secret generic postgres-exporter-auth --from-file=password=/dev/stdin
printf "CREATE ROLE prometheus_exporter LOGIN PASSWORD '%s'; GRANT pg_monitor TO prometheus_exporter;\n" "$password" |
  kubectl -n postgres exec -i postgres-0 -- psql -v ON_ERROR_STOP=1 -U postgres -d postgres
unset password
kubectl -n postgres exec postgres-0 -- psql -v ON_ERROR_STOP=1 -U postgres -d postgres -c "ALTER SYSTEM SET shared_preload_libraries = 'pg_stat_statements'"
kubectl -n postgres rollout restart statefulset/postgres
kubectl -n postgres rollout status statefulset/postgres --timeout=180s
kubectl -n postgres exec postgres-0 -- psql -v ON_ERROR_STOP=1 -U postgres -d berlin_stats -c "CREATE EXTENSION IF NOT EXISTS pg_stat_statements"
```

If other libraries are already configured, include them in
`shared_preload_libraries` instead of overwriting them.

Apply the collectors and dashboard without a Helm upgrade:

```bash
kubectl apply -f monitoring/metrics.yaml
kubectl apply -f monitoring/dashboard.yaml
```

### Alertmanager
```bash
# Via kubectl port-forward
kubectl port-forward -n default svc/monitoring-kube-prometheus-alertmanager 9093:9093

# Then navigate to: http://localhost:9093
```

**Note:** Prometheus and Alertmanager can be accessed via port-forward.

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
