# docker-web-cicd

[Norsk versjon](README.md)

[![CI/CD Pipeline](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml/badge.svg)](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml)

## Short description

A static website (the "TRAILBOUND" demo store) running in an Nginx container. GitHub Actions checks and builds the project, and deploys to an Oracle Cloud server over SSH. Prometheus, Grafana, Node Exporter and Blackbox Exporter monitor the server and the website.

The server is Oracle Cloud Always Free in Stockholm running Ubuntu 24.04.

## Architecture

```mermaid
flowchart TD
    DEV["Developer"] -->|git push / pull request| REPO["GitHub repo"]

    subgraph GHA["GitHub Actions (ubuntu-latest)"]
        BUILD["Job: build<br>validates config, builds image,<br>pushes to GHCR on push"]
        DEPLOY["Job: deploy<br>only on push to main"]
    end

    REPO --> BUILD
    BUILD --> DEPLOY
    BUILD -->|push| GHCR["ghcr.io"]

    subgraph SERVER["Oracle Cloud server (Ubuntu 24.04)"]
        SCRIPT["deploy.sh"]
        subgraph NET["Docker network: docker-web-cicd_default"]
            WEB["nginx-website<br>8082 → 80"]
            PROM["prometheus<br>9090"]
            GRAF["grafana<br>3000"]
            NODE["node-exporter<br>127.0.0.1:9100"]
            BB["blackbox-exporter<br>9115 (internal only)"]
        end
    end

    DEPLOY -->|SSH, port 22| SCRIPT
    SCRIPT -->|git pull --ff-only| REPO
    SCRIPT -->|docker build + compose up| WEB
    PROM --> NODE
    PROM --> BB
    BB -->|http://website:80| WEB
    GRAF --> PROM
    ADMIN["Administrator"] -->|SSH tunnel, port 22| SERVER
```

## Technologies

| Part | Technology | From file |
| :--- | :--- | :--- |
| Website | HTML, CSS, JavaScript (no framework) | `html/` |
| Web server | Nginx `1.31.9-alpine` | `Dockerfile` |
| Containers | Docker and Docker Compose | `compose.yaml`, `monitoring/compose.yaml` |
| CI/CD | GitHub Actions | `.github/workflows/ci.yml` |
| Image registry | GitHub Container Registry (GHCR) | `ci.yml` |
| Metrics | Prometheus (`latest`) | `monitoring/` |
| Dashboards | Grafana (`latest`) | `monitoring/grafana/` |
| Server metrics | Node Exporter (`latest`) | `monitoring/compose.yaml` |
| Availability check | Blackbox Exporter (`latest`) | `monitoring/compose.yaml` |
| Scripts | Bash (the health check also uses Python 3) | `scripts/` |

## Folder structure

```text
docker-web-cicd/
├── .github/workflows/ci.yml   # CI/CD: validation, build, GHCR, deploy over SSH
├── compose.yaml               # The website (container nginx-website)
├── Dockerfile                 # Nginx image with html/ and nginx/default.conf
├── nginx/default.conf         # Nginx config with a custom 404 page
├── html/                      # index.html, 404.html, script.js, style.css
├── monitoring/
│   ├── compose.yaml           # Prometheus, Grafana, Node Exporter, Blackbox Exporter
│   ├── prometheus.yml         # What Prometheus collects metrics from
│   ├── .env.example           # Template for monitoring/.env (Grafana password)
│   └── grafana/
│       ├── provisioning/      # Data source and dashboard setup are loaded automatically
│       └── dashboards/project-dashboard.json
├── scripts/
│   ├── deploy.sh              # Deploy with health check and rollback
│   ├── health-check.sh        # 13 checks of containers, services and metrics
│   └── diagnose.sh            # Prints server and container status (read-only)
├── docs/                      # Outdated: describes an earlier setup
├── CLAUDE.md, GEMINI.md       # Instructions for AI assistants
└── README.md, README.en.md
```

## Accessing the services

Only port 22 (SSH) is open to the internet. The services are therefore reached through an SSH tunnel:

```bash
ssh -L 8082:localhost:8082 -L 3000:localhost:3000 -L 9090:localhost:9090 <user>@<server-IP>
```

Then open in the browser on your own machine:

| Service | Address | Note |
| :--- | :--- | :--- |
| Website | http://localhost:8082 | |
| Grafana | http://localhost:3000 | User `admin`, password from `GRAFANA_PASSWORD` |
| Prometheus | http://localhost:9090 | |
| Node Exporter | http://localhost:9100/metrics | Only on the server (bound to `127.0.0.1`). Add `-L 9100:localhost:9100` if needed |
| Blackbox Exporter | – | No published port. Only reachable inside the Docker network |

## Getting started

Requires Docker and Docker Compose. Run the commands from the root of the repo.

**1. Create the network and volumes.** Both Compose files use them as `external`, so they must exist first:

```bash
docker network create docker-web-cicd_default
docker volume create monitoring_prometheus_data
docker volume create monitoring_grafana_data
```

**2. Set the Grafana password.** Grafana does not start without `GRAFANA_PASSWORD`:

```bash
cp monitoring/.env.example monitoring/.env
# Edit monitoring/.env and set a strong password
```

**3. Start the monitoring:**

```bash
docker compose -p monitoring -f monitoring/compose.yaml up -d
```

**4. Build and start the website** (the same way `deploy.sh` does it):

```bash
docker build -t nginx-website:local .
IMAGE_NAME=nginx-website IMAGE_TAG=local docker compose -p docker-web-cicd up -d
```

**5. Check that everything works:**

```bash
./scripts/health-check.sh
```

## CI/CD

The workflow is in `.github/workflows/ci.yml` and runs on push and pull request to `main`.

**Job `build`** (GitHub-hosted `ubuntu-latest`):
1. Validates both Compose files with `docker compose config -q`.
2. Checks the Nginx config with `nginx -t` (in `nginx:alpine`).
3. Checks `prometheus.yml` with `promtool check config`.
4. Builds the image with `docker build`.
5. On push only: logs in to GHCR and pushes an image for `linux/amd64` and `linux/arm64` with the tags `latest` and the commit SHA.

**Job `deploy`** (only on push to `main`, after `build` has passed):
1. Writes the SSH key and `known_hosts` from GitHub Secrets into the runner.
2. Connects to the server with `ssh` with no command after it. `deploy.sh` runs on the server.

**`scripts/deploy.sh`** does this on the server:
1. `git pull --ff-only` in `/home/ubuntu/web-projects/docker-web-cicd`.
2. Tags the current `nginx-website:local` as `nginx-website:previous`.
3. Builds a new image locally as `nginx-website:local`.
4. Restarts the website with `docker compose up -d --force-recreate`.
5. Health check: tries `http://127.0.0.1:8082/` up to 30 times, 2 seconds apart.
6. If the check fails, `nginx-website:previous` is started again and the script exits with an error.

GitHub Secrets used: `DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOST`, `DEPLOY_HOST`, `DEPLOY_USER` and the built-in `GITHUB_TOKEN`.

## Workflow

1. Make the change in a separate branch.
2. Open a pull request to `main`. The `build` job validates and builds, but nothing is deployed.
3. Merge to `main`. `build` runs again, pushes to GHCR, and `deploy` updates the server.
4. Check the result in GitHub Actions. Run `./scripts/health-check.sh` on the server if needed.

## Monitoring

The monitoring is started separately with `monitoring/compose.yaml` and shares the `docker-web-cicd_default` network with the website.

- **Prometheus** collects data every 15 seconds from three jobs:
  - `prometheus`: itself (`prometheus:9090`)
  - `node`: Node Exporter (`node-exporter:9100`)
  - `website`: Blackbox Exporter checks `http://website:80` with the `http_2xx` module
- **Grafana** gets the Prometheus data source and the "DevOps Monitoring Dashboard" loaded automatically (folder "Project Monitoring"). The dashboard shows target status, CPU, memory, disk and whether the website responds.
- **Node Exporter** reads the server's metrics via `pid: host` and `/` mounted read-only.
- Data is stored in the volumes `monitoring_prometheus_data` and `monitoring_grafana_data`.

## Health check

There are three levels:

- **Docker health check** in `compose.yaml`: `wget` against `127.0.0.1/` inside the container every 30 seconds.
- **Deploy check** in `deploy.sh`: `curl` against `http://127.0.0.1:8082/` after each deploy.
- **`scripts/health-check.sh`**: runs on the server and performs 13 checks:
  1. The five containers `nginx-website`, `prometheus`, `grafana`, `node-exporter` and `blackbox-exporter` are running.
  2. The website responds on `http://localhost:8082`.
  3. Prometheus responds on `/-/healthy`.
  4. Grafana responds on `/api/health`.
  5. The Prometheus jobs `prometheus`, `node` and `website` are `up`.
  6. `probe_success{job="website"}` is 1.
  7. Node Exporter provides CPU, memory and disk metrics.

  The script exits with code 0 if everything is OK, otherwise 1.

`scripts/diagnose.sh` gives a combined overview (memory, disk, containers, ports, logs, git status). It changes nothing.

## Security

- Only port 22 is open to the internet. The website, Grafana and Prometheus are reached through an SSH tunnel.
- Node Exporter is bound to `127.0.0.1`, and Blackbox Exporter has no published port.
- The Grafana password is in `monitoring/.env`, which is in `.gitignore`. Compose stops if the password is missing.
- `.env` is also excluded from the Docker image via `.dockerignore`.
- The SSH key, host address and user are stored in GitHub Secrets, not in the repo.
- The deploy job uses `StrictHostKeyChecking=yes` and a stored `known_hosts`, so it only connects to the right server.
- The workflow only has read access to the repo (`contents: read`). Only `build` may write to GHCR (`packages: write`).

## Known limitations

- **The GHCR image is not used for deploy.** CI builds and pushes an image for two architectures, but `deploy.sh` builds its own image on the server.
- **The default image name in `compose.yaml` does not match CI.** `compose.yaml` points to `ghcr.io/erikandersen/...`, while CI pushes to `ghcr.io/eriksomethingsomething/...`. It only works because `deploy.sh` sets `IMAGE_NAME` and `IMAGE_TAG`.
- **Rollback only covers the image.** The code from `git pull` stays in place, even when the old container is started again.
- **The first deploy has no rollback,** because `nginx-website:previous` does not exist yet.
- **`deploy.sh` does not update the monitoring.** Changes in `monitoring/` must be restarted by hand.
- **The deploy check only looks at the website.** `health-check.sh` is not run automatically.
- **Ports 8082, 3000 and 9090 are bound to all network interfaces** in Compose. The firewall is what keeps them closed to the internet.
- **Images without a fixed version:** Prometheus, Grafana and the exporters use `latest`, and CI checks Nginx with `nginx:alpine` instead of `1.31.9-alpine`.
- `MONITORING_NETWORK` in `.env.example` is not used by any file.
- `html/style.css` loads fonts from Google Fonts.
- `docs/` is outdated and describes an earlier setup.
