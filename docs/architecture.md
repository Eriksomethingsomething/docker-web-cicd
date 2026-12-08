# Arkitektur

Dette dokumentet beskriver hvordan prosjektet er bygget opp i dag. Se [README.md](../README.md) for en kortere oversikt. (test)

## 1. Oversikt

En statisk nettside (demobutikken «TRAILBOUND») kjører i en Nginx-container på en Oracle Cloud-server. GitHub Actions validerer og bygger koden. Ved push til `main` kobler GitHub Actions seg til serveren over SSH og kjører `deploy.sh`. Skriptet henter koden, bygger imaget lokalt, starter nettsiden og ruller tilbake imaget hvis helsesjekken feiler.

Prometheus, Grafana, Node Exporter og Blackbox Exporter overvåker serveren og nettsiden. Alt kjører i Docker på samme server.

## 2. Diagram

```mermaid
flowchart TD
    DEV["Utvikler"] -->|git push / pull request| REPO["GitHub-repo"]

    subgraph GHA["GitHub Actions (ubuntu-latest)"]
        BUILD["Jobb: build<br>validerer config, bygger image,<br>pusher til GHCR ved push"]
        DEPLOY["Jobb: deploy<br>bare ved push til main"]
    end

    REPO --> BUILD
    BUILD --> DEPLOY
    BUILD -->|push| GHCR["ghcr.io"]

    subgraph SERVER["Oracle Cloud-server (Ubuntu 24.04)"]
        SCRIPT["deploy.sh"]
        subgraph NET["Docker-nettverk: docker-web-cicd_default"]
            WEB["nginx-website<br>8082 → 80"]
            PROM["prometheus<br>9090"]
            GRAF["grafana<br>3000"]
            NODE["node-exporter<br>127.0.0.1:9100"]
            BB["blackbox-exporter<br>9115 (bare internt)"]
        end
    end

    DEPLOY -->|SSH, port 22| SCRIPT
    SCRIPT -->|git pull --ff-only| REPO
    SCRIPT -->|docker build + compose up| WEB
    PROM --> NODE
    PROM --> BB
    BB -->|http://website:80| WEB
    GRAF --> PROM
    ADMIN["Administrator"] -->|SSH-tunnel, port 22| SERVER
```

## 3. Server

| Egenskap | Verdi |
| :--- | :--- |
| Leverandør | Oracle Cloud Always Free |
| Region | Stockholm |
| Operativsystem | Ubuntu 24.04 |
| Minne | ca. 1 GB RAM |
| Åpne porter mot internett | Bare 22 (SSH) |
| Produksjonsmappe | `/home/ubuntu/web-projects/docker-web-cicd` |
| Deploy-skript | `/home/ubuntu/deploy.sh` (kopi av `scripts/deploy.sh`) |

Fordi bare port 22 er åpen, nås nettsiden, Grafana og Prometheus via SSH-tunnel. Se [operations.md](operations.md#2-tilgang-via-ssh-tunnel).

## 4. Nettsiden og containeren

### 4.1 Image (`Dockerfile`)
- Base: `nginx:1.31.9-alpine`.
- `html/` kopieres til `/usr/share/nginx/html/`.
- `nginx/default.conf` kopieres til `/etc/nginx/conf.d/default.conf`.
- Containeren lytter på port 80.

### 4.2 Nginx (`nginx/default.conf`)
- Serverer filer fra `/usr/share/nginx/html` med `index.html` som startside.
- Sider som ikke finnes, gir `404.html`. Selve `/404.html` er merket `internal` og kan ikke åpnes direkte.

### 4.3 Nettsidefiler (`html/`)
- `index.html`: demobutikk med produktfilter og en handlekurv som bare teller (ingen ekte kasse).
- `404.html`: egen feilside.
- `script.js`: filter, handlekurv-teller, mobilmeny og årstall i bunnteksten.
- `style.css`: utseende. Henter skrifttyper fra Google Fonts.

### 4.4 Compose for nettsiden (`compose.yaml`)
- Tjeneste `website`, container `nginx-website`.
- Image: `${IMAGE_NAME}:${IMAGE_TAG}`. `deploy.sh` setter `IMAGE_NAME=nginx-website` og `IMAGE_TAG=local` (eller `previous` ved rollback).
- Port `8082:80`.
- `restart: unless-stopped`.
- Docker-helsesjekk: `wget -q --spider 127.0.0.1/` hvert 30. sekund, 5 sekunders timeout, 3 forsøk.
- Koblet til nettverket `docker-web-cicd_default` med aliaset `website`.

## 5. Containere, nettverk og lagring

Det er to Compose-prosjekter som deler ett eksternt nettverk:

| Tjeneste | Compose-prosjekt | Container | Port på serveren | Intern port |
| :--- | :--- | :--- | :--- | :--- |
| Nettside | `docker-web-cicd` | `nginx-website` | `8082` | `80` |
| Prometheus | `monitoring` | `prometheus` | `9090` | `9090` |
| Grafana | `monitoring` | `grafana` | `3000` | `3000` |
| Node Exporter | `monitoring` | `node-exporter` | `127.0.0.1:9100` | `9100` |
| Blackbox Exporter | `monitoring` | `blackbox-exporter` | ingen | `9115` |

- **Nettverk:** `docker-web-cicd_default` er `external` i begge filene. Det må lages før oppstart. Containerne finner hverandre på navn (`prometheus`, `node-exporter`, `blackbox-exporter`, `website`).
- **Lagring:** `monitoring_prometheus_data` og `monitoring_grafana_data` er `external` volumer. Nettsiden har ingen data som må lagres.
- **Porter:** `8082`, `3000` og `9090` er bundet til alle nettverkskort. Det er brannmuren som holder dem stengt mot internett. Node Exporter er bundet til `127.0.0.1`.

## 6. CI/CD

Workflowen er `.github/workflows/ci.yml`. Den kjører ved push og pull request mot `main`, og har `contents: read` som standard.

### 6.1 Jobb `build` (`ubuntu-latest`)
1. `docker compose config -q` for `compose.yaml` og `monitoring/compose.yaml` (med et testpassord bare for valideringen).
2. `nginx -t` i `nginx:alpine` mot `nginx/default.conf`.
3. `promtool check config` i `prom/prometheus:latest` mot `monitoring/prometheus.yml`.
4. `docker build -t nginx-website:test .`
5. Bare ved push: innlogging på GHCR med `GITHUB_TOKEN`, og så bygges og pushes et image for `linux/amd64` og `linux/arm64` til `ghcr.io/<eier>/<repo>/nginx-website` med taggene `latest` og commit-SHA. Jobben har `packages: write`.

### 6.2 Jobb `deploy` (`ubuntu-latest`)
Kjører bare ved push til `main`, og bare hvis `build` gikk bra.

1. Skriver `DEPLOY_SSH_KEY` og `DEPLOY_KNOWN_HOST` fra GitHub Secrets til `~/.ssh` i runneren.
2. Kjører `ssh` mot `DEPLOY_USER@DEPLOY_HOST` med `IdentitiesOnly=yes`, `StrictHostKeyChecking=yes` og `BatchMode=yes`, uten kommando bak.

På serveren er deploy-nøkkelen låst med `restrict,command="/home/ubuntu/deploy.sh"`. Uansett hva klienten ber om, kan nøkkelen bare kjøre `deploy.sh`, og den får ikke tunnel eller videresending.

### 6.3 `deploy.sh`
Skriptet ligger i repoet som `scripts/deploy.sh`. En kopi ligger på serveren som `/home/ubuntu/deploy.sh`, og det er kopien som kjøres.

1. Går til `/home/ubuntu/web-projects/docker-web-cicd`.
2. `git pull --ff-only`. Stopper hvis det ikke går.
3. Tagger dagens `nginx-website:local` som `nginx-website:previous`.
4. `docker build -t nginx-website:local .`. Stopper hvis bygget feiler.
5. `IMAGE_TAG=local docker compose -p docker-web-cicd up -d --force-recreate`.
6. Helsesjekk: `curl` mot `http://127.0.0.1:8082/` opptil 30 ganger, 2 sekunder mellom (ca. 60 sekunder).
7. Svarer siden, skrives `Deploy OK`, og skriptet avslutter med 0.
8. Ellers skrives `Deploy failed, rolling back`. Hvis `nginx-website:previous` finnes, startes den igjen og sjekkes. Skriptet avslutter alltid med 1, så jobben i GitHub Actions blir rød.

### 6.4 Rollback
Rollback ruller bare tilbake **imaget**, ikke koden. Etter en rollback står produksjonsmappen fortsatt på den nye commiten fra `git pull`, mens den gamle containeren kjører. Neste vellykkede deploy retter dette.

## 7. Overvåking

Startes med `monitoring/compose.yaml` (prosjekt `monitoring`).

### 7.1 Prometheus (`monitoring/prometheus.yml`)
Henter data hvert 15. sekund fra tre jobber:
1. `prometheus`: `prometheus:9090`.
2. `node`: `node-exporter:9100`.
3. `website`: via Blackbox Exporter. Modulen er `http_2xx`, målet er `http://website:80`. Relabeling sender forespørselen til `blackbox-exporter:9115` og beholder måladressen som `instance`.

Blackbox Exporter bruker sitt standardoppsett. Ingen egen konfigurasjonsfil er montert.

### 7.2 Grafana
- Admin-bruker `admin`. Passordet kommer fra `GRAFANA_PASSWORD` i `monitoring/.env`. Uten det stopper Compose.
- Datakilde (`provisioning/datasources/prometheus.yml`): Prometheus på `http://prometheus:9090`, uid `prometheus`, standard datakilde.
- Dashboard (`provisioning/dashboards/dashboard.yml`): laster JSON-filer fra `/var/lib/grafana/dashboards` til mappen «Project Monitoring».
- `dashboards/project-dashboard.json` («DevOps Monitoring Dashboard») viser status for målene, CPU, minne, disk og om nettsiden svarer.

### 7.3 Node Exporter
Kjører med `pid: host`, `/` montert som `/host` (skrivebeskyttet) og `--path.rootfs=/host`. Da kan den lese metrikker fra selve serveren.

## 8. Helsesjekker

| Nivå | Hvor | Hva |
| :--- | :--- | :--- |
| Docker | `compose.yaml` | `wget` mot nettsiden inne i containeren hvert 30. sekund |
| Deploy | `deploy.sh` | `curl` mot `127.0.0.1:8082` etter hver deploy, styrer rollback |
| Manuell | `scripts/health-check.sh` | 13 sjekker av containere, tjenester, mål og metrikker |

`health-check.sh` sjekker:
1. At `nginx-website`, `prometheus`, `grafana`, `node-exporter` og `blackbox-exporter` kjører (5 sjekker).
2. At nettsiden svarer på `http://localhost:8082`.
3. At Prometheus svarer på `/-/healthy`.
4. At Grafana svarer på `/api/health`.
5. At jobbene `prometheus`, `node` og `website` er `up` (bruker Python 3).
6. At `probe_success{job="website"}` er 1.
7. At Node Exporter gir CPU-, minne- og diskmetrikker (3 sjekker).

Skriptet avslutter med 0 når alt er OK, ellers 1.

## 9. Sikkerhet

- Bare port 22 er åpen mot internett.
- Deploy-nøkkelen kan bare kjøre `deploy.sh` (`restrict,command=...`).
- GitHub Actions sjekker vertsnøkkelen mot `DEPLOY_KNOWN_HOST` (`StrictHostKeyChecking=yes`).
- Hemmeligheter ligger i GitHub Secrets (`DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOST`, `DEPLOY_HOST`, `DEPLOY_USER`) og i `monitoring/.env` på serveren. `.env` og `monitoring/.env` står i `.gitignore`, og `.env` står i `.dockerignore`.
- Node Exporter er bundet til `127.0.0.1`. Blackbox Exporter har ingen port ut.

## 10. Kjente begrensninger

- GHCR-imaget brukes ikke ved deploy. Serveren bygger sitt eget image.
- Standard image-navn i `compose.yaml` (`ghcr.io/erikandersen/...`) stemmer ikke med det CI pusher til. Det virker bare fordi `deploy.sh` setter `IMAGE_NAME` og `IMAGE_TAG`.
- Rollback gjelder bare imaget, ikke koden.
- Første deploy har ingen rollback, fordi `nginx-website:previous` ikke finnes ennå.
- `deploy.sh` oppdaterer ikke overvåkingen.
- Endringer i `scripts/deploy.sh` gjelder ikke før kopien på serveren er oppdatert.
- Prometheus, Grafana og exporterne bruker `latest`. CI sjekker Nginx med `nginx:alpine` i stedet for `1.31.9-alpine`.
- `MONITORING_NETWORK` i `monitoring/.env.example` brukes ikke av noen fil.

## 11. Sammendrag

| Område | Løsning |
| :--- | :--- |
| Server | Oracle Cloud Always Free, Stockholm, Ubuntu 24.04, ca. 1 GB RAM |
| Webserver | Nginx `1.31.9-alpine`, port `8082:80` |
| CI | GitHub Actions, `ubuntu-latest`, validering + bygg + GHCR |
| CD | GitHub Actions over SSH, låst nøkkel, `deploy.sh` på serveren |
| Deploy | Lokalt bygg, `--force-recreate`, helsesjekk, rollback av imaget |
| Overvåking | Prometheus, Grafana, Node Exporter, Blackbox Exporter |
| Nettverk | Eksternt Docker-nettverk `docker-web-cicd_default` |
| Tilgang | Bare SSH (port 22), tjenester via SSH-tunnel |
