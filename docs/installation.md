# Installation Guide – Installasjon og konfigurasjon

## 1. Introduksjon

Dette dokumentet beskriver hvordan prosjektet installeres og konfigureres.

Målet er å vise hvordan man setter opp miljøet, installerer nødvendige verktøy og starter nettsiden med Docker og Docker Compose.

## 2. Forutsetninger

Før installasjonen starter, trenger man:

- VMware Workstation eller tilsvarende virtualiseringsprogram.
- En virtuell maskin med Ubuntu Linux.
- Internettforbindelse.
- GitHub-konto.
- Tilgang til prosjektets GitHub-repository.

## 3. Opprette Ubuntu-server

1. Opprett en virtuell maskin i VMware.
2. Installer Ubuntu Linux.
3. Start Ubuntu og logg inn.
4. Kontroller nettverkstilkoblingen.
5. Finn IP-adressen med:

```bash
ip -4 addr show
```

## 4. Installere nødvendige verktøy

Installer Git:

```bash
sudo apt update
sudo apt install git -y
```

Installer Docker og Docker Compose etter prosjektets installasjonsoppsett.

Kontroller installasjonen:

```bash
docker --version
docker compose version
git --version
```

## 5. Hente prosjektet fra GitHub

Klon repositoryet:

```bash
git clone <GITHUB-REPOSITORY-URL>
```

Gå inn i prosjektmappen:

```bash
cd docker-web-cicd
```

## 6. Konfigurere Docker

Kontroller at Dockerfile og Docker Compose-filene finnes.

Bygg og start prosjektets tjenester med riktig Compose-konfigurasjon:

```bash
docker compose up -d --build
```

Kontroller containerne:

```bash
docker ps
```

## 7. Konfigurere Nginx og nettsiden

Nginx brukes til å levere nettsidens HTML-, CSS- og JavaScript-filer.

Kontroller at nettsidefilene ligger i riktig mappe, og at Nginx-konfigurasjonen er korrekt.

Nettsiden er tilgjengelig på:

```text
http://UBUNTU-IP:8082
```

## 8. Konfigurere GitHub Actions og GHCR

GitHub Actions-workflowen ligger i:

```text
.github/workflows/ci.yml
```

Workflowen bygger og publiserer Docker-imaget til GitHub Container Registry.

Kontroller at nødvendige GitHub-rettigheter og secrets er konfigurert.

## 9. Konfigurere Self-hosted Runner

Prosjektet bruker en self-hosted runner på Ubuntu-maskinen.

Runneren registreres i GitHub-repositoryets innstillinger under Actions og Runners.

Runneren må ha labelen `deploy` fordi deploy-jobben ber om følgende labels:

```yaml
runs-on: [self-hosted, deploy]
```

Kontroller runner-status på Ubuntu:

```bash
sudo ./svc.sh status
```

## 10. Konfigurere overvåking

Overvåkingsoppsettet ligger i `monitoring/`.

Det bruker:

- Prometheus
- Grafana
- Node Exporter
- Blackbox Exporter

Start overvåkingstjenestene med riktig Compose-fil:

```bash
docker compose -f monitoring/compose.yaml up -d
```

Kontroller at containerne kjører:

```bash
docker ps
```

## 11. Starte Health Checker

Health Checker-scriptet ligger i:

```text
scripts/health-check.sh
```

Gi scriptet kjørerettigheter:

```bash
chmod +x scripts/health-check.sh
```

Kjør kontrollene:

```bash
./scripts/health-check.sh
```

Scriptet viser hvilke kontroller som består og hvilke som feiler.

## 12. Kontrollere installasjonen

Etter installasjonen bør følgende kontrolleres:

- Nettsiden kan åpnes i nettleseren.
- Nginx-containeren kjører.
- Prometheus er tilgjengelig.
- Grafana er tilgjengelig.
- Node Exporter og Blackbox Exporter kjører.
- Self-hosted runner er aktiv.
- Health Checker kan kjøres.

## 13. Oppsummering

Når installasjonen er fullført, skal Ubuntu-maskinen kunne kjøre nettsiden og overvåkingstjenestene.

GitHub Actions brukes til å automatisere byggeprosessen, mens Docker og Docker Compose brukes til å administrere tjenestene.
