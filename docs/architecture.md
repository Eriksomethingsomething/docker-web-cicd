# System & CI/CD Architecture Guide

## 1. Executive Summary

This document provides a comprehensive technical overview of the architecture for the **Automated CI/CD Deployment and Monitoring Platform for a Dockerized Nginx Website**.

The system automates the build, validation, delivery, container orchestration, and continuous monitoring of an Nginx-powered static web platform. The platform uses a dual-node execution topology: cloud-based GitHub Actions runners perform continuous integration, multi-architecture container builds, and container registry publishing, while a local self-hosted Ubuntu Linux environment runs continuous deployment, container orchestration via Docker Compose, automated rollback mechanisms, and a full Prometheus/Grafana observability stack.

---

## 2. High-Level System Architecture

```mermaid
flowchart TD
    subgraph DeveloperWorkspace["Developer Workspace"]
        DEV["Developer (VS Code / Git)"]
    end

    subgraph GitHubPlatform["GitHub Platform (Cloud)"]
        REPO["GitHub Repository (docker-web-cicd)"]
        GH_RUNNER["GitHub-Hosted Runner (ubuntu-latest)"]
        GHCR["GitHub Container Registry (ghcr.io)"]
    end

    subgraph HostEnvironment["Deployment Host (Ubuntu VM / VMware)"]
        SH_RUNNER["Self-Hosted GitHub Actions Runner ([self-hosted, deploy])"]
        DOCKER["Docker Engine & Docker Compose"]
        HEALTH_CHECK["Automated Health Checker (scripts/health-check.sh)"]

        subgraph DockerNetwork["External Bridge Network: docker-web-cicd_default"]
            WEB["Nginx Website Container (Port 8082 -> 80)"]
            PROM["Prometheus Container (Port 9090)"]
            GRAF["Grafana Container (Port 3000)"]
            NODE["Node Exporter Container (127.0.0.1:9100)"]
            BLACKBOX["Blackbox Exporter Container (Port 9115)"]
        end

        subgraph StorageVolumes["Named Persistent Volumes"]
            V_PROM["monitoring_prometheus_data"]
            V_GRAF["monitoring_grafana_data"]
        end
    end

    DEV -->|git push main| REPO
    REPO -->|Trigger CI| GH_RUNNER
    GH_RUNNER -->|Lint & Test Configs| GH_RUNNER
    GH_RUNNER -->|Multi-Arch Buildx| GHCR
    REPO -->|Trigger CD| SH_RUNNER
    SH_RUNNER -->|Pull New Image| GHCR
    SH_RUNNER -->|Deploy & Rollback Guard| DOCKER
    DOCKER -->|Orchestrate| WEB
    DOCKER -->|Orchestrate| PROM
    DOCKER -->|Orchestrate| GRAF
    DOCKER -->|Orchestrate| NODE
    DOCKER -->|Orchestrate| BLACKBOX

    PROM -->|Persist Metrics| V_PROM
    GRAF -->|Persist State| V_GRAF
    PROM -->|Scrape Metrics| NODE
    PROM -->|Scrape Metrics| PROM
    PROM -->|Trigger Synthetic Probe| BLACKBOX
    BLACKBOX -->|HTTP GET probe| WEB
    GRAF -->|PromQL Data Source| PROM
    HEALTH_CHECK -.->|Query Health| WEB
    HEALTH_CHECK -.->|Query Health & Targets| PROM
    HEALTH_CHECK -.->|Query Health| GRAF
    HEALTH_CHECK -.->|Query System Metrics| NODE
```

---

## 3. Infrastructure & Host Environment

### 3.1 Host Virtualization (VMware Workstation)
The server environment runs within an Ubuntu Linux 64-bit virtual machine hosted on VMware Workstation. VMware provides hardware virtualization, resource allocation (CPU, memory, disk), and network bridging.

### 3.2 Operating System (Ubuntu Linux)
The host OS serves as the production target environment. It is responsible for:
- Running the Docker daemon (`dockerd`) and Docker Compose CLI plugin.
- Hosting the self-hosted GitHub Actions runner service (`runsvc.sh`).
- Managing local storage volumes and host-level networking interfaces.
- Executing administrative and diagnostic tasks (including `./scripts/health-check.sh`).

### 3.3 Host Network Interface & IP Addressing
The host communicates using VMware's virtual network adapter. In typical environments, this interface receives a dynamic IP address via DHCP (e.g., `192.168.136.130`).
- **External routing**: Traffic routed to ports `8082`, `9090`, and `3000` on the Ubuntu host is forwarded directly into Docker containers.
- **Dynamic IP considerations**: If the VM is restarted and assigned a new IP address, container-to-container communication is completely unaffected because containers use Docker's internal DNS. Only client-facing URLs in documentation or bookmarks require updating.

---

## 4. Containerization & Web Application Architecture

### 4.1 Base Image and Container Layering
The website is packaged into a lightweight, hardened container image defined in [Dockerfile](file:///Users/erikandersen/docker-web-cicd/Dockerfile):
- **Base image**: `nginx:1.31.9-alpine` — an Alpine Linux base chosen for its minimal attack surface and small image footprint (<50MB).
- **Static assets**: HTML, CSS, JavaScript, and custom error pages are copied into `/usr/share/nginx/html/`.
- **Server configuration**: Custom server configuration is injected into `/etc/nginx/conf.d/default.conf`.
- **Exposed port**: Port `80` inside the container.

### 4.2 Nginx Configuration (`nginx/default.conf`)
The Nginx server configuration is tuned for static content delivery and reliable error handling:
```nginx
server {
    listen 80;
    server_name localhost;
    root /usr/share/nginx/html;
    index index.html;

    error_page 404 /404.html;

    location = /404.html {
        internal;
    }
}
```
- Direct routing to `/usr/share/nginx/html`.
- Internal redirection for missing assets to a custom `404.html` page without leaking server information.

### 4.3 Container Health Check
The website service in [compose.yaml](file:///Users/erikandersen/docker-web-cicd/compose.yaml) defines an active Docker health check:
- **Test command**: `wget -q --spider 127.0.0.1/`
- **Interval**: 30 seconds
- **Timeout**: 5 seconds
- **Retries**: 3 consecutive failures before marking container unhealthy

---

## 5. Docker Compose Topology & Networking

The system uses a modular dual-compose architecture connected by a shared external bridge network:

```
+------------------------------------------------------------------------------------+
| External Bridge Network: docker-web-cicd_default                                   |
|                                                                                    |
|  +--------------------+         +--------------------+     +--------------------+  |
|  |   nginx-website    | <------ |  blackbox-exporter | <-- |     prometheus     |  |
|  |  (alias: website)  |         +--------------------+     +--------------------+  |
|  |  Host: 8082 -> 80  |                                              |             |
|  +--------------------+                                              v             |
|            ^                                               +--------------------+  |
|            |                                               |      grafana       |  |
|  +--------------------+                                    |     Host: 3000     |  |
|  |   node-exporter    | ---------------------------------> +--------------------+  |
|  | 127.0.0.1:9100     |                                                            |
|  +--------------------+                                                            |
+------------------------------------------------------------------------------------+
```

### 5.1 Service Composition Matrix

| Service | Compose Project | Container Name | Host Port | Internal Port | Network Aliases |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Website** | `docker-web-cicd` | `nginx-website` | `8082` | `80` | `website` |
| **Prometheus** | `monitoring` | `prometheus` | `9090` | `9090` | `prometheus` |
| **Grafana** | `monitoring` | `grafana` | `3000` | `3000` | `grafana` |
| **Node Exporter** | `monitoring` | `node-exporter` | `127.0.0.1:9100` | `9100` | `node-exporter` |
| **Blackbox Exporter**| `monitoring`| `blackbox-exporter`| None | `9115` | `blackbox-exporter` |

### 5.2 Network Isolation & DNS Resolution
1. **Network creation**: The external bridge network `docker-web-cicd_default` is created prior to container startup (`docker network create docker-web-cicd_default`).
2. **Service Discovery**: Docker's embedded DNS server (`127.0.0.11`) resolves service names and aliases:
   - Prometheus resolves `node-exporter:9100` and `blackbox-exporter:9115`.
   - Blackbox Exporter resolves `http://website:80`.
   - Grafana resolves `http://prometheus:9090`.
3. **Host Port Security**:
   - `node-exporter` is explicitly bound to `127.0.0.1:9100` to prevent exposure on the local network while allowing host-level and internal container access.
   - `blackbox-exporter` exposes no external host ports; it communicates strictly across the internal container bridge.

### 5.3 Storage Volume Architecture
Persistent state is decoupled from container life cycles using named Docker volumes:
- **`monitoring_prometheus_data`**: Stores the Prometheus time-series database (TSDB) metrics at `/prometheus`.
- **`monitoring_grafana_data`**: Stores Grafana users, preferences, and session data at `/var/lib/grafana`.
- **Grafana Provisioning Mounts**: Read-only volume mounts (`:ro`) automatically load data source configs and dashboards from the repository into `/etc/grafana/provisioning` and `/var/lib/grafana/dashboards`.

---

## 6. CI/CD Pipeline Architecture (`.github/workflows/ci.yml`)

The CI/CD pipeline automates verification, artifact creation, deployment, and health verification across two dedicated jobs:

```mermaid
sequenceDiagram
    autonumber
    actor Dev as Developer
    participant Git as GitHub (Repo)
    participant Cloud as GitHub Actions (ubuntu-latest)
    participant GHCR as GitHub Container Registry (ghcr.io)
    participant Runner as Self-Hosted Runner (Ubuntu VM)
    participant Docker as Docker Compose (Host)

    Dev->>Git: git push origin main
    Git->>Cloud: Trigger CI Job (build)
    
    rect rgb(240, 248, 255)
        Note over Cloud: Pre-Deployment Validation Gates
        Cloud->>Cloud: docker compose config -q (validate compose.yaml & monitoring)
        Cloud->>Cloud: nginx -t (validate nginx/default.conf)
        Cloud->>Cloud: promtool check config (validate prometheus.yml)
        Cloud->>Cloud: docker build test (verify local buildability)
    end

    rect rgb(245, 255, 250)
        Note over Cloud: Multi-Arch Build & Publish
        Cloud->>GHCR: Login (GITHUB_TOKEN)
        Cloud->>Cloud: Setup QEMU & Buildx
        Cloud->>GHCR: Build & Push linux/amd64,linux/arm64
        Note over GHCR: Tags: latest, $GITHUB_SHA
    end

    Git->>Runner: Trigger CD Job (deploy [self-hosted, deploy])
    
    rect rgb(255, 250, 240)
        Note over Runner,Docker: Blue/Green-Style In-Place Upgrade
        Runner->>Runner: Record PREVIOUS_IMAGE & PREVIOUS_TAG
        Runner->>Docker: Ensure network & named volumes exist
        Runner->>GHCR: Pull new image ($IMAGE_NAME:$GITHUB_SHA)
        Runner->>Docker: docker compose up -d --force-recreate
    end

    rect rgb(240, 255, 240)
        Note over Runner: Post-Deployment Health Check Loop
        loop Up to 30 attempts (every 2s)
            Runner->>Docker: curl -fsS http://127.0.0.1:8082/
        end
    end

    alt Health Check Passes
        Runner-->>Git: Deployment Succeeded (exit 0)
    else Health Check Fails
        rect rgb(255, 240, 245)
            Note over Runner,Docker: Automated Rollback Mechanism
            Runner->>Docker: IMAGE_TAG=$PREVIOUS_TAG docker compose up -d --force-recreate
            loop Up to 30 attempts (every 2s)
                Runner->>Docker: curl -fsS http://127.0.0.1:8082/
            end
            Runner-->>Git: Deployment Failed & Rolled Back (exit 1)
        end
    end
```

### 6.1 Validation Gates (Shift-Left Testing)
Before building production images, four validation checks must pass:
1. **Docker Compose schema validation**: `docker compose config -q` checks syntax, variable bindings, and network references for both `compose.yaml` and `monitoring/compose.yaml`.
2. **Nginx syntax check**: Spawns an ephemeral `nginx:alpine` container with `nginx -t` to test `nginx/default.conf`.
3. **Prometheus configuration validation**: Invokes `promtool check config` inside `prom/prometheus:latest` to validate `monitoring/prometheus.yml`.
4. **Local build validation**: Runs `docker build -t nginx-website:test .` to verify that Dockerfile directives and local dependencies compile.

### 6.2 Multi-Architecture Image Publishing
Using Docker Buildx and QEMU emulation, images are compiled for both `linux/amd64` (standard x86 servers) and `linux/arm64` (ARM architectures like Apple Silicon or AWS Graviton), ensuring platform independence. Every image is tagged with:
- `ghcr.io/<owner>/<repo>/nginx-website:latest`
- `ghcr.io/<owner>/<repo>/nginx-website:<commit_sha>`

### 6.3 Self-Hosted Deployment Execution
The deployment phase targets a dedicated self-hosted runner labeled `[self-hosted, deploy]`. The runner operates directly on the Ubuntu server, enabling deployment behind firewalls and NAT without opening inbound SSH ports from the internet.

### 6.4 Automated Rollback Mechanism
To ensure high availability, the deployment script implements an automated safety net:
1. Inspects the currently running `nginx-website` container to capture its image tag (`PREVIOUS_TAG`).
2. Pulls and starts the new image with `--force-recreate`.
3. Runs a polling loop (30 iterations, 2-second sleep) testing `http://127.0.0.1:8082/`.
4. If the new container fails to respond with HTTP 200 within 60 seconds:
   - Rollback is initiated immediately.
   - `IMAGE_TAG="$PREVIOUS_TAG"` is re-applied and recreated.
   - The health of the rolled-back version is verified.
   - The workflow exits with code `1`, notifying the engineering team of deployment failure while leaving the service operational.

---

## 7. Monitoring & Observability Architecture

The observability stack monitors server resources, container states, and real-time website availability.

### 7.1 Prometheus Metrics Pipeline
Prometheus pulls metrics at a configured `15s` scrape interval across three distinct jobs:
1. **`job_name: prometheus`**: Internal scraper querying `prometheus:9090/metrics`.
2. **`job_name: node`**: Queries `node-exporter:9100/metrics` to collect host CPU, memory, and filesystem metrics.
3. **`job_name: website`**: Routes probe requests through Blackbox Exporter:
   - Module: `http_2xx`
   - Target: `http://website:80`
   - Relabeling configuration rewrites `__address__` to `blackbox-exporter:9115` and preserves the probe URL as the `instance` label.

### 7.2 Grafana Provisioning Pipeline
Grafana automates dashboard and data source setup on boot:
- **Data Source Provisioning** (`monitoring/grafana/provisioning/datasources/prometheus.yml`): Registers Prometheus (`http://prometheus:9090`) with UID `prometheus` as the default proxy data source.
- **Dashboard Provider** (`monitoring/grafana/provisioning/dashboards/dashboard.yml`): Loads all JSON dashboard files placed in `/var/lib/grafana/dashboards`.
- **Pre-configured Dashboard** (`monitoring/grafana/dashboards/project-dashboard.json`): Automatically visualizes target statuses, synthetic probe availability, CPU/Memory utilization, and disk trends.

---

## 8. Automated Health Checker (`scripts/health-check.sh`)

The Health Checker script provides automated post-deployment and operational verification directly on the Ubuntu host. It runs 13 automated checks:

| Index | Check Category | Inspection Method | Success Condition |
| :---: | :--- | :--- | :--- |
| **1-5** | Container Lifecycle | `docker inspect -f '{{.State.Status}}'` | All 5 containers (`nginx-website`, `prometheus`, `grafana`, `node-exporter`, `blackbox-exporter`) report `running` |
| **6** | Web Service | `curl -fsS http://localhost:8082` | HTTP status 200 returned |
| **7** | Prometheus Health | `curl -fsS http://localhost:9090/-/healthy` | Responds HTTP 200 |
| **8** | Grafana Health | `curl -fsS http://localhost:3000/api/health` | Responds HTTP 200 |
| **9** | Prometheus Targets | `GET /api/v1/targets` + Python parser | Jobs `prometheus`, `node`, `website` all report `health: "up"` |
| **10**| Synthetic Probe | PromQL: `probe_success{job="website"}` | Query result equals `1` |
| **11**| Node CPU Metrics | `curl http://localhost:9100/metrics` | `node_cpu_seconds_total` metric present |
| **12**| Node Memory Metrics| `curl http://localhost:9100/metrics` | `node_memory_MemTotal_bytes` metric present |
| **13**| Node Disk Metrics | `curl http://localhost:9100/metrics` | Root filesystem (`mountpoint="/"`) metrics present |

---

## 9. Architectural Summary

| Dimension | Implementation Details |
| :--- | :--- |
| **Hosting Model** | VMware Workstation running Ubuntu Linux |
| **Container Engine** | Docker Engine 24+ & Docker Compose v2 |
| **Reverse Proxy / Server** | Nginx 1.31.9 Alpine (`ports: 8082:80`) |
| **CI Engine** | GitHub-hosted `ubuntu-latest` with QEMU / Buildx multi-arch compilation |
| **CD Engine** | Self-hosted GitHub Actions runner labeled `[self-hosted, deploy]` |
| **Container Registry** | GitHub Container Registry (`ghcr.io`) |
| **Deployment Strategy** | In-place force-recreate with automated tag rollback |
| **Monitoring Stack** | Prometheus, Grafana (provisioned), Node Exporter, Blackbox Exporter |
| **Network Architecture** | User-defined bridge network `docker-web-cicd_default` with internal DNS |
| **Verification Strategy** | Shift-left CI linting gates + 13-point bash automated health check |
