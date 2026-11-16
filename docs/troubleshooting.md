# Feilsøking – Troubleshooting

## 1. Deploy-jobben står i «Waiting for a runner to pick up this job»

### Symptom
I GitHub Actions ble `deploy`-jobben stående i kø med meldingen:

`Waiting for a runner to pick up this job...`

Jobben viste også:

`Requested labels: self-hosted, deploy`

Betingelsen `deploy.if` var evaluert til `true`, så jobben skulle kjøre.

### Undersøkelse

1. Kontrollerte at betingelsen for push til `main` var oppfylt.
2. På Ubuntu sjekket jeg runner-tjenesten med `sudo ./svc.sh status`.
3. Tjenesten var `active (running)` og `enabled`. Loggen viste «Listening for Jobs».
4. Forsøk på å starte `./run.sh` manuelt ga meldingen «A session for this runner already exists».
5. Under Settings → Actions → Runners så jeg at runneren `ubuntu-vm` bare hadde etikettene `self-hosted`, `Linux` og `X64`.

### Årsak

GitHub Actions-jobben krevde etiketten `deploy`, men runneren manglet denne etiketten.

Runneren var tilkoblet, men kunne ikke ta jobben fordi alle etikettene i `runs-on` måtte samsvare med runnerens etiketter.

### Løsning

1. Åpnet Settings → Actions → Runners i GitHub.
2. La til etiketten `deploy` på runneren `ubuntu-vm`.
3. Avbrøt den gamle workflow-kjøringen.
4. Startet workflowen på nytt med «Re-run all jobs».

Ingen endringer på selve Ubuntu-maskinen var nødvendig.

### Resultat

Deploy-jobben ble gjennomført uten feil etter at etikettene samsvarte.

### Lærdom

- «Waiting for a runner» betyr ikke nødvendigvis at runneren er nede.
- Kontroller alltid at `runs-on` i workflow-filen samsvarer med runnerens etiketter.
- Bruk `sudo ./svc.sh status` for å kontrollere om runner-tjenesten kjører.
- En jobb som allerede står i kø, blir ikke automatisk startet på nytt når runnerens etiketter endres. Start jobben på nytt etter endringen.
