# Drift, vedlikehold og feilsøking

Dette er en håndbok for dagens oppsett. Se [architecture.md](architecture.md) for hvordan alt henger sammen.

**To regler først:**
- Endringer gjøres i en lokal kopi og går til serveren via Git og GitHub Actions. Produksjonsmappen på serveren (`/home/ubuntu/web-projects/docker-web-cicd`) skal **aldri** redigeres for hånd. Lokale endringer der får `git pull --ff-only` i `deploy.sh` til å feile.
- Ikke skriv ut innholdet i `monitoring/.env`, nøkler eller andre hemmeligheter.

De fleste kommandoene her leser bare. Kommandoer som endrer noe, er merket **(endrer)**.

## 1. Oversikt

| Hva | Hvor |
| :--- | :--- |
| Server | Oracle Cloud Always Free, Stockholm, Ubuntu 24.04, ca. 1 GB RAM |
| Produksjonsmappe | `/home/ubuntu/web-projects/docker-web-cicd` |
| Deploy-skript | `/home/ubuntu/deploy.sh` (kopi av `scripts/deploy.sh`) |
| Compose-prosjekt nettside | `docker-web-cicd` (`compose.yaml`) |
| Compose-prosjekt overvåking | `monitoring` (`monitoring/compose.yaml`) |
| Containere | `nginx-website`, `prometheus`, `grafana`, `node-exporter`, `blackbox-exporter` |
| Nettverk | `docker-web-cicd_default` |
| Volumer | `monitoring_prometheus_data`, `monitoring_grafana_data` |

## 2. Tilgang via SSH-tunnel

Bare port 22 er åpen. Lag en tunnel fra din egen maskin:

```bash
ssh -L 8082:localhost:8082 -L 3000:localhost:3000 -L 9090:localhost:9090 <bruker>@<server-IP>
```

| Tjeneste | Adresse på din maskin |
| :--- | :--- |
| Nettside | http://localhost:8082 |
| Grafana | http://localhost:3000 (bruker `admin`, passord fra `GRAFANA_PASSWORD`) |
| Prometheus | http://localhost:9090 (mål: http://localhost:9090/targets) |
| Node Exporter | Legg til `-L 9100:localhost:9100`, åpne http://localhost:9100/metrics |
| Blackbox Exporter | Ingen port ut. Bare tilgjengelig inne i Docker-nettverket |

Alle publiserte porter er bundet til `127.0.0.1`, så de svarer bare på selve serveren. SSH-tunnelen er eneste vei inn.

Bruk din vanlige SSH-nøkkel. Deploy-nøkkelen kan ikke brukes til tunnel, fordi den er låst med `restrict,command="/home/ubuntu/deploy.sh"`.

## 3. Deploy

### 3.1 Vanlig deploy
1. Gjør endringen i en branch i din lokale kopi.
2. Åpne en pull request mot `main`. Jobben `hemmeligheter` kjører Gitleaks, og `build` kjører Trivy, validerer og bygger. Feiler en av dem, se [6.9](#69-ci-stopper-på-gitleaks) og [6.10](#610-ci-stopper-på-trivy).
3. Merge til `main`. Jobben `deploy` kobler til serveren og kjører `deploy.sh`. Kommer det en ny push mens en deploy kjører, venter den nye til den første er ferdig.
4. Se loggen i GitHub Actions:
   - `Deploy OK`: ferdig.
   - `Deploy failed, rolling back` og `Rolled back`: den nye versjonen feilet, og det gamle imaget kjører igjen.
   - `Deploy failed, rolling back` uten `Rolled back`: rollback var ikke mulig eller feilet også. Se [6.2](#62-deploy-feiler-og-ruller-tilbake).

### 3.2 Kjøre deploy på nytt
Bruk **Re-run jobs** på workflow-kjøringen i GitHub Actions. Da kjøres nøyaktig samme vei som vanlig.

### 3.3 Etter en rollback
Rollback ruller bare tilbake imaget, ikke koden. Produksjonsmappen står da på den nye commiten, mens den gamle containeren kjører. Rett feilen lokalt og push en ny commit. Neste vellykkede deploy bygger fra riktig kode.

### 3.4 Endringer i overvåkingen
`deploy.sh` starter bare nettsiden på nytt. Endrer du noe i `monitoring/`, kommer filene til serveren ved neste deploy, men overvåkingen må startes på nytt for hånd i produksjonsmappen **(endrer)**:

```bash
cd ~/web-projects/docker-web-cicd
docker compose -p monitoring -f monitoring/compose.yaml up -d
```

`up -d` lager bare de containerne som har endret oppsett på nytt. Data i volumene beholdes.

### 3.5 Endringer i `deploy.sh`
Serveren kjører kopien `/home/ubuntu/deploy.sh`, ikke `scripts/deploy.sh`. Sjekk om de er like:

```bash
diff ~/web-projects/docker-web-cicd/scripts/deploy.sh ~/deploy.sh && echo "Like"
```

Er de ulike, må kopien oppdateres ved å kjøre `playbooks/apper/deploy.yml` i ansible-oracle.

## 4. Daglig sjekk

### 4.1 Helsesjekk
```bash
cd ~/web-projects/docker-web-cicd
./scripts/health-check.sh
```
Gjør 13 sjekker og avslutter med 0 hvis alt er OK, ellers 1. Krever `curl` og `python3` på serveren.

### 4.2 Samlet diagnose
```bash
~/web-projects/docker-web-cicd/scripts/diagnose.sh
```
Viser dato, OS, minne og swap, disk, containere, ressursbruk, lyttende porter, svar fra nettsiden, `nginx -t`, Nginx-logg, Prometheus-mål, feil i Grafana- og Prometheus-loggene, git-status, systemfeil og antall ventende oppdateringer. Skriptet endrer ingenting.

### 4.3 Enkeltkommandoer
```bash
docker ps                                   # containere som kjører
docker ps -a                                # alle containere, også stoppede
docker stats --no-stream                    # CPU og minne per container
docker logs --tail 50 nginx-website         # siste linjer fra en container
docker inspect -f '{{.State.Health.Status}}' nginx-website   # Docker-helsesjekken
free -h                                     # minne og swap
df -h /                                     # disk
docker system df                            # hvor mye plass Docker bruker
docker images nginx-website                 # taggene local og previous
```

## 5. Vedlikehold

### 5.1 Minne
Serveren har ca. 1 GB RAM. Fem containere pluss `docker build` ved deploy kan bli trangt. Hver container har en minnegrense (`mem_limit`), til sammen 832 MB. Følg med:
```bash
free -h
docker stats --no-stream   # kolonnen LIMIT viser grensen
```
Bruker en container mer enn grensen, stopper Linux prosessen i den containeren. De andre containerne berøres ikke. Se etter `OOMKilled`:
```bash
docker inspect -f '{{.Name}} {{.State.OOMKilled}}' nginx-website prometheus grafana node-exporter blackbox-exporter
```
Ikke installer tunge verktøy på serveren.

### 5.2 Disk
Hver deploy lager et nytt image. Det gamle mister taggen og blir liggende. Se hvor mye plass som brukes:
```bash
docker system df
docker images
```
Fjerner du noe, må du ikke slette `nginx-website:local` eller `nginx-website:previous`. Da forsvinner rollback-muligheten.

### 5.3 Oppdateringer
Se hvor mange pakker som venter:
```bash
apt list --upgradable 2>/dev/null | wc -l
```
Selve oppgraderingen bør planlegges, fordi den kan kreve omstart av serveren.

### 5.4 Sikkerhetskopi av overvåkingsdata
Prometheus- og Grafana-data ligger i volumene. Denne kommandoen leser volumet skrivebeskyttet (`:ro`) og lager en arkivfil i `~/backups` **(endrer: skriver en fil)**:

```bash
mkdir -p ~/backups
docker run --rm -v monitoring_grafana_data:/volume:ro -v ~/backups:/backup \
  alpine tar czf /backup/grafana-data-$(date +%F).tar.gz -C /volume .
```

Bytt `monitoring_grafana_data` med `monitoring_prometheus_data` for Prometheus. Sjekk først med `df -h /` at det er nok plass. Koden og oppsettet er allerede sikret i GitHub.

## 6. Feilsøking

Start alltid med `./scripts/diagnose.sh` og `./scripts/health-check.sh`.

### 6.1 Deploy-jobben kommer ikke inn på serveren
**Tegn:** steget «Deploy to Oracle server» feiler med en SSH-feil.

**Sjekk:**
1. At GitHub Secrets `DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOST`, `DEPLOY_HOST` og `DEPLOY_USER` finnes (Settings → Secrets and variables → Actions). Verdiene kan ikke leses der, bare erstattes.
2. `Host key verification failed`: vertsnøkkelen på serveren stemmer ikke med `DEPLOY_KNOWN_HOST`. Ikke slå av `StrictHostKeyChecking`. Finn ut hvorfor nøkkelen er endret.
3. At du selv kommer inn med SSH. Gjør du ikke det, ligger feilen på serveren eller i nettverket, ikke i workflowen.

### 6.2 Deploy feiler og ruller tilbake
**Tegn:** `Deploy failed, rolling back` i loggen.

**Sjekk på serveren:**
```bash
docker logs --tail 50 nginx-website
docker exec nginx-website nginx -t
curl -sI http://localhost:8082 | head -5
```

**Lokalt, før ny push** (samme sjekk som CI):
```bash
docker run --rm -v "$PWD/nginx/default.conf:/etc/nginx/conf.d/default.conf:ro" nginx:1.31.9-alpine nginx -t
```

Rett feilen, commit og push på nytt. Se også [3.3](#33-etter-en-rollback).

### 6.3 `git pull --ff-only` feiler
**Tegn:** deploy stopper før bygget. Det skrives ikke ut `Deploy failed`, fordi skriptet avslutter rett etter `git pull`.

**Årsak:** produksjonsmappen har lokale endringer eller en historikk som ikke følger `origin/main`.

**Sjekk:**
```bash
cd ~/web-projects/docker-web-cicd
git status -sb
git log --oneline -5
```
Ikke rydd med `git reset --hard` eller lignende uten å vite hva som går tapt. Finn ut hvorfor mappen ble endret. Den skal aldri redigeres for hånd.

### 6.4 `docker build` feiler på serveren
**Tegn:** deploy stopper ved bygget.

**Sjekk:**
```bash
free -h
df -h /
```
Lite minne eller full disk er de vanligste årsakene på en liten server. Prøv også `docker build` lokalt for å se om feilen ligger i koden.

### 6.5 Grafana starter ikke
**Tegn:** `docker compose` stopper med `GRAFANA_PASSWORD must be set`.

**Sjekk** om variabelen finnes, uten å vise passordet:
```bash
grep -c '^GRAFANA_PASSWORD=.' ~/web-projects/docker-web-cicd/monitoring/.env
```
`1` betyr at den er satt. `0` eller en feilmelding betyr at den mangler. `monitoring/.env.example` viser hvilke variabler som trengs.

### 6.6 Prometheus-mål er nede
**Tegn:** `health-check.sh` sier `One or more Prometheus targets are missing or DOWN`.

**Sjekk:**
```bash
curl -s http://localhost:9090/api/v1/targets | grep -o '"health":"[a-z]*"' | sort | uniq -c
docker network inspect docker-web-cicd_default --format '{{range .Containers}}{{.Name}} {{end}}'
```
Alle fem containerne skal være på nettverket. Mangler `nginx-website`, er nettsiden startet uten riktig nettverk, og `website`-målet blir nede. Siden http://localhost:9090/targets (via tunnel) viser feilmeldingen for hvert mål.

### 6.7 Grafana viser ingen data
**Sjekk:**
```bash
curl -fsS http://localhost:9090/-/healthy
docker logs --tail 200 grafana 2>&1 | grep -i -E "error|fail" | tail -10
```
Datakilden skal peke til `http://prometheus:9090` (`monitoring/grafana/provisioning/datasources/prometheus.yml`). Rett etter oppstart kan grafene være tomme til Prometheus har samlet noen målinger.

### 6.8 SSH-tunnelen virker ikke
- **Porten er opptatt lokalt:** bruk en annen lokal port, for eksempel `-L 18082:localhost:8082`, og åpne http://localhost:18082.
- **Siden svarer ikke:** sjekk på serveren at tjenesten svarer lokalt, for eksempel `curl -sI http://localhost:8082`.
- **Du brukte deploy-nøkkelen:** den kan ikke lage tunnel. Bruk din vanlige nøkkel.

### 6.9 CI stopper på Gitleaks
**Tegn:** jobben `hemmeligheter` er rød. Ingenting bygges eller deployes.

**Sjekk:** loggen viser fil, commit og regel. Selve verdien er sladdet (`--redact`).

- **Ekte hemmelighet:** regn den som lekket, og bytt den der den hører hjemme (nytt passord, ny nøkkel). Å slette den i en ny commit er ikke nok, fordi den ligger i historikken.
- **Ikke en hemmelighet** (for eksempel en testverdi): sjekk nøye før du gjør noe annet. Ikke slå av sjekken.

Kjør samme sjekk lokalt fra rotmappen i repoet:
```bash
docker run --rm -v "$PWD:/repo" ghcr.io/gitleaks/gitleaks:v8.30.1 git /repo --redact --verbose
```

### 6.10 CI stopper på Trivy
**Tegn:** steget «Let etter usikkert oppsett med Trivy» eller «Let etter sårbarheter med Trivy» feiler i `build`.

- **Oppsett:** loggen viser filen, linjen og hva som er usikkert. Rett oppsettet.
- **Image:** loggen viser pakken, sårbarheten og versjonen som retter den. Det kan holde å bygge på nytt (`apk upgrade` henter nyere pakker), eller å gå over til en nyere Nginx-versjon i `Dockerfile` og i `ci.yml`.

Kjør samme sjekk av oppsettet lokalt fra rotmappen i repoet:
```bash
docker run --rm -v "$PWD:/repo:ro" ghcr.io/aquasecurity/trivy:0.77.0 config --severity HIGH,CRITICAL /repo
```

Husk at grønn Trivy ikke betyr at alt er trygt. Den finner bare det den har regler for.

## 7. Kjøre lokalt

Slik starter du alt på din egen maskin, for eksempel for å teste en endring. Krever Docker og Docker Compose. Kommandoene kjøres fra rotmappen i repoet.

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

**6. Slå på Gitleaks før hver commit** (én gang per maskin):

```bash
pre-commit install
```
