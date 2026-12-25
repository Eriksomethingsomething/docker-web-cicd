# docker-web-cicd

[Norsk versjon](README.no.md)

[![CI/CD Pipeline](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml/badge.svg)](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml)

A static website (the "TRAILBOUND" demo store) served by Nginx in a Docker container on an Oracle Cloud Always Free server (Ubuntu 24.04). Every push to `main` is scanned for secrets and misconfigurations, built, and deployed automatically over SSH, with a health check and automatic rollback. Prometheus and Grafana monitor both the server and the website.

```mermaid
flowchart LR
    dev["Developer"] -->|"push / pull request"| checks
    subgraph gha["GitHub Actions"]
        checks["Gitleaks, Trivy and config validation"] --> build["Build image (amd64, arm64)"]
    end
    build -->|"push to main"| ghcr[("GitHub Container Registry")]
    build -->|"push to main: SSH runs deploy.sh"| deploy
    subgraph server["Oracle Cloud server (Ubuntu 24.04)"]
        deploy["deploy.sh: git pull, docker build, health check, rollback"] --> web["Nginx container (website)"]
        prom["Prometheus"] --> node["Node Exporter"]
        prom --> bb["Blackbox Exporter"]
        bb -->|"HTTP probe"| web
        graf["Grafana"] --> prom
    end
    you["You"] -->|"SSH tunnel, port 22"| server
```

## Getting Started

### Prerequisites

- [Docker](https://docs.docker.com/get-docker/) with Docker Compose v2
- Git
- `curl` and `python3` (used by `scripts/health-check.sh`)
- Optional: [pre-commit](https://pre-commit.com/) to run Gitleaks before each commit

### Installation

1. Clone the repository:

   ```bash
   git clone https://github.com/Eriksomethingsomething/docker-web-cicd.git
   cd docker-web-cicd
   ```

2. Create the Docker network and volumes. Both Compose files declare them as `external`, so they must exist first:

   ```bash
   docker network create docker-web-cicd_default
   docker volume create monitoring_prometheus_data
   docker volume create monitoring_grafana_data
   ```

3. Create the monitoring environment file and set a strong Grafana admin password. Grafana will not start without `GRAFANA_PASSWORD`:

   ```bash
   cp monitoring/.env.example monitoring/.env
   # Edit monitoring/.env and set GRAFANA_PASSWORD
   ```

4. Optional: enable the Gitleaks pre-commit hook (once per machine):

   ```bash
   pre-commit install
   ```

## Usage

### Run locally

Start the monitoring stack:

```bash
docker compose -p monitoring -f monitoring/compose.yaml up -d
```

Build and start the website the same way `scripts/deploy.sh` does on the server:

```bash
docker build -t nginx-website:local .
IMAGE_NAME=nginx-website IMAGE_TAG=local docker compose -p docker-web-cicd up -d
```

Verify that everything is running:

```bash
./scripts/health-check.sh
```

| Service | URL |
| :--- | :--- |
| Website | http://localhost:8082 |
| Grafana | http://localhost:3000 (user `admin`, password from `GRAFANA_PASSWORD`) |
| Prometheus | http://localhost:9090 |
| Node Exporter | http://localhost:9100/metrics |

All published ports are bound to `127.0.0.1`. Blackbox Exporter is only reachable inside the Docker network.

### Deploy to production

1. Make your change on a branch and open a pull request against `main`. The pipeline runs all checks but does not deploy.
2. Merge to `main`. The `deploy` job connects to the server over SSH and runs `deploy.sh`, which:
   - runs `git pull --ff-only`,
   - builds the image as `nginx-website:local`,
   - restarts the website and checks that it responds,
   - tags a healthy build as `nginx-website:previous`, or rolls back to the previous image if the health check fails.
3. Check the job log in GitHub Actions for `Deploy OK`, or `Deploy failed, rolling back` followed by `Rolled back`.

To re-run a deploy, use **Re-run jobs** on the workflow run in GitHub Actions. The production folder on the server must never be edited by hand.

### Access the server

Only port 22 is open. Reach the services through an SSH tunnel:

```bash
ssh -L 8082:localhost:8082 -L 3000:localhost:3000 -L 9090:localhost:9090 <user>@<server-ip>
```

On the server, `scripts/health-check.sh` runs the health checks and `scripts/diagnose.sh` prints a read-only status report (memory, disk, containers, ports, logs and Git status).

## Technology and Features

### Features

- **Automated CI/CD** with GitHub Actions on every push and pull request to `main`. Deploys run only on push to `main`, one at a time.
- **Security checks in the pipeline:** Gitleaks scans the full Git history for secrets, and Trivy scans the configuration and the built image. Findings rated `HIGH` or `CRITICAL` stop the pipeline.
- **Configuration validation** of both Compose files, the Nginx configuration and the Prometheus configuration.
- **Multi-architecture image** (`linux/amd64`, `linux/arm64`) pushed to GitHub Container Registry on push.
- **Health check and rollback** in `deploy.sh`. Only a build that passes the health check becomes the rollback image.
- **Hardened Nginx:** runs as the non-root `nginx` user, hides its version and sends security headers.
- **Locked-down deploy key:** the key stored in GitHub can only run `deploy.sh` on the server.
- **Monitoring** of CPU, memory, disk and website availability with a provisioned Grafana dashboard.
- **Resource limits:** every container has a memory limit, and third-party images are pinned to fixed versions.

### Technologies

| Area | Tools |
| :--- | :--- |
| Web server | Nginx 1.31 (Alpine), HTML, CSS, JavaScript |
| Containers | Docker, Docker Compose, Docker Buildx |
| CI/CD | GitHub Actions, GitHub Container Registry |
| Security | Gitleaks, Trivy, pre-commit |
| Monitoring | Prometheus, Grafana, Node Exporter, Blackbox Exporter |
| Hosting | Oracle Cloud Always Free, Ubuntu 24.04 |
| Scripting | Bash |

### Project structure

```text
.
├── .github/workflows/ci.yml   # CI/CD pipeline
├── Dockerfile                 # Nginx image
├── compose.yaml               # Website service
├── html/                      # Static website
├── nginx/default.conf         # Nginx configuration
├── monitoring/                # Prometheus, Grafana and exporters
└── scripts/                   # deploy.sh, health-check.sh, diagnose.sh
```

### Related projects

| Project | Role |
| :--- | :--- |
| [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle) | Provisions and hardens the server with Ansible, and creates a test server with Terraform |
| **docker-web-cicd** (this project) | Builds, tests and deploys the website |
| [oppetidsvakt](https://github.com/Eriksomethingsomething/oppetidsvakt) | Monitors the website and sends alerts by push notification and email |

### Known limitations

- Rollback restores the previous image, not the code. The code from `git pull` stays on the server.
- Trivy scans the image built in CI, not the image the server builds later, so installed packages may differ.
- The image scan ignores vulnerabilities without an available fix (`--ignore-unfixed`) and anything below `HIGH`.
- Changes to `scripts/deploy.sh` are not applied automatically. The server runs its own copy, `~/deploy.sh`, which is updated by the `deploy.yml` playbook in ansible-oracle.
- Changes in `monitoring/` reach the server on the next deploy, but the monitoring stack must be restarted manually.

## Contributing and License

### Contributing

Bug reports and suggestions are welcome through [GitHub Issues](https://github.com/Eriksomethingsomething/docker-web-cicd/issues).

To contribute a change:

1. Fork the repository and create a branch from `main`.
2. Install the pre-commit hook with `pre-commit install`.
3. Test your change locally as described under [Usage](#usage).
4. Open a pull request against `main`. All pipeline checks must pass before it can be merged.

Never commit secrets. Use `monitoring/.env` locally and GitHub Secrets in CI.

### License

This project does not currently include a license file. Without a license, all rights are reserved by the author.
