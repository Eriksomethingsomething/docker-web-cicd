# Systemarkitektur – DevOps-prosjekt

## 1. Introduksjon

Dette dokumentet beskriver arkitekturen til prosjektet mitt: Automated CI/CD Deployment and Monitoring Platform for a Dockerized Nginx Website.

Målet med prosjektet er å bygge, automatisere, deploye og overvåke en nettside ved hjelp av moderne DevOps-verktøy.

Systemet kombinerer utvikling, versjonskontroll, CI/CD, containerisering, deployment og overvåking.

Arkitekturen består av tre hoveddeler:

1. Utvikling og versjonskontroll.
2. CI/CD og publisering av Docker-images.
3. Deployment, drift og overvåking.

---

## 2. VMware og Ubuntu

### VMware

VMware brukes til å opprette og kjøre en virtuell maskin.

Den virtuelle maskinen fungerer som et eget servermiljø der jeg kan installere og konfigurere Ubuntu og kjøre prosjektets tjenester.

### Ubuntu

Ubuntu Linux er operativsystemet som brukes på den virtuelle maskinen.

Ubuntu fungerer som servermiljøet for prosjektet.

Jeg bruker Ubuntu til å:

- Kjøre Docker og Docker Compose.
- Administrere containere og tjenester.
- Kjøre Health Checker-scriptet.
- Undersøke logger og feilmeldinger.
- Utføre vedlikehold og feilsøking.

---

## 3. Visual Studio Code (VS Code)

Visual Studio Code brukes som utviklingsverktøy og kodeeditor.

Jeg bruker VS Code til å skrive, redigere og organisere prosjektfilene.

Dette inkluderer:

- HTML, CSS og JavaScript.
- Dockerfile.
- Docker Compose-konfigurasjoner.
- Nginx-konfigurasjoner.
- Prometheus-konfigurasjoner.
- Bash-script.
- GitHub Actions-workflows.

VS Code gjør det enklere å administrere kildekoden og konfigurasjonene før endringene lagres med Git og pushes til GitHub.

---

## 4. Git og GitHub

### Git

Git brukes til versjonskontroll.

Det registrerer endringer i prosjektfilene og gjør det mulig å se tidligere versjoner og følge utviklingen av prosjektet.

### GitHub

GitHub brukes til å lagre prosjektet i et eksternt repository.

Når jeg gjør endringer i VS Code, kan jeg bruke Git til å registrere endringene og pushe dem til GitHub.

Dette gjør kildekoden tilgjengelig for GitHub Actions.

---

## 5. GitHub Actions og CI/CD

GitHub Actions brukes til å automatisere deler av bygge- og leveringsprosessen.

Når jeg pusher endringer til main-branchen, kan en workflow starte automatisk.

Workflowen utfører blant annet følgende oppgaver:

1. Oppdager nye endringer i GitHub.
2. Validerer Nginx-konfigurasjonen.
3. Bygger et Docker-image.
4. Publiserer Docker-imaget til GitHub Container Registry (GHCR).
5. Bruker image-tags som latest og commit SHA.

### Self-hosted runner

Prosjektet bruker også en self-hosted runner på Ubuntu-maskinen.

En self-hosted runner er en maskin jeg selv administrerer, og som kan utføre GitHub Actions-jobber.

I prosjektet brukes runneren til deploy-jobben.

Runneren gjør det mulig for GitHub Actions å utføre bestemte arbeidsoppgaver direkte på Ubuntu-maskinen.

---

## 6. GitHub Container Registry (GHCR)

GitHub Container Registry brukes til å lagre Docker-images.

Når GitHub Actions har bygget et Docker-image, publiseres det til GHCR.

Imaget merkes med forskjellige tags, blant annet:

- latest
- Commit SHA

Dette gjør det mulig å identifisere forskjellige versjoner av applikasjonen.

GHCR fungerer som et lager for ferdigbygde Docker-images som kan brukes ved deployment.

---

## 7. Docker og Docker Compose

### Docker

Docker brukes til å kjøre applikasjoner i containere.

En container inneholder applikasjonen og de nødvendige komponentene for å kjøre den.

I prosjektet brukes Docker blant annet til å kjøre Nginx og overvåkingsverktøyene.

### Docker Compose

Docker Compose brukes til å administrere flere containere gjennom YAML-konfigurasjonsfiler.

Det gjør det enklere å starte, stoppe og administrere tjenestene som hører til prosjektet.

---

## 8. Nginx og nettsiden

Nginx fungerer som webserver i prosjektet.

Den leverer nettsidens HTML-, CSS- og JavaScript-filer til brukeren.

Nginx kjører i en Docker-container.

### Portmapping

Docker kobler port 8082 på Ubuntu-maskinen til port 80 inne i Nginx-containeren.

Dette betyr at brukere kan åpne nettsiden gjennom Ubuntu-maskinens IP-adresse og port 8082.

Eksempel:

http://192.168.136.130:8082

---

## 9. Overvåking med Prometheus og Grafana

Prosjektet bruker Prometheus og Grafana til å overvåke systemet og nettsidens tilgjengelighet.

### Prometheus

Prometheus samler inn og lagrer måledata fra forskjellige overvåkingskomponenter.

### Grafana

Grafana bruker Prometheus som datakilde og viser måledataene i dashboards.

Dette gjør det enklere å forstå systemets tilstand og følge med på ressursbruk.

### Node Exporter

Node Exporter samler inn systemmålinger fra Ubuntu.

Dette inkluderer blant annet:

- CPU-bruk.
- Minnebruk.
- Diskbruk.

### Blackbox Exporter

Blackbox Exporter kontrollerer om nettsiden er tilgjengelig.

Den sender forespørsler til nettsiden og undersøker om den svarer som forventet.

### Hvordan overvåkingen fungerer sammen

1. Node Exporter eksponerer systemmålinger fra Ubuntu.
2. Blackbox Exporter utfører tilgjengelighetstester av nettsiden.
3. Prometheus henter og lagrer måledataene.
4. Grafana henter data fra Prometheus og viser dem i dashboards.

---

## 10. Automated Health Checker

Prosjektet inneholder et eget Bash-script som heter `health-check.sh`.

Scriptet kjører direkte på Ubuntu-maskinen og kontrollerer om viktige tjenester fungerer.

Health Checker utfører 13 kontroller innenfor flere områder:

- Docker-containerstatus.
- Nettsidens tilgjengelighet.
- Prometheus.
- Grafana.
- Prometheus-targets.
- Blackbox Exporter.
- Node Exporter-måledata.

Resultatene vises som:

- PASS – Kontrollen var vellykket.
- FAIL – Kontrollen oppdaget et problem.

Dette gjør det enklere å oppdage feil og kontrollere at systemet fungerer som forventet.

---

## 11. Nettverk og kommunikasjon

Tjenestene i prosjektet bruker forskjellige porter.

| Tjeneste | Port |
|---|---:|
| Nginx på Ubuntu | 8082 |
| Nginx inne i containeren | 80 |
| Prometheus | 9090 |
| Grafana | 3000 |

Docker-nettverk gjør det mulig for containere å kommunisere med hverandre.

Prometheus kommuniserer med de konfigurerte overvåkingskomponentene for å hente måledata.

Grafana bruker Prometheus som datakilde.

Ubuntu-maskinen bruker VMware-nettverk for å kommunisere med andre enheter på nettverket.

---

## 12. Hvordan alle komponentene fungerer sammen

Den overordnede arbeidsflyten i prosjektet er:

1. Jeg skriver og redigerer prosjektfilene i VS Code.
2. Git brukes til å registrere endringene.
3. Jeg pusher endringene til GitHub.
4. GitHub Actions starter CI/CD-workflowen.
5. Workflowen validerer konfigurasjonen og bygger et Docker-image.
6. Docker-imaget publiseres til GHCR.
7. Ubuntu-maskinen kjører prosjektets tjenester ved hjelp av Docker Compose.
8. Nginx leverer nettsiden til brukerne.
9. Node Exporter og Blackbox Exporter eksponerer måledata og utfører tilgjengelighetstester.
10. Prometheus samler inn måledataene.
11. Grafana viser informasjonen i dashboards.
12. Health Checker kontrollerer at viktige tjenester fungerer.

**Viktig:** Den nøyaktige mekanismen som henter et nytt Docker-image fra GHCR og oppdaterer den kjørende nettsiden på Ubuntu, må dokumenteres etter at deployment-prosessen er kontrollert.

---

## 13. Arkitekturens mål

Arkitekturen er laget for å oppnå følgende:

- Automatisere bygging og publisering av Docker-images.
- Bruke versjonskontroll for å holde oversikt over endringer.
- Kjøre nettsiden i en Docker-container.
- Gjøre deployment mer strukturert og gjentakbart.
- Overvåke systemressurser og nettsidens tilgjengelighet.
- Oppdage feil gjennom automatiserte helsekontroller.
- Gjøre feilsøking og vedlikehold enklere.

---

## 14. Fremtidige forbedringer

Mulige forbedringer av arkitekturen:

- Fullstendig automatisert deployment fra GHCR til Ubuntu.
- Automatisk rollback til en tidligere fungerende versjon.
- Bedre håndtering av secrets og tilgangskontroll.
- Automatisk oppsett av Grafana-dashboards.
- Mer avansert varsling ved feil.
- Stabil IP-adresse eller hostname for Ubuntu-serveren.

---

## 15. Oppsummering

Prosjektet kombinerer utvikling, versjonskontroll, automatisering, containerisering, deployment og overvåking.

VS Code brukes til utvikling, Git og GitHub håndterer versjonskontroll og lagring, mens GitHub Actions automatiserer byggeprosessen.

GHCR lagrer Docker-images, og Ubuntu med Docker Compose brukes til å kjøre tjenestene.

Nginx leverer nettsiden, mens Prometheus, Grafana, Node Exporter og Blackbox Exporter brukes til overvåking.

Health Checker-scriptet kontrollerer at viktige deler av systemet fungerer.

Sammen viser disse komponentene hvordan moderne DevOps-verktøy kan brukes til å bygge, drifte og overvåke en webapplikasjon.
test123