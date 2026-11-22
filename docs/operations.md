# Deployment, Operations, Maintenance & Troubleshooting Guide

## 1. Overview & Purpose

This guide is the unified operational runbook for the **Automated CI/CD Deployment and Monitoring Platform for a Dockerized Nginx Website**.

It consolidates installation procedures, self-hosted GitHub Actions runner configuration, day-2 operations, maintenance standards, security hardening guidelines, backup/disaster recovery protocols, and a comprehensive troubleshooting runbook.

---

## 2. Prerequisites & System Requirements

Before setting up or maintaining the environment, ensure the following requirements are met:

- **Virtualization**: VMware Workstation, Fusion, or ESXi.
- **Operating System**: Ubuntu Linux 22.04 LTS or 24.04 LTS (x86_64).
- **Compute Resources**: Minimum 2 vCPU, 4 GB RAM, 20 GB free disk space.
- **Network**: Active internet connectivity with outbound access to `github.com` and `ghcr.io`.
- **Accounts & Access**: GitHub account with administrator or write access to the repository.

---

## 3. Initial Environment & Host Setup

### 3.1 Network Configuration
Verify the host IP address on Ubuntu:
```bash
ip -4 addr show
```
Note the assigned interface IP (e.g., `192.168.136.130`). This IP is used to access the web application, Grafana, and Prometheus from external hosts.

### 3.2 Package Installation
Update repository lists and install required base utilities:
```bash
sudo apt update && sudo apt install -y git curl wget jq python3
```

### 3.3 Docker Engine & Compose Installation
Follow official Docker installation steps for Ubuntu:
```bash
# Add Docker's official GPG key
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

# Add the repository to Apt sources
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
  $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
  sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

# Install Docker packages
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Grant user permissions (avoiding sudo for docker commands)
sudo usermod -aG docker "$USER"
newgrp docker
```

Verify installation:
```bash
docker --version
docker compose version
```

### 3.4 Clone the Repository
```bash
git clone https://github.com/Eriksomethingsomething/docker-web-cicd.git
cd docker-web-cicd
```

---

## 4. Self-Hosted GitHub Actions Runner Setup

The continuous deployment stage executes on a self-hosted runner operating inside the Ubuntu environment.

### 4.1 Register the Runner in GitHub
1. Navigate to your repository on GitHub: **Settings → Actions → Runners**.
2. Click **New self-hosted runner**.
3. Select **OS: Linux**, **Architecture: x64**.
4. Create a dedicated directory and download the runner package:
   ```bash
   mkdir -p ~/actions-runner && cd ~/actions-runner
   curl -o actions-runner-linux-x64.tar.gz -L https://github.com/actions/runner/releases/download/v2.321.0/actions-runner-linux-x64-2.321.0.tar.gz
   tar xzf actions-runner-linux-x64.tar.gz
   ```
5. Configure the runner using the token generated in the GitHub UI:
   ```bash
   ./config.sh --url https://github.com/<OWNER>/<REPO> --token <REGISTRATION_TOKEN>
   ```

### 4.2 Configure Runner Labels (CRITICAL)
The deployment job in `.github/workflows/ci.yml` requests two labels:
```yaml
runs-on: [self-hosted, deploy]
```

> [!IMPORTANT]
> The runner **must** have both the `self-hosted` and `deploy` labels assigned. By default, the runner receives `self-hosted`, `Linux`, and `X64`. If `deploy` is missing, deployment jobs will hang indefinitely with `Waiting for a runner to pick up this job`.

To add the label:
1. In GitHub, go to **Settings → Actions → Runners**.
2. Click on your runner name (e.g., `ubuntu-vm`).
3. Click the gear icon under **Labels**, enter `deploy`, and click **Save**.

### 4.3 Install and Start Runner Systemd Service
To ensure the runner starts automatically on boot:
```bash
cd ~/actions-runner
sudo ./svc.sh install
sudo ./svc.sh start
sudo ./svc.sh status
```

---

## 5. Deployment Procedures

### 5.1 Manual Bootstrap Deployment (Local Host)

#### Step 1: Initialize Network and Named Volumes
Before launching services, create the shared bridge network and persistent volumes:
```bash
docker network create docker-web-cicd_default || true
docker volume create monitoring_prometheus_data || true
docker volume create monitoring_grafana_data || true
```

#### Step 2: Configure Monitoring Environment Variables
Copy the example environment configuration:
```bash
cp monitoring/.env.example monitoring/.env
```
Edit `monitoring/.env` to supply a secure password for the Grafana administrator:
```ini
MONITORING_NETWORK=docker-web-cicd_default
GRAFANA_PASSWORD=YourStrongSecurePasswordHere!
```

#### Step 3: Launch Monitoring Stack
```bash
export GRAFANA_PASSWORD="YourStrongSecurePasswordHere!"
docker compose -p monitoring -f monitoring/compose.yaml up -d
```

#### Step 4: Launch Website Service
```bash
docker compose -p docker-web-cicd -f compose.yaml up -d --build
```

---

### 5.2 Automated Deployment via CI/CD Pipeline

When code is pushed to the `main` branch, the `.github/workflows/ci.yml` pipeline triggers:
1. **Build Job (`ubuntu-latest`)**:
   - Validates Compose syntax (`docker compose config -q`).
   - Validates Nginx syntax (`nginx -t`).
   - Validates Prometheus config (`promtool check config`).
   - Builds multi-architecture image and pushes to `ghcr.io/<owner>/<repo>/nginx-website:latest` and `:sha`.
2. **Deploy Job (`[self-hosted, deploy]`)**:
   - Authenticates against GHCR on the Ubuntu host.
   - Verifies network and volume prerequisites.
   - Performs an in-place container recreate (`docker compose up -d --force-recreate`).
   - Runs a 30-attempt health check verification loop against `http://127.0.0.1:8082/`.
   - Automatically executes a **rollback** to the previous working image tag if health checks fail.

---

## 6. Verification & Automated Health Checks

The repository includes an automated test script at [scripts/health-check.sh](file:///Users/erikandersen/docker-web-cicd/scripts/health-check.sh).

### 6.1 Running the Health Checker
Execute the script from the repository root:
```bash
chmod +x ./scripts/health-check.sh
./scripts/health-check.sh
```

### 6.2 Health Check Summary Matrix
The script executes 13 automated checks:

| Check # | Target Component | Description |
| :---: | :--- | :--- |
| **1** | `nginx-website` | Confirms container status is `running` |
| **2** | `prometheus` | Confirms container status is `running` |
| **3** | `grafana` | Confirms container status is `running` |
| **4** | `node-exporter` | Confirms container status is `running` |
| **5** | `blackbox-exporter` | Confirms container status is `running` |
| **6** | Web Application | Verifies `http://localhost:8082` returns HTTP 200 |
| **7** | Prometheus API | Verifies `http://localhost:9090/-/healthy` is healthy |
| **8** | Grafana API | Verifies `http://localhost:3000/api/health` reports `ok` |
| **9** | Scrape Targets | Queries Prometheus API to verify `prometheus`, `node`, and `website` targets are all `UP` |
| **10**| Synthetic HTTP Probe| Queries Prometheus PromQL `probe_success{job="website"} == 1` |
| **11**| CPU Metrics | Confirms `node_cpu_seconds_total` is present in Node Exporter stream |
| **12**| Memory Metrics | Confirms `node_memory_MemTotal_bytes` is present in Node Exporter stream |
| **13**| Disk Metrics | Confirms `node_filesystem_size_bytes` for root mount (`/`) is present |

If all checks pass, the script exits with `0`. If any check fails, it exits with `1`, providing actionable debugging information.

---

## 7. Day-2 Operations & Routine Maintenance

### 7.1 Container Lifecycle Commands

```bash
# View running containers and ports
docker ps

# View all containers (including stopped/failed)
docker ps -a

# View real-time resource utilization
docker stats

# Stream logs from specific containers
docker logs -f nginx-website
docker logs -f prometheus
docker logs -f grafana

# Restart the entire platform cleanly
docker compose -p docker-web-cicd -f compose.yaml restart
docker compose -p monitoring -f monitoring/compose.yaml restart
```

### 7.2 Docker System Maintenance & Pruning
Over time, unused images, build caches, and stopped containers consume disk space:
```bash
# Check Docker disk usage
docker system df

# Prune dangling images and build cache safely
docker image prune -f
docker builder prune -f

# Emergency cleanup (leaves running containers and named volumes intact)
docker container prune -f
```

### 7.3 Host System Updates (Ubuntu)
Regularly apply security updates to the Ubuntu host:
```bash
sudo apt update && sudo apt upgrade -y
sudo apt autoremove -y

# Verify disk and memory utilization
df -h /
free -h
```

---

## 8. Security Hardening & Best Practices

1. **Host Isolation**:
   - Limit access to the Ubuntu virtual machine to authorized SSH keys.
   - Keep UFW firewall enabled, allowing only ports `22` (SSH), `8082` (Website), `3000` (Grafana), and `9090` (Prometheus).
2. **Node Exporter Binding**:
   - `node-exporter` is configured in `monitoring/compose.yaml` with `ports: ["127.0.0.1:9100:9100"]`. This binds metrics strictly to the local interface, preventing unauthenticated internal system metrics from leaking onto the LAN.
3. **Blackbox Exporter Privacy**:
   - `blackbox-exporter` exposes no external host ports; communication occurs solely via the internal `docker-web-cicd_default` network.
4. **Secret Management**:
   - Never commit `.env` or plaintext passwords to Git.
   - Use GitHub repository secrets for continuous integration tokens (`GITHUB_TOKEN`).
   - Enforce a strong `GRAFANA_PASSWORD` in `monitoring/.env`.
5. **Nginx Hardening**:
   - Base image is pinned to `nginx:1.31.9-alpine` to incorporate upstream security patches.
   - Custom 404 page prevents directory listings and internal file path disclosure.

---

## 9. Backup & Disaster Recovery Protocols

### 9.1 Data That Requires Backup
1. **Source Code & Configurations**: Backed up via GitHub.
2. **Prometheus Time-Series Data**: Stored in volume `monitoring_prometheus_data`.
3. **Grafana State**: Stored in volume `monitoring_grafana_data`.

### 9.2 Backing Up Named Volumes
Run an ephemeral backup container to create compressed archives:
```bash
# Backup Prometheus data
docker run --rm \
  -v monitoring_prometheus_data:/volume:ro \
  -v "$PWD/backups":/backup \
  alpine tar czf /backup/prometheus-data-$(date +%F).tar.gz -C /volume .

# Backup Grafana data
docker run --rm \
  -v monitoring_grafana_data:/volume:ro \
  -v "$PWD/backups":/backup \
  alpine tar czf /backup/grafana-data-$(date +%F).tar.gz -C /volume .
```

### 9.3 Restoring Named Volumes
```bash
# Restore Prometheus data
docker volume create monitoring_prometheus_data
docker run --rm \
  -v monitoring_prometheus_data:/volume \
  -v "$PWD/backups":/backup \
  alpine sh -c "tar xzf /backup/prometheus-data-*.tar.gz -C /volume"
```

---

## 10. Comprehensive Troubleshooting Runbook

### Issue 1: GitHub Actions Job Stuck: "Waiting for a runner to pick up this job"
- **Symptom**: The `deploy` job stays queued indefinitely with message `Requested labels: self-hosted, deploy`.
- **Root Cause**: The runner on the Ubuntu VM is missing the required `deploy` label.
- **Resolution**:
  1. Verify the runner service status on Ubuntu:
     ```bash
     sudo ~/actions-runner/svc.sh status
     ```
  2. If active, open GitHub: **Settings → Actions → Runners**.
  3. Click the runner name, click the gear icon next to **Labels**, add `deploy`, and save.
  4. Cancel the queued workflow run and click **Re-run all jobs**.

---

### Issue 2: Deployment Fails and Automatically Rolls Back
- **Symptom**: Deployment workflow reports `New website failed its health check. Rolling back to previous version: <TAG>`.
- **Root Cause**: The newly deployed container failed to respond to HTTP requests on port 8082 within 60 seconds (e.g., due to bad Nginx syntax, missing index file, or port conflict).
- **Resolution**:
  1. Inspect the container logs on the host:
     ```bash
     docker logs nginx-website
     ```
  2. Test Nginx configuration locally:
     ```bash
     docker run --rm -v "$PWD/nginx/default.conf:/etc/nginx/conf.d/default.conf:ro" nginx:alpine nginx -t
     ```
  3. Verify port availability:
     ```bash
     sudo netstat -tulpn | grep 8082
     ```
  4. Fix the issue in Git, commit, and push again.

---

### Issue 3: Prometheus Target Status Reports `DOWN`
- **Symptom**: Health check fails with `One or more Prometheus targets are missing or DOWN` or Grafana shows targets down.
- **Root Cause**: Container networking mismatch or DNS failure.
- **Resolution**:
  1. Inspect Prometheus active targets at `http://<UBUNTU-IP>:9090/targets`.
  2. Ensure all containers are attached to the `docker-web-cicd_default` network:
     ```bash
     docker network inspect docker-web-cicd_default
     ```
  3. Test container-to-container connectivity:
     ```bash
     docker exec -it prometheus wget -qO- http://node-exporter:9100/metrics | head -n 5
     docker exec -it prometheus wget -qO- "http://blackbox-exporter:9115/probe?target=http://website:80&module=http_2xx" | grep probe_success
     ```

---

### Issue 4: Grafana Shows "Datasource Error" or Dashboards Are Empty
- **Symptom**: Grafana dashboard panels display `No data` or red exclamation marks.
- **Root Cause**: Grafana cannot reach Prometheus, or Prometheus has not collected sufficient scrapes.
- **Resolution**:
  1. Verify Prometheus is running and returning metrics on port 9090:
     ```bash
     curl -fsS http://localhost:9090/-/healthy
     ```
  2. Check Grafana datasource configuration in `monitoring/grafana/provisioning/datasources/prometheus.yml`: URL must be `http://prometheus:9090`.
  3. Check Grafana logs:
     ```bash
     docker logs grafana | grep -i "error"
     ```

---

### Issue 5: Ubuntu VM IP Address Changed
- **Symptom**: Browser cannot connect to `http://192.168.136.130:8082`.
- **Root Cause**: VMware DHCP re-assigned a new IP address to the Ubuntu guest.
- **Resolution**:
  1. Retrieve the new IP address:
     ```bash
     ip -4 addr show
     ```
  2. Container-to-container networking is unaffected. Update your browser bookmarks and documentation with the new IP.

---

## 11. Project Changelog & Revision History

| Date / Milestone | Phase | Description |
| :--- | :--- | :--- |
| **Initial Release** | Phase 1 | Initial Dockerized Nginx web server deployment with Dockerfile, HTML assets, and basic compose setup. |
| **Monitoring Integration** | Phase 2 | Integrated Prometheus, Grafana, Node Exporter, and Blackbox Exporter into `monitoring/compose.yaml`. |
| **CI/CD Automation** | Phase 3 | Configured `.github/workflows/ci.yml` for linting, testing, and multi-architecture publishing to GHCR. |
| **Self-Hosted Runner & CD** | Phase 4 | Configured local Ubuntu runner (`[self-hosted, deploy]`), automated Docker Compose pull & in-place update. |
| **Automated Rollback** | Phase 5 | Added automatic health check polling and zero-downtime rollback in `.github/workflows/ci.yml`. |
| **Automated Provisioning** | Phase 6 | Added automated Grafana data source and dashboard provisioning (`project-monitoring`). |
| **Documentation Consolidation**| Phase 7 | Consolidated documentation into unified Architecture and Operations guides, updated README. |
