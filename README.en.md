# docker-web-cicd

[Norsk versjon](README.md)

[![CI/CD Pipeline](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml/badge.svg)](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml)

A static website (the "TRAILBOUND" demo store) in an Nginx container on an Oracle Cloud server (Always Free, Stockholm, Ubuntu 24.04). Every push to `main` is checked, built and deployed automatically over SSH, with a health check and rollback. Prometheus and Grafana monitor the server and the website.

## From DevOps to DevSecOps

The project started as DevOps: automatic build and deploy. Now it is DevSecOps: security checks are part of the pipeline, not something done afterwards. Gitleaks looks for secrets, and Trivy checks the configuration and the image. If they find something serious, the pipeline stops before anything is pushed or deployed.

## One system, three projects

| Project | Role |
| :--- | :--- |
| [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle) | **Sets up the server.** Ansible secures it and sets it up. Terraform creates a test server |
| **docker-web-cicd** (this one) | **Delivers the website.** Every push to `main` is tested, built and deployed automatically, with rollback |
| [oppetidsvakt](https://github.com/Eriksomethingsomething/oppetidsvakt) | **Keeps watch.** Checks the website every 10 seconds and alerts by phone and email |

## Architecture

```mermaid
flowchart LR
    subgraph SERVER["Oracle Cloud server"]
        WEB["Website<br>Nginx"]
        MON["Prometheus<br>+ Grafana"]
        VAKT["Oppetidsvakt"]
    end

    DEV["Developer"] -->|push| REPO["GitHub"]
    REPO --> CI["GitHub Actions<br>Gitleaks → Trivy → build → deploy"]
    CI -->|SSH, locked key| WEB
    ANS["ansible-oracle"] -->|sets up| SERVER
    MON --> WEB
    VAKT --> WEB
    VAKT -->|alert| NTFY["ntfy + email"]
    ADMIN["Administrator"] -->|SSH tunnel| SERVER
```

The full diagram with ports, network and the test server is in [docs/architecture.md](docs/architecture.md#2-diagram) (in Norwegian).

## Pipeline

Runs on push and pull request to `main`. Deploy only happens on push to `main`. If a step fails, the rest stop.

| Step | What happens |
| :--- | :--- |
| 1. Gitleaks | Looks for secrets in the full Git history |
| 2. Trivy (config) | Checks the config files, including the Dockerfile |
| 3. Validation | Checks the Compose files, Nginx and Prometheus |
| 4. Build | Builds the image |
| 5. Trivy (image) | Scans the image for known vulnerabilities |
| 6. GHCR | Pushes the image (on push only) |
| 7. Deploy | Runs `deploy.sh` over SSH: pulls the code, builds, starts, checks, rolls back on failure. One deploy at a time |

Details: [docs/architecture.md](docs/architecture.md#6-cicd).

## Security

1. Gitleaks and Trivy stop the pipeline on findings with severity `HIGH` or `CRITICAL`.
2. Nginx runs as the `nginx` user, not root, and sends security headers.
3. Only port 22 is open to the internet. All Docker ports are bound to `127.0.0.1`, and the services are reached through an SSH tunnel.
4. The deploy key can only run `deploy.sh`. Full admin access to the server is not stored in GitHub.
5. Secrets are stored in GitHub Secrets and in `monitoring/.env` on the server, never in Git.
6. Third-party images have a fixed version, and every container has a memory limit.

More: [docs/architecture.md](docs/architecture.md#9-sikkerhet).

## Most important limitations

1. **Rollback only covers the image, not the code.** The code from `git pull` stays in place.
2. **Trivy scans the image in CI, not the one running on the server.** The server builds its own later, so the packages may differ.
3. **The image scan lets through vulnerabilities without a fix** (`--ignore-unfixed`) and everything below `HIGH`.
4. **Changes to `scripts/deploy.sh` do not apply on their own.** The server runs the copy `~/deploy.sh`, which is updated with `deploy.yml` in ansible-oracle.

All limitations: [docs/architecture.md](docs/architecture.md#10-kjente-begrensninger).

## Documentation

The documentation in `docs/` is in Norwegian.

- [docs/architecture.md](docs/architecture.md): how everything is built. Containers, CI/CD, monitoring, security, folder structure and all limitations.
- [docs/operations.md](docs/operations.md): operations. SSH tunnel, deploy, daily checks, maintenance, troubleshooting and how to run everything locally.
