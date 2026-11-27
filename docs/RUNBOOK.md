# Runbook

## Dipendenze

- Ubuntu e Python 3.11 o successivo.
- `flock` e `systemd` per lock e timer utente.
- rclone configurato dall'utente, solo per la sincronizzazione.
- yt-dlp facoltativo per Watch Later privata e arricchimento.
- Ollama con EmbeddingGemma facoltativo per embedding locali (`ollama pull
  embeddinggemma`). Per il naming opzionale dei cluster di `discover` è
  possibile usare un modello Ollama locale già installato (es. `--llm-model
  llama3`, disattivato di default). In alternativa, l'utente può installare
  `sentence-transformers` e accettare i termini Gemma prima di scaricare
  `google/embeddinggemma-300m`. Il progetto non gestisce token Hugging Face.
- Build nativa Flutter Linux desktop: `sudo apt install clang cmake ninja-build
  g++ pkg-config libgtk-3-dev` (sul sistema corrente mancano `clang` e
  `libgtk-3-dev`).
- Build nativa Flutter Android: Android SDK con `cmdline-tools`, accettazione
  licenze (`flutter doctor --android-licenses`) e prima build online per
  popolare la cache Gradle.

Non installare mai credenziali nel repository. Il file di configurazione di
rclone deve rimanere privato (permessi `0600`); i cookie possono essere
selezionati con `WLSORTER_COOKIES_FILE` o con l'opzione esplicita dei comandi
di ingest/enrichment e non vengono copiati dal worker.

## Prima configurazione

Dal repository, crea un ambiente Python locale e installa il worker in modalità
editable usando il package manager scelto:

```bash
python3 -m venv .venv
.venv/bin/pip install -e worker
.venv/bin/wlsorter init
.venv/bin/wlsorter doctor
```

Controlla `~/.local/share/wlsorter/config.json`: database e `SYNC_ROOT` devono
essere su percorsi separati e la cartella di sync deve stare fuori dal
repository. `ingest_watch_later` è disabilitato per default. Per inferenza
locale, installa e prepara EmbeddingGemma separatamente; nessun modello viene
scaricato automaticamente.

## Comandi quotidiani

```bash
.venv/bin/wlsorter ingest ids 'https://youtu.be/AbCdEfGh123'
.venv/bin/wlsorter ingest takeout /percorso/scelto/Takeout.csv
.venv/bin/wlsorter ingest wl --cookies-from-browser firefox
.venv/bin/wlsorter enrich --limit 50
.venv/bin/wlsorter embed
.venv/bin/wlsorter assign
.venv/bin/wlsorter discover
# Naming opzionale dei cluster tramite LLM locale Ollama (disattivato di default):
.venv/bin/wlsorter discover --llm-model llama3
.venv/bin/wlsorter evaluate
.venv/bin/wlsorter status
```

L'ingest della Watch Later e l'arricchimento interrogano YouTube tramite
yt-dlp solo quando richiesti. Mantieni yt-dlp aggiornato con il package manager
che hai scelto e verifica la sua documentazione per eventuali requisiti
aggiuntivi, ad esempio un runtime JavaScript. L'estrazione non ufficiale può
essere soggetta ai termini di YouTube: usa il progetto personalmente e a ritmo
moderato.

`wlsorter run-once` esegue la pipeline non interattiva: legge il journal locale,
esegue Watch Later solo se l'opzione è attivata in configurazione, arricchisce
la coda, calcola embedding e scrive assegnazioni automatiche. Un errore del
backend embedding viene segnalato e produce un codice non-zero; i dati locali
già completati restano disponibili e lo script di sync esegue comunque il push.

## Sincronizzazione e ripristino

Segui [RCLONE_SETUP.md](RCLONE_SETUP.md). Il flusso ordinario è:

```bash
scripts/sync.sh --dry-run
scripts/sync.sh
```

La modalità `--dry-run` non avvia il worker. Il trasferimento usa solo copy
additive, esclude i `.part` e non sincronizza database SQLite. Il timer systemd
utente può essere installato con `scripts/install-systemd-timer.sh`; non serve
`sudo`.

Per ripristinare lo stato da zero, crea un database nuovo fuori da `SYNC_ROOT`,
scarica la cartella `YTLibrary` con `rclone-pull.sh` e ricostruisci la
proiezione:

```bash
.venv/bin/wlsorter init
.venv/bin/wlsorter read-journal
.venv/bin/wlsorter status
```

`wlsorter export` produce un dump canonico di debug. Il backup autorevole è la
copia completa dei journal immutabili, non il database SQLite.

## Test e diagnosi

```bash
make test
python3 -m compileall -q worker/src worker/tests
scripts/sync.sh --dry-run
```

I test automatici usano dati sintetici e directory temporanee; il wrapper
rclone è simulato e nessun test contatta Drive, YouTube o Ollama. Per il timer,
consulta `systemctl --user status wlsorter-sync.service` e i log in
`SYNC_ROOT/.logs/`. In caso di errore di rete o modello, il lavoro già scritto
nei journal resta append-only e può essere ripreso al giro successivo.
