# Raspberry Pi K3s Infrastructure

Centralized Kubernetes configuration for services on a Raspberry Pi K3s cluster.

Documentation examples use reserved or placeholder values. Replace them with
your cluster address, login, and repository owner before running commands.

The service directory is available through the cluster's configured local DNS
name or IP address. HTTPS by IP requires trusting the local CA described below; the links on the page still use
unencrypted HTTP.

## Services

- **Berlin Stats** - Polizei & meeting statistics scraper
  - Code: https://github.com/your-github-username/berlin_stats
  - One replica serves the API and polls for updates every 24 hours.
  - A deployment restart is required to pull a newly published image.

- **Flat service** - Telegram flat listings
  - Code: https://github.com/your-github-username/flat_service_alternative
  - API: `http://<cluster-address>/flat_service/docs`

- **Postgres** - Shared PostgreSQL database for all services

- **Gitea** - Local private GitHub repository mirrors at
  `http://<cluster-address>/gitea/` (normally stopped)

- **Monitoring** - Prometheus + Grafana (kube-prometheus-stack via Helm)

- **PiHole** - DNS filtering

- **Android Reminder** - Android reminder service

## Monitoring web access

Prometheus and Alertmanager use the `/prometheus/` and `/alertmanager/`
subpaths. Preserve their Helm settings on upgrades by including both
subpath files, for example:

Before installing or upgrading the monitoring chart, create the
`monitoring-grafana-admin` Secret in the `default` namespace. The chart reads
the admin username and password from this Secret; do not put the password in
`monitoring/values.yaml` or Git:

```bash
read -r -s -p "Grafana admin password: " grafana_password; echo
if [ -z "$grafana_password" ]; then
  echo "Grafana admin password must not be empty" >&2
  unset grafana_password
  exit 1
fi
set -o pipefail
if ! printf %s "$grafana_password" |
  kubectl -n default create secret generic monitoring-grafana-admin \
    --from-literal=admin-user=admin \
    --from-file=admin-password=/dev/stdin \
    --dry-run=client -o yaml | kubectl apply -f -; then
  unset grafana_password
  exit 1
fi
unset grafana_password
```

```bash
helm upgrade monitoring prometheus-community/kube-prometheus-stack \
  -n default --version 94.1.0 --reuse-values \
  -f monitoring/helm/prometheus-subpath.yaml \
  -f monitoring/helm/alertmanager-subpath.yaml
kubectl apply -f monitoring/ingress.yaml
```

The start page is deployed with `kubectl apply -k start` or
`./scripts/refresh.sh start --apply`. These web settings do not configure
notification destinations.

### Start page HTTPS

The configured local hostname uses a Let's Encrypt certificate, obtained and renewed by the
`start-page-certificate` CronJob using IONOS DNS-01 validation. It creates and
removes a temporary TXT record for the configured ACME challenge; it does not
change the website's DNS records. Pi-hole must resolve the configured local
hostname to the cluster address for local clients. DNS-based validation does not require
opening the Pi to the internet.

The IONOS API key is stored in the `start/ionos-dns-api` Kubernetes Secret, not
in Git. The `start/start-page-public-tls` Secret must exist before the CronJob
runs; its service account can patch only that Secret. ACME account and
certificate keys are stored in the retained local PV at
`/mnt/storage/k3s/start-page-acme`, which must exist on the mounted Storage
disk before deploying. Protect and back up those keys. The ACME account has no
email contact, so monitor failed Jobs and certificate expiry independently.
Check the CronJob with `kubectl -n start get jobs` and inspect failed job logs
with `kubectl -n start logs job/<job-name> -c lego`.

The IP address uses a separate local CA and certificate for the cluster.
The CA and server keys live in `~/.local/share/start-page-tls` on the Pi,
outside Git. Keep the CA key private: anyone with it can issue
certificates trusted by devices that trust this CA. Back it up securely.

Copy only `ca.crt` to each device over a trusted channel, for example:

```bash
scp pi-user@192.0.2.10:.local/share/start-page-tls/ca.crt ./raspberry-pi-ca.crt
```

Install that certificate as a trusted root on each device. HTTP remains
available. Traefik uses this certificate as its default for connections without
SNI, including IP-address connections; this also affects the certificate
presented by other HTTPS routes, which are not otherwise configured here.

The server certificate is valid for one year. To renew it on the Pi using the
existing CA, run:

```bash
cd ~/.local/share/start-page-tls
umask 077
openssl req -new -newkey rsa:2048 -nodes -keyout server.key -out server.csr \
  -subj '/CN=192.0.2.10'
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
  -out server.crt -days 365 -sha256 -extfile server.ext
kubectl -n default create secret tls start-page-tls --cert=server.crt \
  --key=server.key --dry-run=client -o yaml | kubectl apply -f -
```

Set `KUBECONFIG="$HOME/.kube/config"` on the Pi before the Kubernetes commands.
The certificate's IP SAN in `server.ext` must match the cluster address.

## PostgreSQL storage

PostgreSQL uses the retained `postgres-storage` local PV at
`/mnt/storage/k3s/postgres` on the storage node. The `Storage` disk must be mounted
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

## Gitea and GitHub backups

Gitea uses a dedicated `gitea` PostgreSQL database and login. Its retained
local PV is `/mnt/storage/k3s/gitea` on the storage node, and the pod checks that
`/dev/sda2` is mounted at `/mnt/storage` before starting. The 20 GiB PV size
is not a filesystem quota. If the device name changes, update the mount
check only after identifying the Storage disk. The installation has a local
login, disables public registration, and forces new repositories private.
The HTTP ingress is unencrypted and is intended only for the trusted LAN.

Gitea is normally stopped to save memory. The discovery and snapshot CronJobs
are suspended: GitHub mirrors are not refreshed and new snapshots are not made
until explicitly resumed or run. Existing Git data, snapshots, and the Gitea
database are retained. To start Gitea temporarily on the Pi:

```bash
export KUBECONFIG="$HOME/.kube/config"
kubectl -n gitea scale deployment/gitea --replicas=1
kubectl -n gitea rollout status deployment/gitea --timeout=5m
```

Starting Gitea alone does not guarantee an immediate mirror refresh. When
finished, stop it with `kubectl -n gitea scale deployment/gitea --replicas=0`.
Reapplying the repository configuration also restores the stopped state.

The `gitea-database` Secret contains the database password. The
`gitea-mirror-auth` Secret contains a repository-scoped Gitea API token. Keep
these out of Git. Gitea also writes its configuration and database
credentials to its Storage volume.

The `github-mirror-auth` Secret must contain a GitHub fine-grained personal
access token owned by the configured GitHub account, with access to its repositories and read-only
Contents and Metadata permissions. Never put the token in Git or a shell
command line. Gitea also stores the token in plaintext in the local bare
repositories' Git configuration, outside Git history. Access to these files
is restricted by the owner-only `/mnt/storage/k3s/gitea/data/git` directory;
protect the Storage disk and Kubernetes Secrets accordingly. Once the
namespace exists, create the Secret from a terminal on the Pi:

```bash
export KUBECONFIG="$HOME/.kube/config"
read -r -s -p "GitHub token: " token; echo
test -n "$token" && printf %s "$token" | kubectl -n gitea create secret generic github-mirror-auth --from-file=token=/dev/stdin
unset token
```

Apply with `kubectl apply -k gitea`. When enabled, the discovery CronJob runs daily and
creates private pull mirrors for the authenticated account's own repositories,
including forks. Existing mirrors are refreshed by Gitea every 24 hours.
Failures are reported in job logs; check Gitea mirror status as well because
discovery job success alone does not establish that later mirror pulls
succeeded. If the GitHub token is rotated, update the Secret; the discovery
job updates existing mirror credentials on its next run. A token restricted to
selected repositories will silently exclude repositories it cannot list.
To replace the Secret without exposing the token, run on the Pi:

```bash
read -r -s -p "New GitHub token: " token; echo
test -n "$token" && printf %s "$token" | kubectl -n gitea create secret generic github-mirror-auth --from-file=token=/dev/stdin --dry-run=client -o yaml | kubectl apply -f -
unset token
```

When enabled, a separate daily job writes verified Git bundles to
`/mnt/storage/k3s/gitea/data/github-snapshots/YYYY-MM-DD/`, retaining at least
14 days. Restore a bundle with `git clone --bare path/to/repository.bundle`.
Bundles preserve Git refs and history, but not Git LFS objects, Gitea's
database, or configuration. Migration requests LFS objects, but verify LFS
content separately; a bundle alone is not an LFS backup. Mirrors and
snapshots share the Storage disk and do not protect against its failure.
Mirror pruning is disabled, but force-pushed source refs can still change; older
bundles provide only a limited retention window. GitHub Issues, pull requests,
release assets, and repositories outside the account are not backed up.

```bash
kubectl -n gitea get cronjobs,jobs,pods
kubectl -n gitea logs job/<job-name>
```

## Directory Structure

```
.
├── berlin-stats/              # Berlin Stats deployment config
│   ├── manifest.yaml          # Deployment, Service, Ingress
│   ├── cronjob.yaml           # Backup scraping job (12h intervals)
│   └── ...monitoring files
├── flat-service/              # Flat service, Redis, and ingress
├── gitea/                     # Gitea, GitHub mirrors, and Git snapshots
├── start/                     # Static service directory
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
ssh <pi-user>@<cluster-address>
cd ~/k3s-infra  # or clone your infrastructure repository here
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

Flat service images are built by GitHub Actions and automatically rolled out
by the in-cluster image updater. Berlin Stats images are built by GitHub
Actions, but currently require a manual deployment restart.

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
curl -H "X-Password: $SECRET_PASSWORD" http://192.0.2.10/berlin-stats/health/scraper | jq .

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

1. **Code changes** → Push to your Berlin Stats repository
2. **GitHub Actions** → Builds Docker image (arm64)
3. **Image registry** → Pushed to your configured GHCR image
4. **K3s cluster** → Restart the deployment to pull the new image
5. **Pods restart** → New code is running

### For Infrastructure Changes

1. **Config changes** → Edit files in this repo
2. **Test locally** → `./scripts/refresh.sh berlin-stats --dry-run`
3. **Apply to cluster** → `./scripts/refresh.sh berlin-stats --apply`
4. **Commit to git** → `git add . && git commit -m "..."` 
5. **Push** → `git push origin main`

## Important Notes

### Separation of Concerns

- **Code (Berlin Stats repository)** - Application code, Dockerfile, CI/CD
  - Contains: `main.py`, `scrap.py`, `Dockerfile`, `.github/workflows/`
  - K8s files: Only `k8s/manifest.yaml` for berlin-stats deployment
  
- **Infrastructure repository** - All K8s configs
  - Contains: Deployment configs for all services
  - Manages: Postgres, monitoring, networking, refreshing

### Auto-Update Mechanism

```yaml
# In berlin-stats/manifest.yaml:
imagePullPolicy: Always    # Always pull latest image
```

This pulls the current image when a pod starts. It does not detect new images
or restart existing pods; use `kubectl rollout restart` for Berlin Stats.
Flat service has a separate image updater described above.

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
# Open the Grafana URL configured for your cluster.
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
additional space. The disk must be mounted there on the storage node before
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
