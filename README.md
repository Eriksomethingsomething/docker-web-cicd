# Automated CI/CD Deployment and Monitoring Platform for a Dockerized Nginx Website

[![CI/CD Pipeline](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml/badge.svg)](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml)
[![Docker](https://img.shields.io/badge/Docker-24%2B-blue.svg)](https://www.docker.com/)
[![Nginx](https://img.shields.io/badge/Nginx-1.31.9--alpine-green.svg)](https://nginx.org/)
[![Prometheus](https://img.shields.io/badge/Prometheus-Monitoring-orange.svg)](https://prometheus.io/)
[![Grafana](https://img.shields.io/badge/Grafana-Dashboards-F46800.svg)](https://grafana.com/)

---

## 1. Project Overview

This repository provides an automated CI/CD deployment and monitoring platform for a containerized Nginx website running on Ubuntu Linux.

The project demonstrates modern DevOps and Site Reliability Engineering (SRE) patterns, including:
- **Shift-left validation**: Automated syntax and schema verification for Docker Compose, Nginx, and Prometheus configs before container compilation.
- **Multi-architecture container builds**: Packaging images for both `linux/amd64` and `linux/arm64` via Docker Buildx and publishing them to GitHub Container Registry (GHCR).
- **Self-hosted Continuous Deployment (CD)**: Running GitHub Actions jobs directly on an on-premise/VM Ubuntu runner labeled `[self-hosted, deploy]`.
- **Zero-downtime deployment & automated rollback**: Pre-deployment inspection, in-place force-recreate, continuous health polling, and automatic rollback to the previous working container if health checks fail.
- **Full-stack observability**: Metric scraping via Prometheus, synthetic availability probing via Blackbox Exporter, host resource tracking via Node Exporter, and automated Grafana dashboard provisioning.
- **Automated operational health checking**: A 13-point bash health checker script verifying container states, web responses, scrape targets, and system metrics.

---

## 2. System Architecture

```mermaid
flowchart TD
    subgraph Developer["Development"]
        DEV["Developer (VS Code / Git)"]
    end

    subgraph GitHub["GitHub Platform (Cloud)"]
        REPO["GitHub Repository"]
        CI["GitHub-Hosted Runner (ubuntu-latest)\n• Compose Validation\n• Nginx -t Linting\n• Promtool Config Check\n• Multi-Arch Buildx Build"]
        GHCR["GitHub Container Registry (ghcr.io)\n• Tags: latest, $GITHUB_SHA"]
    end

    subgraph Server["Deployment Host (Ubuntu Linux / VMware)"]
        RUNNER["Self-Hosted Runner ([self-hosted, deploy])"]
        
        subgraph DockerPlatform["Docker Compose & Engine"]
            subgraph BridgeNetwork["External Bridge: docker-web-cicd_default"]
                WEB["Nginx Website\nContainer: nginx-website\nPort: 8082 -> 80"]
                PROM["Prometheus\nPort: 9090"]
                GRAF["Grafana\nPort: 3000"]
                NODE["Node Exporter\nPort: 127.0.0.1:9100"]
                BLACKBOX["Blackbox Exporter\nInternal Port: 9115"]
            end
            
            subgraph Storage["Persistent Volumes"]
                V1["monitoring_prometheus_data"]
                V2["monitoring_grafana_data"]
            end
        end

        HEALTH["Automated Health Checker\n(scripts/health-check.sh)"]
    end

    DEV -->|git push main| REPO
    REPO -->|Trigger CI| CI
    CI -->|Push Images| GHCR
    REPO -->|Trigger CD| RUNNER
    RUNNER -->|Pull Image & Deploy| DockerPlatform
    RUNNER -.->|Automated Rollback if Unhealthy| DockerPlatform
    PROM -->|Persist Metrics| V1
    GRAF -->|Persist State| V2
    PROM -->|Scrape Host Metrics| NODE
    PROM -->|Synthetic HTTP Probe| BLACKBOX
    BLACKBOX -->|Probe website:80| WEB
    GRAF -->|Query PromQL| PROM
    HEALTH -.->|13 Health Checks| DockerPlatform
```

---

## 3. Technology Stack

| Component | Technology | Version / Spec | Purpose |
| :--- | :--- | :--- | :--- |
| **Frontend** | HTML5, CSS3, JavaScript | Vanilla | Lightweight client-facing web application |
| **Web Server** | Nginx | `1.31.9-alpine` | High-performance reverse proxy and static asset server |
| **Container Engine** | Docker & Docker Compose | 24+ / Compose v2 | Container runtime, isolation, and service composition |
| **CI Automation** | GitHub Actions | `ubuntu-latest` | Cloud-based validation, linting, and image publishing |
| **CD Automation** | Self-Hosted Runner | Linux x64 | Local host automation with `[self-hosted, deploy]` labels |
| **Image Registry** | GitHub Container Registry (GHCR) | OCI compliant | Multi-arch Docker image storage (`amd64` / `arm64`) |
| **Virtualization** | VMware Workstation | Ubuntu 22.04/24.04 | Isolated guest operating system environment |
| **Metrics Collection** | Prometheus | `latest` | Time-series database scraping system and container metrics |
| **Visualization** | Grafana | `latest` | Pre-provisioned dashboards for server and application metrics |
| **System Metrics** | Node Exporter | `latest` | Linux CPU, memory, and filesystem metrics (bound to localhost) |
| **Availability Probing** | Blackbox Exporter | `latest` | Synthetic HTTP `http_2xx` availability probing over internal network |
| **Verification** | Bash & Python 3 | POSIX compliant | 13-point automated health check script |

---

## 4. Repository Structure

```text
docker-web-cicd/
├── .github/
│   └── workflows/
│       └── ci.yml               # Complete CI/CD workflow (Build, Lint, Publish, CD, Rollback)
├── docs/
│   ├── architecture.md          # Comprehensive System & CI/CD Architecture Guide
│   └── operations.md            # Unified Deployment, Operations, Maintenance & Troubleshooting Guide
├── html/
│   ├── index.html               # Main website landing page
│   ├── 404.html                 # Custom hardened 404 error page
│   ├── script.js                # Frontend client logic
│   └── style.css                # Visual layout and styling
├── nginx/
│   └── default.conf             # Hardened Nginx server block configuration
├── monitoring/
│   ├── compose.yaml             # Compose configuration for Prometheus, Grafana, Exporters
│   ├── prometheus.yml           # Prometheus scrape configurations and relabeling rules
│   ├── .env.example             # Example environment file for monitoring credentials
│   └── grafana/
│       ├── provisioning/
│       │   ├── datasources/
│       │   │   └── prometheus.yml   # Automated Prometheus datasource registration
│       │   └── dashboards/
│       │       └── dashboard.yml    # Automated dashboard provider registration
│       └── dashboards/
│           └── project-dashboard.json # Pre-configured production monitoring dashboard
├── scripts/
│   └── health-check.sh          # 13-point automated operational verification script
├── Dockerfile                   # Multi-stage hardened Alpine-based Nginx image definition
├── compose.yaml                 # Root Compose configuration for the website service
├── GEMINI.md                    # Assistant instructions and project guidelines
└── README.md                    # Main project overview and documentation entrypoint
```

---

## 5. Service Endpoints & Access Matrix

All services run inside Docker containers attached to the shared `docker-web-cicd_default` network. Public and management ports are mapped to the host IP (e.g., `192.168.136.130`):

| Service | Host Port | Internal Port | URL / Access | Description |
| :--- | :---: | :---: | :--- | :--- |
| **Website** | `8082` | `80` | `http://<UBUNTU-IP>:8082` | Nginx static website |
| **Prometheus** | `9090` | `9090` | `http://<UBUNTU-IP>:9090` | Prometheus UI, targets & PromQL console |
| **Grafana** | `3000` | `3000` | `http://<UBUNTU-IP>:3000` | Grafana dashboards (`admin` / configured password) |
| **Node Exporter** | `9100` | `9100` | `http://127.0.0.1:9100/metrics` | Host system metrics (restricted to localhost) |
| **Blackbox Exporter** | *None* | `9115` | `http://blackbox-exporter:9115` | Internal HTTP synthetic probe (internal network only) |

> [!NOTE]
> In VMware environments with DHCP, the host IP address may change after a reboot. Run `ip -4 addr show` on the Ubuntu host to confirm the current IP address. Container-to-container communication is completely unaffected by IP changes due to Docker's internal DNS.

---

## 6. Quick Start & Local Deployment

### 6.1 Prerequisites
Ensure Docker Engine and Docker Compose plugin are installed:
```bash
docker --version
docker compose version
```

### 6.2 Step 1: Create Shared Network and Storage Volumes
The platform uses an external bridge network and named volumes to decouple data from container lifecycles:
```bash
docker network create docker-web-cicd_default || true
docker volume create monitoring_prometheus_data || true
docker volume create monitoring_grafana_data || true
```

### 6.3 Step 2: Configure Environment Variables
```bash
cp monitoring/.env.example monitoring/.env
# Edit monitoring/.env and set your GRAFANA_PASSWORD:
export GRAFANA_PASSWORD="YourSecurePasswordHere"
```

### 6.4 Step 3: Launch the Platform
Start both the monitoring stack and the web service:
```bash
# Start monitoring stack (Prometheus, Grafana, Node Exporter, Blackbox Exporter)
docker compose -p monitoring -f monitoring/compose.yaml up -d

# Start the website service
docker compose -p docker-web-cicd -f compose.yaml up -d --build
```

### 6.5 Step 4: Verify Deployment Health
Run the automated Health Checker script:
```bash
chmod +x ./scripts/health-check.sh
./scripts/health-check.sh
```

---

## 7. CI/CD Pipeline & Automated Rollback

The automated deployment pipeline in [.github/workflows/ci.yml](file:///Users/erikandersen/docker-web-cicd/.github/workflows/ci.yml) consists of two tightly coupled phases:

### Phase 1: Build & Validation (`ubuntu-latest`)
Executes on GitHub-hosted runners for every push and pull request targeting `main`:
1. **Docker Compose validation**: Runs `docker compose config -q` against `compose.yaml` and `monitoring/compose.yaml`.
2. **Nginx syntax check**: Executes `nginx -t` within an ephemeral Alpine container to validate `nginx/default.conf`.
3. **Prometheus configuration validation**: Invokes `promtool check config` on `monitoring/prometheus.yml`.
4. **Local compilation test**: Verifies that `docker build` succeeds.
5. **Multi-architecture publishing**: On push events, uses QEMU and Docker Buildx to push images for `linux/amd64` and `linux/arm64` to GHCR tagged with `latest` and `$GITHUB_SHA`.

### Phase 2: Continuous Deployment & Automatic Rollback (`[self-hosted, deploy]`)
Executes directly on the Ubuntu virtual machine via the self-hosted GitHub Actions runner:
1. **Runner Requirements**: The runner must have labels `self-hosted` and `deploy`.
2. **State Capture**: Identifies and records the currently running image tag (`PREVIOUS_TAG`).
3. **In-place Upgrade**: Pulls the new SHA-tagged image and recreates the container (`docker compose up -d --force-recreate`).
4. **Health Check Loop**: Polls `http://127.0.0.1:8082/` up to 30 times (every 2 seconds).
5. **Automatic Rollback Guard**: If the new container fails to respond with HTTP 200 within 60 seconds, the workflow automatically redeploys `IMAGE_TAG="$PREVIOUS_TAG"`, validates that the rollback is healthy, and marks the job as failed to alert engineers without taking down the website.

---

## 8. Monitoring & Observability Stack

The monitoring infrastructure provides 360-degree visibility into system health:

- **Prometheus** (`:9090`): Scrapes metrics every 15 seconds across three jobs:
  - `prometheus`: Internal scraper metrics.
  - `node`: Host CPU, memory, and disk utilization via Node Exporter.
  - `website`: Synthetic availability probing via Blackbox Exporter (`http_2xx` probing `http://website:80`).
- **Grafana** (`:3000`): Fully automated through infrastructure-as-code provisioning:
  - **Datasource provisioning**: Automatically connects to Prometheus at boot without manual UI setup.
  - **Dashboard provisioning**: Automatically loads the pre-configured [project-dashboard.json](file:///Users/erikandersen/docker-web-cicd/monitoring/grafana/dashboards/project-dashboard.json), displaying container statuses, synthetic probe health, CPU/memory gauges, and disk trends.
- **Node Exporter** (`:9100`): Runs with `pid: host` and mounts `/host:ro,rslave` to read host performance while binding strictly to `127.0.0.1` for security.
- **Blackbox Exporter** (`:9115`): Performs continuous synthetic probing directly over the container network.

---

## 9. Automated Health Checker (`scripts/health-check.sh`)

The automated health checker script runs 13 validation gates directly on the Ubuntu server:

```bash
./scripts/health-check.sh
```

### Checks Breakdown:
1. **Container Lifecycles**: Checks that `nginx-website`, `prometheus`, `grafana`, `node-exporter`, and `blackbox-exporter` are all `running`.
2. **Website Availability**: Confirms `http://localhost:8082` returns HTTP 200.
3. **Prometheus Health**: Confirms Prometheus returns healthy on `/-/healthy`.
4. **Grafana Health**: Confirms Grafana API returns `ok` on `/api/health`.
5. **Prometheus Target Status**: Confirms all configured scrape jobs (`prometheus`, `node`, `website`) report `health: "up"`.
6. **Synthetic Blackbox Probe**: Validates that `probe_success{job="website"} == 1`.
7. **Node Exporter Telemetry**: Checks that CPU (`node_cpu_seconds_total`), memory (`node_memory_MemTotal_bytes`), and root filesystem metrics are actively published.

---

## 10. Documentation Index

The project documentation has been consolidated into two comprehensive, well-organized technical guides in the `docs/` directory:

| Guide | Link | Description |
| :--- | :--- | :--- |
| **System & CI/CD Architecture Guide** | [docs/architecture.md](file:///Users/erikandersen/docker-web-cicd/docs/architecture.md) | Deep technical breakdown of system components, Docker networking, volume topology, multi-stage CI/CD pipeline, and observability design. |
| **Deployment, Operations & Troubleshooting** | [docs/operations.md](file:///Users/erikandersen/docker-web-cicd/docs/operations.md) | Unified operational runbook covering Ubuntu setup, self-hosted runner configuration, deployment workflows, day-2 maintenance, security hardening, backups, and troubleshooting scenarios. |

---

## 11. Security & Operational Hardening

- **Network Isolation**: All container communication takes place over a user-defined bridge network (`docker-web-cicd_default`).
- **Restricted Metric Exposure**: Node Exporter is bound strictly to `127.0.0.1:9100`, preventing internal server telemetry from leaking to the local network.
- **Secrets Management**: Sensitive values (`GRAFANA_PASSWORD`, `GITHUB_TOKEN`) are decoupled via `.env` files and GitHub repository secrets. Plaintext credentials are never checked into version control.
- **Hardened Server Image**: The web server utilizes an Alpine Linux base (`nginx:1.31.9-alpine`) with custom error handling to eliminate information leakage.

---

## 12. Author & Acknowledgments

**Author**: Erik Andersen  
**Project**: Automated CI/CD Deployment and Monitoring Platform for a Dockerized Nginx Website  
**Focus**: DevOps, Containerization, Continuous Integration, Automated Deployment, Site Reliability Engineering (SRE), and Infrastructure Observability.

Testet push fra Oracle-serveren.
