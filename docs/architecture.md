# Arkitektur

Dette dokumentet beskriver hvordan prosjektet er bygget opp i dag. Se [README.md](../README.md) for en kortere oversikt.

## 1. Oversikt

En statisk nettside (demobutikken «TRAILBOUND») kjører i en Nginx-container på en Oracle Cloud-server. GitHub Actions leter etter hemmeligheter, sjekker oppsett og image for sikkerhetsfeil, og validerer og bygger koden. Ved push til `main` kobler GitHub Actions seg til serveren over SSH og kjører `deploy.sh`. Skriptet henter koden, bygger imaget lokalt, starter nettsiden og ruller tilbake imaget hvis helsesjekken feiler.

Prometheus, Grafana, Node Exporter og Blackbox Exporter overvåker serveren og nettsiden. Alt kjører i Docker på samme server.

Prosjektet er DevSecOps: sikkerhet er en del av hvert steg, ikke noe som sjekkes etterpå.

| Steg | Sikkerhet |
| :--- | :--- |
| Commit | Gitleaks via pre-commit (lokalt) |
| CI | Gitleaks på hele historikken, Trivy på oppsett og image |
| Image | Fast versjon, `apk upgrade`, Nginx kjører uten root |
| Deploy | Låst deploy-nøkkel, vertsnøkkel sjekkes, én deploy om gangen |
| Drift | Porter bare på `127.0.0.1`, minnegrense på alle containere |

## 2. Diagram

```mermaid
flowchart TD
    DEV["Utvikler"] -->|git push / pull request| REPO["GitHub-repo"]

    subgraph ADMINPC["ansible-oracle: kjøres fra Mac eller Windows"]
        TF["Terraform<br>lager bare testserveren"]
        ANS["Ansible<br>sikkerhet, Docker, apper"]
    end

    TEST["Testserver i Oracle<br>slettes etter test"]

    subgraph GHA["GitHub Actions (ubuntu-latest)"]
        LEAKS["Jobb: hemmeligheter<br>Gitleaks i hele historikken"]
        BUILD["Jobb: build<br>Trivy (oppsett), validerer config,<br>bygger image, Trivy (image),<br>pusher til GHCR ved push"]
        DEPLOY["Jobb: deploy<br>bare ved push til main,<br>én om gangen"]
    end

    REPO --> LEAKS
    LEAKS --> BUILD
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

    TF -->|lager| TEST
    ANS -->|tester site.yml| TEST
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

Den ekte serveren er ikke laget med Terraform. Terraform i ansible-oracle lager bare en testserver, der `site.yml` prøves fra tom maskin før serveren slettes igjen.

## 3. Server

| Egenskap | Verdi |
| :--- | :--- |
| Leverandør | Oracle Cloud Always Free |
| Region | Stockholm |
| Operativsystem | Ubuntu 24.04 |
| Arkitektur | x86_64 (AMD) |
| Minne | ca. 1 GB RAM |
| Åpne porter mot internett | Bare 22 (SSH) |
| Produksjonsmappe | `/home/ubuntu/web-projects/docker-web-cicd` |
| Deploy-skript | `/home/ubuntu/deploy.sh` (kopi av `scripts/deploy.sh`) |

Fordi bare port 22 er åpen, nås nettsiden, Grafana og Prometheus via SSH-tunnel. Se [operations.md](operations.md#2-tilgang-via-ssh-tunnel).

Serveren lages og settes opp av [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle).

## 4. Nettsiden og containeren

### 4.1 Image (`Dockerfile`)
- Base: `nginx:1.31.9-alpine`.
- `apk upgrade --no-cache` oppdaterer pakkene i imaget når det bygges.
- Linjen `user` fjernes fra `nginx.conf`, PID-fila flyttes til `/tmp/nginx.pid`, og `/var/cache/nginx` eies av `nginx`. Da kan Nginx kjøre uten root.
- `html/` kopieres til `/usr/share/nginx/html/`.
- `nginx/default.conf` kopieres til `/etc/nginx/conf.d/default.conf`.
- `USER nginx`: containeren kjører som brukeren `nginx`, ikke root.
- Containeren lytter på port 80.

### 4.2 Nginx (`nginx/default.conf`)
- Serverer filer fra `/usr/share/nginx/html` med `index.html` som startside.
- `server_tokens off`: Nginx viser ikke versjonsnummeret sitt.
- Sikkerhetsheaders på alle svar (`always`):
  - `X-Content-Type-Options: nosniff`
  - `X-Frame-Options: SAMEORIGIN`
  - `Referrer-Policy: strict-origin-when-cross-origin`
  - `Permissions-Policy: camera=(), microphone=(), geolocation=()`
- Sider som ikke finnes, gir `404.html`. Selve `/404.html` er merket `internal` og kan ikke åpnes direkte.

### 4.3 Nettsidefiler (`html/`)
- `index.html`: demobutikk med produktfilter og en handlekurv som bare teller (ingen ekte kasse).
- `404.html`: egen feilside.
- `script.js`: filter, handlekurv-teller, mobilmeny og årstall i bunnteksten.
- `style.css`: utseende. Henter skrifttyper fra Google Fonts.

### 4.4 Compose for nettsiden (`compose.yaml`)
- Tjeneste `website`, container `nginx-website`.
- Image: `${IMAGE_NAME}:${IMAGE_TAG}`. `deploy.sh` setter `IMAGE_NAME=nginx-website` og `IMAGE_TAG=local` (eller `previous` ved rollback).
- Port `127.0.0.1:8082:80`.
- `mem_limit: 64m`.
- `restart: unless-stopped`.
- Docker-helsesjekk: `wget -q --spider 127.0.0.1/` hvert 30. sekund, 5 sekunders timeout, 3 forsøk.
- Koblet til nettverket `docker-web-cicd_default` med aliaset `website`.

## 5. Containere, nettverk og lagring

Det er to Compose-prosjekter som deler ett eksternt nettverk:

| Tjeneste | Compose-prosjekt | Container | Image | Port på serveren | Intern port | Minnegrense |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Nettside | `docker-web-cicd` | `nginx-website` | bygges lokalt | `127.0.0.1:8082` | `80` | 64 MB |
| Prometheus | `monitoring` | `prometheus` | `prom/prometheus:v3.16.0` | `127.0.0.1:9090` | `9090` | 256 MB |
| Grafana | `monitoring` | `grafana` | `grafana/grafana:13.3.2` | `127.0.0.1:3000` | `3000` | 384 MB |
| Node Exporter | `monitoring` | `node-exporter` | `prom/node-exporter:v1.13.1` | `127.0.0.1:9100` | `9100` | 64 MB |
| Blackbox Exporter | `monitoring` | `blackbox-exporter` | `prom/blackbox-exporter:v0.29.1` | ingen | `9115` | 64 MB |

- **Nettverk:** `docker-web-cicd_default` er `external` i begge filene. Det må lages før oppstart. Containerne finner hverandre på navn (`prometheus`, `node-exporter`, `blackbox-exporter`, `website`).
- **Lagring:** `monitoring_prometheus_data` og `monitoring_grafana_data` er `external` volumer. Nettsiden har ingen data som må lagres.
- **Porter:** alle publiserte porter er bundet til `127.0.0.1`. Det er viktig fordi porter som Docker publiserer, går utenom brannmurens `INPUT`-regler. Blackbox Exporter har ingen port ut.
- **Minne:** grensene er til sammen 832 MB. Serveren har ca. 1 GB RAM, og `docker build` ved deploy trenger også plass.

## 6. CI/CD

Workflowen er `.github/workflows/ci.yml`. Den kjører ved push og pull request mot `main`, og har `contents: read` som standard. Jobbene kjører i rekkefølge: `hemmeligheter` → `build` → `deploy`.

### 6.1 Jobb `hemmeligheter` (`ubuntu-latest`)
1. `actions/checkout@v4` med `fetch-depth: 0`, så hele historikken er med.
2. `ghcr.io/gitleaks/gitleaks:v8.30.1 git /repo --redact --verbose`. Funn skrives ut sladdet, og jobben feiler.

Hele historikken sjekkes fordi en hemmelighet som er slettet i en senere commit, fortsatt ligger i Git.

Samme Gitleaks-versjon kan kjøres lokalt før hver commit via `.pre-commit-config.yaml` (krever `pre-commit install`).

### 6.2 Jobb `build` (`ubuntu-latest`)
Kjører bare hvis `hemmeligheter` gikk bra. Har `packages: write`.

1. `trivy config` (`ghcr.io/aquasecurity/trivy:0.77.0`) på hele repoet. Feiler ved `HIGH` eller `CRITICAL`.
2. `docker compose config -q` for `compose.yaml` og `monitoring/compose.yaml` (med et testpassord bare for valideringen).
3. `nginx -t` i `nginx:1.31.9-alpine` mot `nginx/default.conf`.
4. `promtool check config` i `prom/prometheus:v3.16.0` mot `monitoring/prometheus.yml`.
5. `docker build -t nginx-website:test .`
6. `trivy image` på `nginx-website:test` (lagret med `docker save`). Feiler ved `HIGH` eller `CRITICAL` som har en rettelse (`--ignore-unfixed`).
7. Bare ved push: innlogging på GHCR med `GITHUB_TOKEN`, og så bygges og pushes et image for `linux/amd64` og `linux/arm64` til `ghcr.io/<eier>/<repo>/nginx-website` med taggene `latest` og commit-SHA.

### 6.3 Jobb `deploy` (`ubuntu-latest`)
Kjører bare ved push til `main`, og bare hvis `build` gikk bra.

- `concurrency: deploy-produksjon` med `cancel-in-progress: false`. Bare én deploy kjører om gangen, og en ny venter til den forrige er ferdig.

1. Skriver `DEPLOY_SSH_KEY` og `DEPLOY_KNOWN_HOST` fra GitHub Secrets til `~/.ssh` i runneren.
2. Kjører `ssh` mot `DEPLOY_USER@DEPLOY_HOST` med `IdentitiesOnly=yes`, `StrictHostKeyChecking=yes` og `BatchMode=yes`, uten kommando bak.

På serveren er deploy-nøkkelen låst med `restrict,command="/home/ubuntu/deploy.sh"`. Uansett hva klienten ber om, kan nøkkelen bare kjøre `deploy.sh`, og den får ikke tunnel eller videresending.

### 6.4 `deploy.sh`
Skriptet ligger i repoet som `scripts/deploy.sh`. En kopi ligger på serveren som `/home/ubuntu/deploy.sh`, og det er kopien som kjøres. Kopien legges på plass av `playbooks/apper/deploy.yml` i ansible-oracle.

1. Går til `/home/ubuntu/web-projects/docker-web-cicd`.
2. `git pull --ff-only`. Stopper hvis det ikke går.
3. `docker build -t nginx-website:local .`. Stopper hvis bygget feiler.
4. `IMAGE_TAG=local docker compose -p docker-web-cicd up -d --force-recreate`.
5. Helsesjekk: `curl` mot `http://127.0.0.1:8082/` opptil 30 ganger, 2 sekunder mellom (ca. 60 sekunder).
6. Svarer siden, tagges `nginx-website:local` som `nginx-website:previous`, `Deploy OK` skrives, og skriptet avslutter med 0. Bare en versjon som har bestått sjekken, blir reserve.
7. Ellers skrives `Deploy failed, rolling back`. Hvis `nginx-website:previous` finnes, startes den igjen og sjekkes. Skriptet avslutter alltid med 1, så jobben i GitHub Actions blir rød.

### 6.5 Rollback
Rollback ruller bare tilbake **imaget**, ikke koden. Etter en rollback står produksjonsmappen fortsatt på den nye commiten fra `git pull`, mens den gamle containeren kjører. Neste vellykkede deploy retter dette.

## 7. Overvåking

Startes med `monitoring/compose.yaml` (prosjekt `monitoring`).

### 7.1 Prometheus (`monitoring/prometheus.yml`)
Henter data hvert 15. sekund fra tre jobber:
1. `prometheus`: `prometheus:9090`.
2. `node`: `node-exporter:9100`.
3. `website`: via Blackbox Exporter. Modulen er `http_2xx`, målet er `http://website:80`. Relabeling sender forespørselen til `blackbox-exporter:9115` og beholder måladressen som `instance`.

Data beholdes i 30 dager, men aldri mer enn 1 GB (`storage.tsdb.retention`).

Blackbox Exporter bruker sitt standardoppsett. Ingen egen konfigurasjonsfil er montert.

### 7.2 Grafana
- Admin-bruker `admin`. Passordet kommer fra `GRAFANA_PASSWORD` i `monitoring/.env`. Uten det stopper Compose.
- Datakilde (`provisioning/datasources/prometheus.yml`): Prometheus på `http://prometheus:9090`, uid `prometheus`, standard datakilde.
- Dashboard (`provisioning/dashboards/dashboard.yml`): laster JSON-filer fra `/var/lib/grafana/dashboards` til mappen «Project Monitoring».
- `dashboards/project-dashboard.json` («DevOps Monitoring Dashboard») viser status for målene, CPU, minne, disk og om nettsiden svarer.
- Provisioning og dashboards er montert skrivebeskyttet (`:ro`).

### 7.3 Node Exporter
Kjører med `pid: host`, `/` montert som `/host` (skrivebeskyttet) og `--path.rootfs=/host`. Da kan den lese metrikker fra selve serveren.

### 7.4 Varsling (Oppetidsvakt)
Varsling gjøres ikke i dette repoet, men av [Oppetidsvakt](https://github.com/Eriksomethingsomething/oppetidsvakt). Det er en Python-tjeneste under systemd som sjekker `http://localhost:8082` hvert 10. sekund og varsler med ntfy og e-post når nettsiden går ned eller kommer opp igjen. Den settes opp av ansible-oracle.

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

**Kode og pipeline**
- Gitleaks sjekker hele Git-historikken ved hver push og pull request, og kan kjøres lokalt før hver commit.
- Trivy sjekker oppsettfilene og det ferdige imaget. `HIGH` og `CRITICAL` stopper pipelinen.
- Images fra andre har fast versjon, også de CI bruker.
- Workflowen har `contents: read`. Bare `build` får `packages: write`.

**Container**
- Nginx kjører som `nginx`, ikke root.
- Pakkene oppdateres når imaget bygges (`apk upgrade`).
- Sikkerhetsheaders og `server_tokens off` i Nginx.
- Minnegrense på alle containere.

**Server og deploy**
- Bare port 22 er åpen mot internett.
- Selve serveren sikres med Ansible i [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle): ingen root-innlogging, ingen passord over SSH, brannmur og automatiske sikkerhetsoppdateringer.
- Alle publiserte porter er bundet til `127.0.0.1`. Blackbox Exporter har ingen port ut.
- Deploy-nøkkelen kan bare kjøre `deploy.sh` (`restrict,command=...`). Full admin-tilgang til serveren ligger ikke i GitHub.
- GitHub Actions sjekker vertsnøkkelen mot `DEPLOY_KNOWN_HOST` (`StrictHostKeyChecking=yes`).
- Bare én deploy om gangen (`concurrency`).
- Hemmeligheter ligger i GitHub Secrets (`DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOST`, `DEPLOY_HOST`, `DEPLOY_USER`) og i `monitoring/.env` på serveren. `.env` og `monitoring/.env` står i `.gitignore`, og `.env` står i `.dockerignore`.

## 10. Kjente begrensninger

- GHCR-imaget brukes ikke ved deploy. Serveren bygger sitt eget image. Serveren er x86, så `arm64`-bygget brukes ikke i det hele tatt.
- Trivy skanner imaget som bygges i CI, ikke det serveren bygger senere. Pakkene kan være ulike.
- Skanningen av imaget stopper bare på `HIGH` og `CRITICAL` med rettelse (`--ignore-unfixed`). Sjekken av oppsettet stopper på alle `HIGH` og `CRITICAL`.
- Standard image-navn i `compose.yaml` (`ghcr.io/erikandersen/...`) stemmer ikke med det CI pusher til. Det virker bare fordi `deploy.sh` setter `IMAGE_NAME` og `IMAGE_TAG`.
- Rollback gjelder bare imaget, ikke koden.
- Første deploy har ingen rollback, fordi `nginx-website:previous` ikke finnes ennå.
- `deploy.sh` oppdaterer ikke overvåkingen. Endringer i `monitoring/` må startes på nytt for hånd.
- Deploy-sjekken ser bare på nettsiden. `health-check.sh` kjøres ikke automatisk.
- Endringer i `scripts/deploy.sh` gjelder ikke før kopien på serveren er oppdatert med `deploy.yml` i ansible-oracle.
- Pre-commit virker bare der den er installert. Gitleaks lokalt krever `pre-commit install` på hver maskin. CI sjekker uansett.
- Nettsiden er ikke offentlig. Den nås bare via SSH-tunnel, og det finnes ingen HTTPS.
- `MONITORING_NETWORK` i `monitoring/.env.example` brukes ikke av noen fil.
- `html/style.css` henter skrifttyper fra Google Fonts.

## 11. Mappestruktur

```text
docker-web-cicd/
├── .github/workflows/ci.yml   # CI/CD: Gitleaks, Trivy, validering, bygg, GHCR, deploy over SSH
├── .pre-commit-config.yaml    # Gitleaks før hver commit (lokalt)
├── compose.yaml               # Nettsiden (container nginx-website)
├── Dockerfile                 # Nginx-image som kjører som brukeren nginx, ikke root
├── nginx/default.conf         # Nginx-oppsett med sikkerhetsheaders og egen 404-side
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
├── docs/                      # architecture.md og operations.md
├── CLAUDE.md, GEMINI.md       # Instruksjoner til AI-assistenter
└── README.md, README.en.md
```

Skriptene er skrevet i Bash. `health-check.sh` bruker også Python 3.

## 12. Sammendrag

| Område | Løsning |
| :--- | :--- |
| Server | Oracle Cloud Always Free, Stockholm, Ubuntu 24.04, x86_64, ca. 1 GB RAM |
| Webserver | Nginx `1.31.9-alpine` uten root, `127.0.0.1:8082:80` |
| Sikkerhet i CI | Gitleaks (hemmeligheter), Trivy (oppsett og image) |
| CI | GitHub Actions, `ubuntu-latest`, validering + bygg + GHCR |
| CD | GitHub Actions over SSH, låst nøkkel, `deploy.sh` på serveren, én om gangen |
| Deploy | Lokalt bygg, `--force-recreate`, helsesjekk, rollback av imaget |
| Overvåking | Prometheus, Grafana, Node Exporter, Blackbox Exporter, med faste versjoner og minnegrenser |
| Nettverk | Eksternt Docker-nettverk `docker-web-cicd_default` |
| Tilgang | Bare SSH (port 22), tjenester via SSH-tunnel |
