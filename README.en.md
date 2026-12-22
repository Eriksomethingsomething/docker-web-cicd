# docker-web-cicd

[Norsk versjon](README.md)

[![CI/CD Pipeline](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml/badge.svg)](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml)

## One system, three projects

Three projects together run a website on an Oracle Cloud server, from an empty account to an alert on my phone:

| Project | Role |
| :--- | :--- |
| [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle) | **Builds the server.** Terraform creates it, and Ansible secures it and sets it up |
| **docker-web-cicd** (this one) | **Delivers the website.** Every push to `main` is tested, built and deployed automatically, with rollback |
| [oppetidsvakt](https://github.com/Eriksomethingsomething/oppetidsvakt) | **Keeps watch.** Checks the website every 10 seconds and alerts by phone and email |

The diagram under [Architecture](#architecture) shows how they fit together.

## Short description

A static website (the "TRAILBOUND" demo store) running in an Nginx container. GitHub Actions checks and builds the project, and deploys to an Oracle Cloud server over SSH. Prometheus, Grafana, Node Exporter and Blackbox Exporter monitor the server and the website.

The server is Oracle Cloud Always Free in Stockholm running Ubuntu 24.04.

## Architecture

```mermaid
flowchart TD
    DEV["Developer"] -->|git push / pull request| REPO["GitHub repo"]

    subgraph ADMINPC["ansible-oracle: run from Mac or Windows"]
        TF["Terraform<br>creates the server in Oracle"]
        ANS["Ansible<br>security, Docker, apps"]
    end

    subgraph GHA["GitHub Actions (ubuntu-latest)"]
        BUILD["Job: build<br>validates config, builds image,<br>pushes to GHCR on push"]
        DEPLOY["Job: deploy<br>only on push to main"]
    end

    REPO --> BUILD
    BUILD --> DEPLOY
    BUILD -->|push| GHCR["ghcr.io"]

    subgraph SERVER["Oracle Cloud server (Ubuntu 24.04)"]
        SCRIPT["deploy.sh"]
        VAKT["oppetidsvakt<br>systemd service"]
        subgraph NET["Docker network: docker-web-cicd_default"]
            WEB["nginx-website<br>127.0.0.1:8082 → 80"]
            PROM["prometheus<br>127.0.0.1:9090"]
            GRAF["grafana<br>127.0.0.1:3000"]
            NODE["node-exporter<br>127.0.0.1:9100"]
            BB["blackbox-exporter<br>9115 (internal only)"]
        end
    end

    TF -->|creates| SERVER
    ANS -->|SSH: first setup,<br>deploy.sh and deploy key| SERVER
    DEPLOY -->|SSH, port 22| SCRIPT
    SCRIPT -->|git pull --ff-only| REPO
    SCRIPT -->|docker build + compose up| WEB
    PROM --> NODE
    PROM --> BB
    BB -->|http://website:80| WEB
    GRAF --> PROM
    VAKT -->|checks every 10 seconds| WEB
    VAKT -->|alert on down/up| NTFY["ntfy + email"]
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
├── docs/                      # architecture.md and operations.md (see Known limitations)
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
| Node Exporter | http://localhost:9100/metrics | Add `-L 9100:localhost:9100` if needed |
| Blackbox Exporter | – | No published port. Only reachable inside the Docker network |

All published ports are bound to `127.0.0.1`, so they only answer on the server itself. The SSH tunnel is the only way in.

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
2. Connects to the server with `ssh` with no command after it. The deploy key is locked in `authorized_keys` with `restrict,command="/home/ubuntu/deploy.sh"`, so it can only run `deploy.sh`. It cannot open a shell, forward ports or run other commands.

**`scripts/deploy.sh`** does this on the server:
1. `git pull --ff-only` in `/home/ubuntu/web-projects/docker-web-cicd`. Stops if it fails.
2. Builds a new image locally as `nginx-website:local`. Stops if the build fails.
3. Restarts the website with `docker compose up -d --force-recreate`.
4. Health check: tries `http://127.0.0.1:8082/` up to 30 times, 2 seconds apart (about 60 seconds).
5. If the check passes, `nginx-website:local` is tagged as `nginx-website:previous`. Only a version that has passed the check becomes the fallback.
6. If the check fails, `nginx-website:previous` is started again and the script exits with an error, so the job turns red in GitHub Actions.

The server runs the copy `/home/ubuntu/deploy.sh`, not the file in the repo. The copy and the deploy key are put in place by `playbooks/apper/deploy.yml` in [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle).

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
- **Alerting** is not done here, but by [Oppetidsvakt](https://github.com/Eriksomethingsomething/oppetidsvakt). It is a Python service under systemd that checks `http://localhost:8082` every 10 seconds and alerts with ntfy and email when the website goes down or comes back up.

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
- All published ports (8082, 3000, 9090, 9100) are bound to `127.0.0.1`, and Blackbox Exporter has no published port. This matters because ports published by Docker bypass the firewall's `INPUT` rules. The firewall alone would not close them.
- The deploy key can only run `deploy.sh` (`restrict,command=...` in `authorized_keys`). Full admin access to the server is not stored in GitHub.
- The server itself is secured with Ansible in [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle): no root login, no SSH passwords, a firewall and automatic security updates.
- The Grafana password is in `monitoring/.env`, which is in `.gitignore`. Compose stops if the password is missing.
- `.env` is also excluded from the Docker image via `.dockerignore`.
- The SSH key, host address and user are stored in GitHub Secrets, not in the repo.
- The deploy job uses `StrictHostKeyChecking=yes` and a stored `known_hosts`, so it only connects to the right server.
- The workflow only has read access to the repo (`contents: read`). Only `build` may write to GHCR (`packages: write`).

## Known limitations

- **The GHCR image is not used for deploy.** CI builds and pushes an image for two architectures, but `deploy.sh` builds its own image on the server. The server is x86, so the `arm64` build is not used at all.
- **The default image name in `compose.yaml` does not match CI.** `compose.yaml` points to `ghcr.io/erikandersen/...`, while CI pushes to `ghcr.io/eriksomethingsomething/...`. It only works because `deploy.sh` sets `IMAGE_NAME` and `IMAGE_TAG`.
- **Rollback only covers the image.** The code from `git pull` stays in place, even when the old container is started again.
- **The first deploy has no rollback,** because `nginx-website:previous` does not exist yet.
- **`deploy.sh` does not update the monitoring.** Changes in `monitoring/` must be restarted by hand.
- **The deploy check only looks at the website.** `health-check.sh` is not run automatically.
- **Changes to `scripts/deploy.sh` do not apply on their own.** The server runs the copy `~/deploy.sh`, which is only updated when `deploy.yml` in ansible-oracle is run.
- **Two deploys can run at the same time.** The workflow has no `concurrency:`, so two quick pushes to `main` can start `deploy.sh` twice at once.
- **No security scanning in the pipeline.** CI does not scan the image for vulnerabilities or look for secrets in the code (for example with Trivy or gitleaks).
- **No memory limit on the containers.** The server has about 1 GB of RAM, and no service has `mem_limit`.
- **Images without a fixed version:** Prometheus, Grafana and the exporters use `latest`, and CI checks Nginx with `nginx:alpine` instead of `1.31.9-alpine`.
- **The website is not public.** It is only reachable through an SSH tunnel, and there is no HTTPS.
- `MONITORING_NETWORK` in `.env.example` is not used by any file.
- `html/style.css` loads fonts from Google Fonts.
- `docs/` has not been updated after the two latest changes (the order in `deploy.sh` and the ports bound to `127.0.0.1`). The README is correct.
