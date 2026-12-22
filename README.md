# docker-web-cicd

[English version](README.en.md)

[![CI/CD Pipeline](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml/badge.svg)](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml)

## Ett system i tre prosjekter

Tre prosjekter drifter sammen en nettside på en Oracle Cloud-server, fra tom konto til varsel på mobilen:

| Prosjekt | Rolle |
| :--- | :--- |
| [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle) | **Bygger serveren.** Terraform lager den, og Ansible sikrer den og setter den opp |
| **docker-web-cicd** (dette) | **Leverer nettsiden.** Hver push til `main` blir testet, bygget og deployet automatisk, med rollback |
| [oppetidsvakt](https://github.com/Eriksomethingsomething/oppetidsvakt) | **Passer på.** Sjekker nettsiden hvert 10. sekund og varsler på mobil og e-post |

Diagrammet under [Arkitektur](#arkitektur) viser hvordan de henger sammen.

## Kort beskrivelse

En statisk nettside (demobutikken «TRAILBOUND») som kjører i en Nginx-container. GitHub Actions sjekker og bygger prosjektet, og deployer til en Oracle Cloud-server over SSH. Prometheus, Grafana, Node Exporter og Blackbox Exporter overvåker serveren og nettsiden.

Serveren er Oracle Cloud Always Free i Stockholm med Ubuntu 24.04.

## Arkitektur

```mermaid
flowchart TD
    DEV["Utvikler"] -->|git push / pull request| REPO["GitHub-repo"]

    subgraph ADMINPC["ansible-oracle: kjøres fra Mac eller Windows"]
        TF["Terraform<br>lager serveren i Oracle"]
        ANS["Ansible<br>sikkerhet, Docker, apper"]
    end

    subgraph GHA["GitHub Actions (ubuntu-latest)"]
        BUILD["Jobb: build<br>validerer config, bygger image,<br>pusher til GHCR ved push"]
        DEPLOY["Jobb: deploy<br>bare ved push til main"]
    end

    REPO --> BUILD
    BUILD --> DEPLOY
    BUILD -->|push| GHCR["ghcr.io"]

    subgraph SERVER["Oracle Cloud-server (Ubuntu 24.04)"]
        SCRIPT["deploy.sh"]
        VAKT["oppetidsvakt<br>systemd-tjeneste"]
        subgraph NET["Docker-nettverk: docker-web-cicd_default"]
            WEB["nginx-website<br>127.0.0.1:8082 → 80"]
            PROM["prometheus<br>127.0.0.1:9090"]
            GRAF["grafana<br>127.0.0.1:3000"]
            NODE["node-exporter<br>127.0.0.1:9100"]
            BB["blackbox-exporter<br>9115 (bare internt)"]
        end
    end

    TF -->|lager| SERVER
    ANS -->|SSH: første oppsett,<br>deploy.sh og deploy-nøkkel| SERVER
    DEPLOY -->|SSH, port 22| SCRIPT
    SCRIPT -->|git pull --ff-only| REPO
    SCRIPT -->|docker build + compose up| WEB
    PROM --> NODE
    PROM --> BB
    BB -->|http://website:80| WEB
    GRAF --> PROM
    VAKT -->|sjekker hvert 10. sekund| WEB
    VAKT -->|varsel ved nede/oppe| NTFY["ntfy + e-post"]
    ADMIN["Administrator"] -->|SSH-tunnel, port 22| SERVER
```

## Teknologier

| Del | Teknologi | Fra filen |
| :--- | :--- | :--- |
| Nettside | HTML, CSS, JavaScript (uten rammeverk) | `html/` |
| Webserver | Nginx `1.31.9-alpine` | `Dockerfile` |
| Containere | Docker og Docker Compose | `compose.yaml`, `monitoring/compose.yaml` |
| CI/CD | GitHub Actions | `.github/workflows/ci.yml` |
| Image-register | GitHub Container Registry (GHCR) | `ci.yml` |
| Metrikker | Prometheus (`latest`) | `monitoring/` |
| Dashboards | Grafana (`latest`) | `monitoring/grafana/` |
| Servermetrikker | Node Exporter (`latest`) | `monitoring/compose.yaml` |
| Tilgjengelighetssjekk | Blackbox Exporter (`latest`) | `monitoring/compose.yaml` |
| Skript | Bash (helsesjekken bruker også Python 3) | `scripts/` |

## Mappestruktur

```text
docker-web-cicd/
├── .github/workflows/ci.yml   # CI/CD: validering, bygg, GHCR, deploy over SSH
├── compose.yaml               # Nettsiden (container nginx-website)
├── Dockerfile                 # Nginx-image med html/ og nginx/default.conf
├── nginx/default.conf         # Nginx-oppsett med egen 404-side
├── html/                      # index.html, 404.html, script.js, style.css
├── monitoring/
│   ├── compose.yaml           # Prometheus, Grafana, Node Exporter, Blackbox Exporter
│   ├── prometheus.yml         # Hva Prometheus henter metrikker fra
│   ├── .env.example           # Mal for monitoring/.env (Grafana-passord)
│   └── grafana/
│       ├── provisioning/      # Datakilde og dashboard-oppsett lastes automatisk
│       └── dashboards/project-dashboard.json
├── scripts/
│   ├── deploy.sh              # Deploy med helsesjekk og rollback
│   ├── health-check.sh        # 13 sjekker av containere, tjenester og metrikker
│   └── diagnose.sh            # Skriver ut status for server og containere (bare lesing)
├── docs/                      # architecture.md og operations.md (se Kjente begrensninger)
├── CLAUDE.md, GEMINI.md       # Instruksjoner til AI-assistenter
└── README.md, README.en.md
```

## Tilgang til tjenestene

Bare port 22 (SSH) er åpen mot internett. Tjenestene nås derfor via SSH-tunnel:

```bash
ssh -L 8082:localhost:8082 -L 3000:localhost:3000 -L 9090:localhost:9090 <bruker>@<server-IP>
```

Åpne så i nettleseren på din egen maskin:

| Tjeneste | Adresse | Merknad |
| :--- | :--- | :--- |
| Nettside | http://localhost:8082 | |
| Grafana | http://localhost:3000 | Bruker `admin`, passord fra `GRAFANA_PASSWORD` |
| Prometheus | http://localhost:9090 | |
| Node Exporter | http://localhost:9100/metrics | Legg til `-L 9100:localhost:9100` ved behov |
| Blackbox Exporter | – | Ingen port ut. Bare tilgjengelig inne i Docker-nettverket |

Alle publiserte porter er bundet til `127.0.0.1`, så de svarer bare på selve serveren. SSH-tunnelen er eneste vei inn.

## Kom i gang

Krever Docker og Docker Compose. Kommandoene kjøres fra rotmappen i repoet.

**1. Lag nettverket og volumene.** Begge Compose-filene bruker dem som `external`, så de må finnes først:

```bash
docker network create docker-web-cicd_default
docker volume create monitoring_prometheus_data
docker volume create monitoring_grafana_data
```

**2. Sett Grafana-passordet.** Grafana starter ikke uten `GRAFANA_PASSWORD`:

```bash
cp monitoring/.env.example monitoring/.env
# Rediger monitoring/.env og sett et sterkt passord
```

**3. Start overvåkingen:**

```bash
docker compose -p monitoring -f monitoring/compose.yaml up -d
```

**4. Bygg og start nettsiden** (slik `deploy.sh` gjør det):

```bash
docker build -t nginx-website:local .
IMAGE_NAME=nginx-website IMAGE_TAG=local docker compose -p docker-web-cicd up -d
```

**5. Sjekk at alt virker:**

```bash
./scripts/health-check.sh
```

## CI/CD

Workflowen ligger i `.github/workflows/ci.yml` og kjører ved push og pull request mot `main`.

**Jobb `build`** (GitHub-hostet `ubuntu-latest`):
1. Validerer begge Compose-filene med `docker compose config -q`.
2. Sjekker Nginx-oppsettet med `nginx -t` (i `nginx:alpine`).
3. Sjekker `prometheus.yml` med `promtool check config`.
4. Bygger imaget med `docker build`.
5. Bare ved push: logger inn på GHCR og pusher et image for `linux/amd64` og `linux/arm64` med taggene `latest` og commit-SHA.

**Jobb `deploy`** (bare ved push til `main`, etter at `build` er godkjent):
1. Legger SSH-nøkkel og `known_hosts` fra GitHub Secrets inn i runneren.
2. Kobler til serveren med `ssh` uten kommando bak. Deploy-nøkkelen er låst i `authorized_keys` med `restrict,command="/home/ubuntu/deploy.sh"`, så den kan bare kjøre `deploy.sh`. Den kan ikke åpne et skall, videresende porter eller kjøre andre kommandoer.

**`scripts/deploy.sh`** gjør dette på serveren:
1. `git pull --ff-only` i `/home/ubuntu/web-projects/docker-web-cicd`. Stopper hvis det ikke går.
2. Bygger nytt image lokalt som `nginx-website:local`. Stopper hvis bygget feiler.
3. Starter nettsiden på nytt med `docker compose up -d --force-recreate`.
4. Helsesjekk: prøver `http://127.0.0.1:8082/` opptil 30 ganger, med 2 sekunder mellom (ca. 60 sekunder).
5. Består sjekken, tagges `nginx-website:local` som `nginx-website:previous`. Bare en versjon som har bestått sjekken, blir reserve.
6. Feiler sjekken, startes `nginx-website:previous` igjen, og skriptet avslutter med feil, slik at jobben blir rød i GitHub Actions.

Serveren kjører kopien `/home/ubuntu/deploy.sh`, ikke filen i repoet. Kopien og deploy-nøkkelen legges på plass av `playbooks/apper/deploy.yml` i [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle).

GitHub Secrets som brukes: `DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOST`, `DEPLOY_HOST`, `DEPLOY_USER` og den innebygde `GITHUB_TOKEN`.

## Arbeidsflyt

1. Gjør endringen i en egen branch.
2. Åpne en pull request mot `main`. Jobben `build` validerer og bygger, men ingenting deployes.
3. Merge til `main`. Da kjører `build` på nytt, pusher til GHCR, og `deploy` oppdaterer serveren.
4. Sjekk resultatet i GitHub Actions. Kjør `./scripts/health-check.sh` på serveren ved behov.

## Overvåking

Overvåkingen startes separat med `monitoring/compose.yaml` og deler nettverket `docker-web-cicd_default` med nettsiden.

- **Prometheus** henter data hvert 15. sekund fra tre jobber:
  - `prometheus`: seg selv (`prometheus:9090`)
  - `node`: Node Exporter (`node-exporter:9100`)
  - `website`: Blackbox Exporter sjekker `http://website:80` med modulen `http_2xx`
- **Grafana** får datakilden Prometheus og dashboardet «DevOps Monitoring Dashboard» lastet automatisk (mappen «Project Monitoring»). Dashboardet viser status for målene, CPU, minne, disk og om nettsiden svarer.
- **Node Exporter** leser serverens metrikker via `pid: host` og `/` montert skrivebeskyttet.
- Data lagres i volumene `monitoring_prometheus_data` og `monitoring_grafana_data`.
- **Varsling** gjøres ikke her, men av [Oppetidsvakt](https://github.com/Eriksomethingsomething/oppetidsvakt). Det er en Python-tjeneste under systemd som sjekker `http://localhost:8082` hvert 10. sekund og varsler med ntfy og e-post når nettsiden går ned eller kommer opp igjen.

## Helsesjekk

Det finnes tre nivåer:

- **Docker-helsesjekk** i `compose.yaml`: `wget` mot `127.0.0.1/` inne i containeren hvert 30. sekund.
- **Deploy-sjekk** i `deploy.sh`: `curl` mot `http://127.0.0.1:8082/` etter hver deploy.
- **`scripts/health-check.sh`**: kjøres på serveren og gjør 13 sjekker:
  1. De fem containerne `nginx-website`, `prometheus`, `grafana`, `node-exporter` og `blackbox-exporter` kjører.
  2. Nettsiden svarer på `http://localhost:8082`.
  3. Prometheus svarer på `/-/healthy`.
  4. Grafana svarer på `/api/health`.
  5. Prometheus-jobbene `prometheus`, `node` og `website` er `up`.
  6. `probe_success{job="website"}` er 1.
  7. Node Exporter gir CPU-, minne- og diskmetrikker.

  Skriptet avslutter med kode 0 hvis alt er OK, ellers 1.

`scripts/diagnose.sh` gir en samlet oversikt (minne, disk, containere, porter, logger, git-status). Den endrer ingenting.

## Sikkerhet

- Bare port 22 er åpen mot internett. Nettside, Grafana og Prometheus nås via SSH-tunnel.
- Alle publiserte porter (8082, 3000, 9090, 9100) er bundet til `127.0.0.1`, og Blackbox Exporter har ingen port ut. Dette er viktig fordi porter som Docker publiserer, går utenom brannmurens `INPUT`-regler. Brannmuren alene ville ikke stengt dem.
- Deploy-nøkkelen kan bare kjøre `deploy.sh` (`restrict,command=...` i `authorized_keys`). Full admin-tilgang til serveren ligger ikke i GitHub.
- Selve serveren sikres med Ansible i [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle): ingen root-innlogging, ingen passord over SSH, brannmur og automatiske sikkerhetsoppdateringer.
- Grafana-passordet ligger i `monitoring/.env`, som er i `.gitignore`. Compose stopper hvis passordet mangler.
- `.env` er også utelatt fra Docker-imaget via `.dockerignore`.
- SSH-nøkkel, vertsadresse og bruker ligger i GitHub Secrets, ikke i repoet.
- Deploy-jobben bruker `StrictHostKeyChecking=yes` og en lagret `known_hosts`, så den kobler bare til riktig server.
- Workflowen har bare lesetilgang til repoet (`contents: read`). Bare `build` får skrive til GHCR (`packages: write`).

## Kjente begrensninger

- **GHCR-imaget brukes ikke ved deploy.** CI bygger og pusher et image for to arkitekturer, men `deploy.sh` bygger sitt eget image på serveren. Serveren er x86, så `arm64`-bygget brukes ikke i det hele tatt.
- **Standard image-navn i `compose.yaml` stemmer ikke med CI.** `compose.yaml` peker til `ghcr.io/erikandersen/...`, mens CI pusher til `ghcr.io/eriksomethingsomething/...`. Det virker bare fordi `deploy.sh` setter `IMAGE_NAME` og `IMAGE_TAG`.
- **Rollback gjelder bare imaget.** Koden fra `git pull` blir liggende, selv om den gamle containeren startes igjen.
- **Første deploy har ingen rollback,** fordi `nginx-website:previous` ikke finnes ennå.
- **`deploy.sh` oppdaterer ikke overvåkingen.** Endringer i `monitoring/` må startes på nytt for hånd.
- **Deploy-sjekken ser bare på nettsiden.** `health-check.sh` kjøres ikke automatisk.
- **Endringer i `scripts/deploy.sh` gjelder ikke av seg selv.** Serveren kjører kopien `~/deploy.sh`, som bare oppdateres når `deploy.yml` i ansible-oracle kjøres.
- **To deploy kan kjøre samtidig.** Workflowen har ingen `concurrency:`, så to raske pusher til `main` kan starte `deploy.sh` to ganger på en gang.
- **Ingen sikkerhetsskanning i pipelinen.** CI skanner ikke imaget for sårbarheter og leter ikke etter hemmeligheter i koden (for eksempel med Trivy eller gitleaks).
- **Ingen minnegrense på containerne.** Serveren har ca. 1 GB RAM, og ingen tjeneste har `mem_limit`.
- **Bilder uten fast versjon:** Prometheus, Grafana og exporterne bruker `latest`, og CI sjekker Nginx med `nginx:alpine` i stedet for `1.31.9-alpine`.
- **Nettsiden er ikke offentlig.** Den nås bare via SSH-tunnel, og det finnes ingen HTTPS.
- `MONITORING_NETWORK` i `.env.example` brukes ikke av noen fil.
- `html/style.css` henter skrifttyper fra Google Fonts.
- `docs/` er ikke oppdatert etter de to siste endringene (rekkefølgen i `deploy.sh` og at portene er bundet til `127.0.0.1`). README er riktig.
