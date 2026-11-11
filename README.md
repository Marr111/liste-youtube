# Liste YouTube

Worker local-first per importare, catalogare e organizzare una Watch Later
personale. I dati restano sul dispositivo e nella cartella di journal; il worker
non modifica la playlist reale di YouTube e non rimuove video da YouTube.

> **Stato:** worker Python, protocollo journal e sincronizzazione copy-only
> sono disponibili. Il client Flutter Android/Linux è implementato e supera i
> test Dart; in questo ambiente non sono ancora verificabili i build nativi
> Android/Linux né il trasporto SAF su dispositivo (vedi
> [docs/STATUS.md](docs/STATUS.md)).

L'ingest della Watch Later usa yt-dlp e metodi non ufficiali: può essere
soggetto ai termini di YouTube. Usalo solo per uso personale e a ritmo
moderato. Non vengono inclusi cookie, token o credenziali nel repository.

## Installazione in 10 passi

1. Usa Ubuntu con Python 3.11 o successivo; per il timer servono `flock`,
   `systemd` utente e rclone. Non sono installati automaticamente dal progetto.
2. Clona o apri il repository registrato; non usare un'altra cartella omonima.
3. Dalla radice del repository crea un ambiente locale e installa il worker:

   ```bash
   python3 -m venv .venv
   .venv/bin/pip install -e worker
   ```

4. Configura rclone per il remote Google Drive `gdrive` seguendo
   [docs/RCLONE_SETUP.md](docs/RCLONE_SETUP.md). Proteggi il file rclone con
   permessi `0600`; non copiarlo nel repository.
5. Inizializza il worker:

   ```bash
   .venv/bin/wlsorter init
   ```

6. Controlla percorsi e strumenti senza contattare servizi:

   ```bash
   .venv/bin/wlsorter doctor
   ```

   Il database SQLite e `SYNC_ROOT` devono essere fuori dal repository e
   distinti. Non condividere mai il database.
7. Importa una sorgente locale, per esempio ID/URL o un file Takeout. Per la
   Watch Later privata usa esplicitamente yt-dlp con cookie scelti dall'utente:

   ```bash
   .venv/bin/wlsorter ingest wl --cookies-from-browser firefox
   ```

   In alternativa seleziona un file con `WLSORTER_COOKIES_FILE`. Il worker non
   copia i cookie nel progetto.
8. Arricchisci i metadati mancanti, poi calcola gli embedding locali:

   ```bash
   .venv/bin/wlsorter enrich
   .venv/bin/wlsorter embed
   ```

   L'arricchimento richiede yt-dlp; gli embedding richiedono un backend
   EmbeddingGemma configurato e disponibile. Nessun modello viene scaricato
   automaticamente.
9. Gestisci le liste e i suggerimenti dal worker:

   ```bash
   .venv/bin/wlsorter assign
   .venv/bin/wlsorter discover
   .venv/bin/wlsorter evaluate
   .venv/bin/wlsorter status
   ```

   L'app Flutter in `app/` aggiunge Home, inbox, liste e gestione dei video.
   Le proposte `discover` restano consultabili solo nel database locale del
   worker: il protocollo condiviso v1 non definisce un formato per approvarle.
10. Esamina prima la simulazione e avvia il sync solo quando configurazione,
    remote e percorsi sono stati verificati:

    ```bash
    scripts/sync.sh --dry-run
    scripts/sync.sh
    ```

    Il trasferimento usa solo copie additive di journal immutabili. Per
    l'automazione opzionale usa `scripts/install-systemd-timer.sh`.

## Documentazione

- [Architettura](docs/ARCHITECTURE.md)
- [Runbook](docs/RUNBOOK.md)
- [Configurazione rclone](docs/RCLONE_SETUP.md)
- [Sync Android manuale](docs/ANDROID_SYNC.md)
- [Privacy](docs/PRIVACY.md)
- [Stato e verifiche](docs/STATUS.md)
- [Protocollo di sincronizzazione](docs/SYNC_SPEC.md)

## Sviluppo

```bash
make test
python3 -m compileall -q worker/src worker/tests
```

I test usano dati sintetici e directory temporanee. Non contattano YouTube,
Google Drive o un servizio di embedding.
