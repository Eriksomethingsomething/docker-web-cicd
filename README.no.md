# docker-web-cicd

[English version](README.md)

[![CI/CD Pipeline](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml/badge.svg)](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml)

En statisk nettside (demobutikken «TRAILBOUND») som kjører i Nginx i en Docker-container på en Oracle Cloud Always Free-server (Ubuntu 24.04). Ved hver push til `main` blir koden sjekket for hemmeligheter og usikkert oppsett, bygget og deployet automatisk over SSH, med helsesjekk og automatisk rollback. Prometheus og Grafana overvåker både serveren og nettsiden.

```mermaid
flowchart LR
    dev["Utvikler"] -->|"push / pull request"| checks
    subgraph gha["GitHub Actions"]
        checks["Gitleaks, Trivy og validering av oppsett"] --> build["Bygg image (amd64, arm64)"]
    end
    build -->|"push til main"| ghcr[("GitHub Container Registry")]
    build -->|"push til main: SSH kjører deploy.sh"| deploy
    subgraph server["Oracle Cloud-server (Ubuntu 24.04)"]
        deploy["deploy.sh: git pull, docker build, helsesjekk, rollback"] --> web["Nginx-container (nettside)"]
        prom["Prometheus"] --> node["Node Exporter"]
        prom --> bb["Blackbox Exporter"]
        bb -->|"HTTP-sjekk"| web
        graf["Grafana"] --> prom
    end
    you["Deg"] -->|"SSH-tunnel, port 22"| server
```

## Installasjon

### Forutsetninger

- [Docker](https://docs.docker.com/get-docker/) med Docker Compose v2
- Git
- `curl` og `python3` (brukes av `scripts/health-check.sh`)
- Valgfritt: [pre-commit](https://pre-commit.com/) for å kjøre Gitleaks før hver commit

### Steg for steg

1. Klon repoet:

   ```bash
   git clone https://github.com/Eriksomethingsomething/docker-web-cicd.git
   cd docker-web-cicd
   ```

2. Lag Docker-nettverket og volumene. Begge Compose-filene bruker dem som `external`, så de må finnes først:

   ```bash
   docker network create docker-web-cicd_default
   docker volume create monitoring_prometheus_data
   docker volume create monitoring_grafana_data
   ```

3. Lag miljøfilen for overvåkingen og sett et sterkt admin-passord for Grafana. Grafana starter ikke uten `GRAFANA_PASSWORD`:

   ```bash
   cp monitoring/.env.example monitoring/.env
   # Rediger monitoring/.env og sett GRAFANA_PASSWORD
   ```

4. Valgfritt: slå på Gitleaks før hver commit (én gang per maskin):

   ```bash
   pre-commit install
   ```

## Bruk

### Kjøre lokalt

Start overvåkingen:

```bash
docker compose -p monitoring -f monitoring/compose.yaml up -d
```

Bygg og start nettsiden slik `scripts/deploy.sh` gjør det på serveren:

```bash
docker build -t nginx-website:local .
IMAGE_NAME=nginx-website IMAGE_TAG=local docker compose -p docker-web-cicd up -d
```

Sjekk at alt kjører:

```bash
./scripts/health-check.sh
```

| Tjeneste | Adresse |
| :--- | :--- |
| Nettside | http://localhost:8082 |
| Grafana | http://localhost:3000 (bruker `admin`, passord fra `GRAFANA_PASSWORD`) |
| Prometheus | http://localhost:9090 |
| Node Exporter | http://localhost:9100/metrics |

Alle publiserte porter er bundet til `127.0.0.1`. Blackbox Exporter kan bare nås inne i Docker-nettverket.

### Deploy til produksjon

1. Gjør endringen i en branch og åpne en pull request mot `main`. Pipelinen kjører alle sjekkene, men deployer ikke.
2. Merge til `main`. Jobben `deploy` kobler seg til serveren over SSH og kjører `deploy.sh`, som:
   - kjører `git pull --ff-only`,
   - bygger imaget som `nginx-website:local`,
   - starter nettsiden på nytt og sjekker at den svarer,
   - tagger et bygg som består sjekken som `nginx-website:previous`, eller ruller tilbake til forrige image hvis helsesjekken feiler.
3. Se loggen til jobben i GitHub Actions etter `Deploy OK`, eller `Deploy failed, rolling back` fulgt av `Rolled back`.

Vil du kjøre en deploy på nytt, bruk **Re-run jobs** på workflow-kjøringen i GitHub Actions. Produksjonsmappen på serveren skal aldri redigeres for hånd.

### Tilgang til serveren

Bare port 22 er åpen. Tjenestene nås via SSH-tunnel:

```bash
ssh -L 8082:localhost:8082 -L 3000:localhost:3000 -L 9090:localhost:9090 <bruker>@<server-IP>
```

På serveren kjører `scripts/health-check.sh` helsesjekkene, og `scripts/diagnose.sh` skriver ut en statusrapport som bare leser (minne, disk, containere, porter, logger og Git-status).

## Teknologi og funksjoner

### Funksjoner

- **Automatisk CI/CD** med GitHub Actions ved hver push og pull request mot `main`. Deploy skjer bare ved push til `main`, én om gangen.
- **Sikkerhetssjekker i pipelinen:** Gitleaks leter etter hemmeligheter i hele Git-historikken, og Trivy sjekker oppsettet og det ferdige imaget. Funn med alvorlighet `HIGH` eller `CRITICAL` stopper pipelinen.
- **Validering av oppsett** for begge Compose-filene, Nginx og Prometheus.
- **Image for flere arkitekturer** (`linux/amd64`, `linux/arm64`) som pushes til GitHub Container Registry ved push.
- **Helsesjekk og rollback** i `deploy.sh`. Bare et bygg som består helsesjekken, blir reserve for rollback.
- **Sikret Nginx:** kjører som brukeren `nginx`, ikke root, skjuler versjonen og sender sikkerhetsheaders.
- **Låst deploy-nøkkel:** nøkkelen i GitHub kan bare kjøre `deploy.sh` på serveren.
- **Overvåking** av CPU, minne, disk og om nettsiden er oppe, med et ferdig Grafana-dashboard.
- **Ressursgrenser:** alle containere har minnegrense, og images fra andre har fast versjon.

### Teknologier

| Område | Verktøy |
| :--- | :--- |
| Webserver | Nginx 1.31 (Alpine), HTML, CSS, JavaScript |
| Containere | Docker, Docker Compose, Docker Buildx |
| CI/CD | GitHub Actions, GitHub Container Registry |
| Sikkerhet | Gitleaks, Trivy, pre-commit |
| Overvåking | Prometheus, Grafana, Node Exporter, Blackbox Exporter |
| Drift | Oracle Cloud Always Free, Ubuntu 24.04 |
| Skript | Bash |

### Mappestruktur

```text
.
├── .github/workflows/ci.yml   # CI/CD-pipeline
├── Dockerfile                 # Nginx-image
├── compose.yaml               # Nettsiden
├── html/                      # Statisk nettside
├── nginx/default.conf         # Nginx-oppsett
├── monitoring/                # Prometheus, Grafana og exportere
└── scripts/                   # deploy.sh, health-check.sh, diagnose.sh
```

### Relaterte prosjekter

| Prosjekt | Rolle |
| :--- | :--- |
| [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle) | Setter opp og sikrer serveren med Ansible, og lager en testserver med Terraform |
| **docker-web-cicd** (dette prosjektet) | Bygger, tester og deployer nettsiden |
| [oppetidsvakt](https://github.com/Eriksomethingsomething/oppetidsvakt) | Overvåker nettsiden og varsler med push-varsel og e-post |

### Kjente begrensninger

- Rollback henter tilbake forrige image, ikke koden. Koden fra `git pull` blir liggende på serveren.
- Trivy skanner imaget som bygges i CI, ikke imaget serveren bygger senere, så pakkene kan være ulike.
- Skanningen av imaget hopper over sårbarheter uten rettelse (`--ignore-unfixed`) og alt under `HIGH`.
- Endringer i `scripts/deploy.sh` gjelder ikke av seg selv. Serveren kjører sin egen kopi, `~/deploy.sh`, som oppdateres med playbooken `deploy.yml` i ansible-oracle.
- Endringer i `monitoring/` kommer til serveren ved neste deploy, men overvåkingen må startes på nytt for hånd.

## Bidrag og lisens

### Bidrag

Feilmeldinger og forslag tas imot via [GitHub Issues](https://github.com/Eriksomethingsomething/docker-web-cicd/issues).

Slik bidrar du med en endring:

1. Lag en fork av repoet og en branch fra `main`.
2. Installer pre-commit-hooken med `pre-commit install`.
3. Test endringen lokalt som beskrevet under [Bruk](#bruk).
4. Åpne en pull request mot `main`. Alle sjekkene i pipelinen må bestå før den kan merges.

Commit aldri hemmeligheter. Bruk `monitoring/.env` lokalt og GitHub Secrets i CI.

### Lisens

Prosjektet har foreløpig ingen lisensfil. Uten lisens har forfatteren alle rettigheter.
