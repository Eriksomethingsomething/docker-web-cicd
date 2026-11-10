# Automated CI/CD Deployment and Monitoring Platform for a Dockerized Nginx Website

## 1. Project Overview

This project focuses on building an automated CI/CD deployment and monitoring platform for a Dockerized Nginx website.

The solution uses GitHub Actions to automate continuous integration, Docker to build container images, and GitHub Container Registry (GHCR) to store versioned images.

The website is deployed using Docker Compose on an Ubuntu virtual machine. Prometheus and Grafana are used to monitor system resources and website availability.

The project also includes an automated Health Checker script that verifies the status of the website and monitoring services.

The main goal is to demonstrate how modern DevOps tools can work together to create a reliable and repeatable deployment process.

## 2. Project Objectives

The main objectives are:

- Build and run a website using Docker and Nginx.
- Automate validation and image building with GitHub Actions.
- Publish Docker images to GitHub Container Registry.
- Deploy the website using Docker Compose on Ubuntu.
- Monitor CPU, memory, disk usage, and website availability.
- Implement container health checks.
- Create an automated Health Checker script.
- Investigate automated deployment and rollback strategies.

## 3. Technologies Used

| Technology | Purpose |
|---|---|
| HTML, CSS and JavaScript | Website frontend |
| Nginx | Web server |
| Docker | Containerization |
| Docker Compose | Container management |
| Git and GitHub | Version control and source code hosting |
| GitHub Actions | CI/CD automation |
| GitHub Container Registry | Docker image storage |
| Ubuntu | Deployment environment |
| Prometheus | Metrics collection |
| Grafana | Monitoring dashboards |
| Node Exporter | System metrics |
| Blackbox Exporter | Website availability checks |
| Bash | Automated health checking |

## 4. Project Structure

```text
docker-web-cicd/
├── .github/
│   └── workflows/
│       └── ci.yml
├── html/
├── nginx/
├── monitoring/
│   ├── prometheus.yml
│   └── compose.yaml
├── scripts/
│   └── health-check.sh
├── Dockerfile
├── compose.yaml
├── compose.deploy.yaml
└── README.md
```

## 5. System Architecture

The project consists of three main parts:

1. **Source code:** The website and configuration files are stored in GitHub.
2. **CI/CD pipeline:** GitHub Actions validates the project, builds Docker images, and publishes them to GHCR.
3. **Deployment and monitoring:** Ubuntu runs the website using Docker Compose. Prometheus collects metrics, while Grafana displays monitoring dashboards.

The Health Checker runs separately on the Ubuntu host and checks whether the main services are working correctly.

## 6. Continuous Integration and Delivery

GitHub Actions is used to automate the build and image publishing process.

The pipeline is designed to:

- Run when changes are pushed to the main branch.
- Validate the Nginx configuration.
- Build the Docker image.
- Publish the image to GitHub Container Registry.
- Tag images with `latest` and a commit SHA.

The deployment configuration also supports running the website on the Ubuntu virtual machine using Docker Compose.

This makes it possible to identify and use specific versions of the application.

## 7. Docker Deployment

The website is packaged as a Docker image and deployed on an Ubuntu virtual machine using Docker Compose.

The deployment configuration includes:

- A Docker image hosted on GHCR.
- Port mapping from host port `8082` to container port `80`.
- Automatic restart policy.
- Container health checks.

### Website access

The Ubuntu virtual machine currently uses the IP address `192.168.136.130`.

The website can be accessed at:

**http://192.168.136.130:8082**

### Ubuntu server services

| Service | URL |
|---|---|
| Website | http://192.168.136.130:8082 |
| Prometheus | http://192.168.136.130:9090 |
| Grafana | http://192.168.136.130:3000 |

**Note:** The Ubuntu virtual machine receives its IP address dynamically through VMware networking. The address may change after a restart.

If access stops working, check the current IP address in Ubuntu using:

```bash
ip -4 addr show
```

Update the URLs in this documentation if the IP address changes.

## 8. Monitoring

The monitoring platform uses Prometheus and Grafana.

The monitoring stack includes:

- **Prometheus:** Collects and stores metrics.
- **Grafana:** Displays metrics in dashboards.
- **Node Exporter:** Collects CPU, memory, and disk metrics from Ubuntu.
- **Blackbox Exporter:** Checks whether the website responds successfully.

The goal is to monitor both the server and the availability of the website.

## 9. Automated Health Checker

The project includes a Bash-based Health Checker script that automatically checks whether the website and monitoring platform are working correctly.

The script runs locally on the Ubuntu virtual machine and does not require an additional Docker container.

### What does it check?

The Health Checker performs 13 checks across the following areas:

- **Docker containers:** Verifies that Nginx, Prometheus, Grafana, Node Exporter, and Blackbox Exporter are running.
- **Website availability:** Checks whether the website responds successfully.
- **Prometheus:** Verifies that Prometheus is healthy.
- **Grafana:** Verifies that Grafana is healthy.
- **Prometheus targets:** Checks that the required monitoring targets are UP.
- **Blackbox Exporter:** Verifies that the website availability probe succeeds.
- **Node Exporter:** Checks that CPU, memory, and root disk metrics are available.

### How to run the Health Checker

Run the following command from the project directory on Ubuntu:

```bash
./scripts/health-check.sh
```

### Understanding the results

The script reports each check as either:

- **PASS:** The check was successful.
- **FAIL:** The check detected a problem.

At the end, the script displays a summary of passed and failed checks.

A successful result means that all required checks passed at the time the script was executed.

The Health Checker helps detect problems early and makes it easier to verify the overall health of the deployment and monitoring environment.

## 10. Testing and Verification

The project includes several tests:

- Validate the Nginx configuration.
- Build the Docker image.
- Check container health.
- Verify that the website returns HTTP 200.
- Check that Prometheus collects metrics.
- Verify that Grafana displays monitoring data.
- Check website availability using Blackbox Exporter.
- Verify successful GitHub Actions build and image publishing.
- Run the automated Health Checker and verify that all checks pass.

## 11. Future Improvements

Possible improvements include:

- Automated rollback to a previous working image.
- Grafana dashboard provisioning through configuration files.
- Infrastructure configuration using Ansible.
- Improved deployment security and secrets management.
- A stable IP address or hostname for the Ubuntu virtual machine.

## 12. Author

**Erik Andersen**

This project was developed as part of a practical DevOps learning project, focusing on containerization, CI/CD automation, deployment, and monitoring.
