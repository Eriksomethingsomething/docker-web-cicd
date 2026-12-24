# docker-web-cicd

[English version](README.en.md)

[![CI/CD Pipeline](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml/badge.svg)](https://github.com/Eriksomethingsomething/docker-web-cicd/actions/workflows/ci.yml)

En statisk nettside (demobutikken «TRAILBOUND») i en Nginx-container på en Oracle Cloud-server (Always Free, Stockholm, Ubuntu 24.04). Hver push til `main` blir sjekket, bygget og deployet automatisk over SSH, med helsesjekk og rollback. Prometheus og Grafana overvåker serveren og nettsiden.

## Fra DevOps til DevSecOps

Prosjektet startet som DevOps: automatisk bygg og deploy. Nå er det DevSecOps: sikkerhetssjekker er en del av pipelinen, ikke noe som gjøres etterpå. Gitleaks leter etter hemmeligheter, og Trivy sjekker oppsettet og imaget. Finner de noe alvorlig, stopper pipelinen før noe blir pushet eller deployet.

## Ett system i tre prosjekter

| Prosjekt | Rolle |
| :--- | :--- |
| [ansible-oracle](https://github.com/Eriksomethingsomething/ansible-oracle) | **Setter opp serveren.** Ansible sikrer den og setter den opp. Terraform lager en testserver |
| **docker-web-cicd** (dette) | **Leverer nettsiden.** Hver push til `main` blir testet, bygget og deployet automatisk, med rollback |
| [oppetidsvakt](https://github.com/Eriksomethingsomething/oppetidsvakt) | **Passer på.** Sjekker nettsiden hvert 10. sekund og varsler på mobil og e-post |

## Arkitektur

```mermaid
flowchart LR
    subgraph SERVER["Oracle Cloud-server"]
        WEB["Nettside<br>Nginx"]
        MON["Prometheus<br>+ Grafana"]
        VAKT["Oppetidsvakt"]
    end

    DEV["Utvikler"] -->|push| REPO["GitHub"]
    REPO --> CI["GitHub Actions<br>Gitleaks → Trivy → bygg → deploy"]
    CI -->|SSH, låst nøkkel| WEB
    ANS["ansible-oracle"] -->|setter opp| SERVER
    MON --> WEB
    VAKT --> WEB
    VAKT -->|varsel| NTFY["ntfy + e-post"]
    ADMIN["Administrator"] -->|SSH-tunnel| SERVER
```

Det fulle diagrammet med porter, nettverk og testserveren står i [docs/architecture.md](docs/architecture.md#2-diagram).

## Pipeline

Kjører ved push og pull request mot `main`. Deploy skjer bare ved push til `main`. Feiler et steg, stopper resten.

| Steg | Hva skjer |
| :--- | :--- |
| 1. Gitleaks | Leter etter hemmeligheter i hele Git-historikken |
| 2. Trivy (oppsett) | Sjekker oppsettfilene, blant annet Dockerfile |
| 3. Validering | Sjekker Compose-filene, Nginx og Prometheus |
| 4. Bygg | Bygger imaget |
| 5. Trivy (image) | Skanner imaget for kjente sårbarheter |
| 6. GHCR | Pusher imaget (bare ved push) |
| 7. Deploy | Kjører `deploy.sh` over SSH: henter koden, bygger, starter, sjekker, ruller tilbake ved feil. Én deploy om gangen |

Detaljer: [docs/architecture.md](docs/architecture.md#6-cicd).

## Sikkerhet

1. Gitleaks og Trivy stopper pipelinen ved funn med alvorlighet `HIGH` eller `CRITICAL`.
2. Nginx kjører som brukeren `nginx`, ikke root, og sender sikkerhetsheaders.
3. Bare port 22 er åpen mot internett. Alle Docker-porter er bundet til `127.0.0.1`, og tjenestene nås via SSH-tunnel.
4. Deploy-nøkkelen kan bare kjøre `deploy.sh`. Full admin-tilgang til serveren ligger ikke i GitHub.
5. Hemmeligheter ligger i GitHub Secrets og i `monitoring/.env` på serveren, aldri i Git.
6. Images fra andre har fast versjon, og alle containere har minnegrense.

Mer: [docs/architecture.md](docs/architecture.md#9-sikkerhet).

## Viktigste begrensninger

1. **Rollback gjelder bare imaget, ikke koden.** Koden fra `git pull` blir liggende.
2. **Trivy skanner imaget i CI, ikke det som kjører på serveren.** Serveren bygger sitt eget senere, så pakkene kan være annerledes.
3. **Skanningen av imaget slipper gjennom sårbarheter uten rettelse** (`--ignore-unfixed`) og alt under `HIGH`.
4. **Endringer i `scripts/deploy.sh` gjelder ikke av seg selv.** Serveren kjører kopien `~/deploy.sh`, som oppdateres med `deploy.yml` i ansible-oracle.

Alle begrensningene: [docs/architecture.md](docs/architecture.md#10-kjente-begrensninger).

## Dokumentasjon

- [docs/architecture.md](docs/architecture.md): hvordan alt er bygget opp. Containere, CI/CD, overvåking, sikkerhet, mappestruktur og alle begrensninger.
- [docs/operations.md](docs/operations.md): drift. SSH-tunnel, deploy, daglig sjekk, vedlikehold, feilsøking og hvordan du kjører alt lokalt.
