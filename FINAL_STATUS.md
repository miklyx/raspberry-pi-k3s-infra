# K3s Infrastructure - Final Status

Documentation examples use reserved or placeholder values. Replace them with
your cluster address, login, and repository owner before running commands.

**Last Update:** 2026-11-26  
**Repository:** https://github.com/your-github-username/raspberry-pi-k3s-infra

## ✅ Completed Tasks

### 1. Infrastructure Separation ✓
- Moved all K3s configurations from berlin_stats repo to centralized raspberry-pi-k3s-infra
- Berlin Stats now only contains application code and Dockerfile
- Infrastructure configs managed independently

### 2. Auto-Refresh Mechanism ✓
- **Trigger:** Push to `your-github-username/berlin_stats` repository
- **Pipeline:** GitHub Actions → builds Docker image → pushes to ghcr.io
- **Deployment:** K3s automatically pulls image (imagePullPolicy: Always) and restarts pods
- **Time:** 5-10 minutes from push to updated deployment
- **Result:** Zero-manual-action deployments

### 3. Manual Refresh Script ✓
```bash
./scripts/refresh.sh berlin-stats --apply  # Update from git
./scripts/refresh.sh all --apply           # Update all services
```

### 4. Monitoring Stack Deployed ✓
- **Prometheus** - Metrics collection (port 9090)
  - Access: `kubectl port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090`
  
- **Grafana** - Dashboards & visualization (port 3000)
  - Access: `kubectl port-forward svc/monitoring-grafana 3000:80`
  - Credentials: credentials configured through a Kubernetes Secret
  
- **Alertmanager** - Alert management (port 9093)
  - Access: `kubectl port-forward svc/monitoring-kube-prometheus-alertmanager 9093:9093`

## 🏃 Services Running

```
Namespace: berlin-stats
├── berlin-stats (3 pods) - Polizei & meeting statistics scraper
└── Status: ✅ Running, auto-updates on code push

Namespace: default
├── Prometheus (1 pod) - Metrics collection
├── Grafana (1 pod) - Dashboards
├── Alertmanager (1 pod) - Alerts
├── Node Exporter (1 pod) - Node metrics
└── Status: ✅ All running

Namespace: pihole
├── PiHole (DNS filtering)
└── Status: ✅ Running

Namespace: android-reminder
└── Android Reminder Service
└── Status: ✅ Running
```

## 📋 Directory Structure

```
raspberry-pi-k3s-infra/
├── README.md                           # Main documentation
├── FINAL_STATUS.md                     # This file
├── BERLIN_STATS_DEPLOYMENT.md          # Deployment guide
├── GETTING_STARTED.md                  # Quick start
├── SETUP_AUTO_REFRESH.md               # Auto-refresh setup
│
├── berlin-stats/
│   ├── manifest.yaml                   # Deployment config
│   ├── cronjob.yaml                    # Backup jobs
│   └── kustomization.yaml              # Kustomize config
│
├── postgres/
│   └── postgres.yaml                   # PostgreSQL deployment
│
├── monitoring/
│   ├── values.yaml                     # Helm chart values
│   └── ingress.yaml                    # (Removed - use port-forward)
│
├── pihole/
│   └── ...
│
├── android-reminder/
│   └── ...
│
└── scripts/
    ├── refresh.sh                      # K8s config refresh script
    └── webhook.sh                      # GitHub webhook handler
```

## 🚀 Auto-Update Workflow

```
Developer pushes code to your-github-username/berlin_stats
         ↓
GitHub Actions workflow triggered
         ↓
Runs: docker build → docker push to ghcr.io/your-github-username/berlin_stats:latest
         ↓
K3s controller detects new image (imagePullPolicy: Always)
         ↓
Pulls new image from registry
         ↓
Terminates old pods
         ↓
Starts new pods with updated code
         ↓
✅ Berlin Stats updated and running (5-10 min total)
```

## 🔧 Manual Deployment

```bash
# SSH to Raspberry Pi
ssh pi-user@192.0.2.10
cd ~/k3s-infra

# Option 1: Use refresh script
./scripts/refresh.sh berlin-stats --apply

# Option 2: Manual kubectl
kubectl apply -f berlin-stats/manifest.yaml

# Verify deployment
kubectl -n berlin-stats rollout status deployment/berlin-stats --timeout=5m
```

## 📊 Monitoring Access

### Prometheus
```bash
kubectl port-forward -n default svc/monitoring-kube-prometheus-prometheus 9090:9090
# http://localhost:9090
```

### Grafana  
```bash
kubectl port-forward -n default svc/monitoring-grafana 3000:80
# http://localhost:3000 (credentials configured through a Kubernetes Secret)
```

### Alertmanager
```bash
kubectl port-forward -n default svc/monitoring-kube-prometheus-alertmanager 9093:9093
# http://localhost:9093
```

## 🔐 Security Notes

- Secrets (database passwords, tokens) are **NOT** stored in git
- Create secrets manually with `kubectl create secret`
- Berlin Stats requires API key for access
- PiHole accessible via `/pihole/admin`

## ⚠️ Known Limitations

1. **Monitoring Ingress**: Prometheus and Alertmanager don't have public ingress
   - Reason: Traefik path-based routing complex with their URL patterns
   - Solution: Use `kubectl port-forward` for local access

2. **Grafana Public Access**: Intentionally not exposed
   - Reason: Security best practice, internal monitoring only
   - Solution: Use `kubectl port-forward` or configure VPN

3. **Git Connectivity**: Pi may not have internet access
   - Solution: Use `scp` to copy configs, or set up Helm directly on Pi

## 📝 Recent Changes

### Latest Commits
1. Remove monitoring ingress - access via port-forward
2. Update monitoring access instructions
3. Initial infrastructure setup with auto-refresh

## 🔄 Future Improvements

- [ ] GitHub webhook integration for automatic refresh
- [ ] Persistent logging for refresh operations
- [ ] Backup automation with S3/cloud storage
- [ ] Public monitoring dashboard (behind auth)
- [ ] Multi-service deployments
- [ ] GitOps workflow with ArgoCD

## 📞 Support

For issues with:
- **Berlin Stats deployment**: See [BERLIN_STATS_DEPLOYMENT.md](./BERLIN_STATS_DEPLOYMENT.md)
- **Getting started**: See [GETTING_STARTED.md](./GETTING_STARTED.md)
- **Auto-refresh setup**: See [SETUP_AUTO_REFRESH.md](./SETUP_AUTO_REFRESH.md)

## Repository

- **GitHub**: https://github.com/your-github-username/raspberry-pi-k3s-infra
- **K3s Cluster**: 192.0.2.10
- **Status Check**: `ssh pi-user@192.0.2.10 'sudo kubectl get pods -A'`
