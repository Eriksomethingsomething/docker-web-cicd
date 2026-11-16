# Maintenance and Security – Vedlikehold og sikkerhet

## 1. Introduksjon

Dette dokumentet beskriver hvordan prosjektet vedlikeholdes og sikres.

Regelmessig vedlikehold er viktig for å holde systemet stabilt, oppdatert og tilgjengelig.

Sikkerhet handler om å beskytte serveren, Docker-containerne, kildekoden og tilgangen til systemet.

## 2. Systemvedlikehold

Ubuntu-serveren må kontrolleres og vedlikeholdes regelmessig.

Viktige vedlikeholdsoppgaver:

- Kontrollere at tjenester og containere kjører.
- Kontrollere systemets CPU-, minne- og diskbruk.
- Se etter feilmeldinger i logger.
- Oppdatere Ubuntu og installerte pakker.
- Kontrollere at nettsiden er tilgjengelig.
- Kontrollere at overvåkingen fungerer.

## 3. Vedlikehold av Docker-containere

Docker-containere må overvåkes for å sikre at tjenestene fungerer.

Kontroller kjørende containere:

```bash
docker ps
```

Se alle containere, også de som er stoppet:

```bash
docker ps -a
```

Se logger fra en container:

```bash
docker logs <container-navn>
```

Kontroller ressursbruken:

```bash
docker stats
```

Disse kommandoene gjør det enklere å oppdage problemer med containerne.

## 4. Vedlikehold av Ubuntu

Ubuntu bør holdes oppdatert for å få sikkerhetsoppdateringer og feilrettinger.

Oppdater pakkelisten:

```bash
sudo apt update
```

Installer tilgjengelige oppdateringer:

```bash
sudo apt upgrade
```

Kontroller diskplass:

```bash
df -h
```

Kontroller minnebruk:

```bash
free -h
```

Kontroller systemets tilstand og ressurser regelmessig.

## 5. Overvåking og helsekontroller

Prosjektet bruker Prometheus og Grafana til overvåking.

Prometheus samler inn måledata, mens Grafana viser dataene i dashboards.

Node Exporter brukes til å overvåke systemressurser som CPU, minne og disk.

Blackbox Exporter brukes til å kontrollere om nettsiden er tilgjengelig.

I tillegg brukes Health Checker-scriptet til å kontrollere viktige deler av systemet.

Kjør scriptet med:

```bash
./scripts/health-check.sh
```

Resultatene viser PASS eller FAIL for kontrollene.

## 6. Sikkerhet i Ubuntu

Ubuntu-serveren bør beskyttes mot uautorisert tilgang.

Viktige sikkerhetstiltak:

- Bruke sterke passord.
- Installere sikkerhetsoppdateringer.
- Begrense hvem som har tilgang til serveren.
- Unngå å gi unødvendige brukere administratorrettigheter.
- Bruke brannmur for å begrense nettverkstilgang.
- Ikke eksponere tjenester på internett uten at det er nødvendig.

## 7. Sikkerhet i Docker

Docker-containere bør konfigureres på en sikker måte.

Viktige tiltak:

- Bruke pålitelige Docker-images.
- Holde images og programvare oppdatert.
- Unngå å kjøre containere med unødvendige administratorrettigheter.
- Ikke lagre passord eller hemmelige nøkler direkte i Dockerfile.
- Begrense hvilke porter som eksponeres.
- Kontrollere containerlogger og ressursbruk.

## 8. Sikkerhet i GitHub og CI/CD

GitHub-repositoryet og GitHub Actions må beskyttes.

Viktige tiltak:

- Ikke publisere passord, tokens eller API-nøkler i kildekoden.
- Bruke GitHub Secrets til sensitive verdier.
- Begrense rettighetene til GitHub Actions-workflows.
- Beskytte main-branchen mot uønskede endringer.
- Kontrollere at bare autoriserte brukere kan endre prosjektet.
- Bruke sikre og pålitelige Actions.

## 9. Sikkerhet i overvåkingssystemet

Prometheus og Grafana kan inneholde informasjon om serveren og systemets tilstand.

Derfor bør man:

- Beskytte Grafana med innlogging.
- Unngå å eksponere Prometheus unødvendig.
- Begrense tilgang til overvåkingsportene.
- Bruke sterke passord.
- Kontrollere hvem som har tilgang til dashboards og måledata.

## 10. Backup og gjenoppretting

Det er viktig å ha sikkerhetskopier av viktige prosjektfiler og konfigurasjoner.

Dette kan inkludere:

- HTML-, CSS- og JavaScript-filer.
- Dockerfile og Compose-filer.
- Nginx-konfigurasjoner.
- Prometheus-konfigurasjoner.
- Bash-script.
- GitHub Actions-workflows.

GitHub fungerer som en kopi av kildekoden, men erstatter ikke nødvendigvis backup av alle data og konfigurasjoner på serveren.

Man bør også teste at sikkerhetskopier faktisk kan gjenopprettes.

## 11. Feilsøking og forebygging

Regelmessig kontroll kan bidra til å oppdage problemer før de påvirker brukerne.

Eksempler:

- Hvis nettsiden ikke svarer, kontroller Nginx-containeren og loggene.
- Hvis Prometheus ikke samler inn data, kontroller targets og exporter-tjenestene.
- Hvis Grafana ikke viser data, kontroller forbindelsen til Prometheus.
- Hvis en container stopper, undersøk loggene og containerstatusen.
- Hvis deployment feiler, undersøk GitHub Actions-loggene og runner-statusen.

## 12. Oppsummering

Vedlikehold og sikkerhet er viktig for å sikre at prosjektet fungerer stabilt over tid.

Ved å oppdatere Ubuntu, kontrollere Docker-containere, overvåke systemet og beskytte tilgangen til serveren kan man redusere risikoen for feil og sikkerhetsproblemer.

Målet er å ha et system som er stabilt, sikkert og enklere å drifte.
