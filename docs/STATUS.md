# Stato del progetto

Aggiornare questo documento alla fine di ogni fase, distinguendo ciò che è
verificato da ciò che è soltanto scritto.

## Stato corrente

- Fasi completate e verificate offline: 0 — Fondamenta; 1 — Core worker offline;
  2 — Ingest locale; 3 — Embedding e categorizzazione (incluso blending
  descrizione e naming Ollama opt-in); 4 — Sync copy-only; 5 — App base Flutter;
  6 — App completa Flutter (incluso desktop master-detail, proposte `discover`
  interoperabili, conferma esplicita `auto` → `manual` e segmenti batch).
- Fase 7 — documentazione completa e allineata (`ARCHITECTURE.md` con diagrammi
  Mermaid, `SYNC_SPEC.md`, `RUNBOOK.md`, `README.md`, `DECISIONS.md`,
  `OPEN_QUESTIONS.md`); snapshot/compattazione restano rimandati.
- Checkout unificato: `/home/matteo/me/liste-youtube` sul branch `main` (vecchio
  worktree rimosso; `.venv` installato in modalità editable con `wlsorter` e
  `wlsorter-sync` funzionanti).
- Restano non verificati (richiedono dipendenze di sistema / rete / hardware):
  build Linux desktop (`clang` + `libgtk-3-dev`), build Android (`cmdline-tools`,
  licenze SDK e cache Gradle online), SAF/YouTube su telefono reale, `ollama pull
  embeddinggemma`, Watch Later reale con `yt-dlp` e configurazione rclone utente.

## Fasi

| Fase | Stato | Note |
|---|---|---|
| 0 — Fondamenta | Completata | Specifica di merge, schema JSON 2020-12, 9 coppie di fixture (`case-01`–`case-09`), piano, decisioni e Makefile |
| 1 — Core worker | Completata | SQLite locale, HLC, journal append-only, merge LWW e CLI essenziale |
| 2 — Ingest | Completata | Takeout/ID, yt-dlp opt-in, coda enrich riprendibile |
| 3 — Embedding/categorizzazione | Completata | Cache locale, centroidi con blending descrizione, k-NN, valutazione LOO, proposte interoperabili e naming Ollama opt-in |
| 4 — Sync Ubuntu | Completata | Wrapper copy-only, dry-run, lock, timer systemd e convergenza locale a 3 dispositivi |
| 5 — App base Flutter | Completata (offline) | Flutter/Dart, journal Dart (9 fixture), database Drift, shell responsive e test condivisi |
| 6 — App completa | Completata (offline) | Master-detail desktop, proposte `discover`, conferma esplicita `auto` → `manual`, batch segmenti, SAF asincrono; build native e prova su Android reale ancora da eseguire |
| 7 — Rifinitura | Completata (offline) | Guide complete con diagrammi Mermaid e test di ripristino da zero; snapshot/compattazione rimandati |

## Vincoli operativi

- Usare solo test offline e dati sintetici.
- Non eseguire `rclone config`, `sync`, `bisync`, `move`, `delete`, `purge` o
  `cleanup`; non leggere né modificare segreti.
- Non sincronizzare database SQLite; solo journal immutabili.
- Nessun test deve accedere a `SYNC_ROOT`, Drive o YouTube reali.

## Fase 0 — verifiche

- **Scritto e verificato:** JSON Schema 2020-12 analizzato; tutte le fixture
  leggibili; operazioni v1 validate con `jsonschema`; la fixture corrotta
  contiene esattamente una riga non valida.
- **Aggiornamento:** implementazioni Python e Dart del merge realizzate e
  verificate nelle Fasi 1 e 5. `make test` è ora stato eseguito; `make lint`
  resta subordinato alla disponibilità di Ruff.
- **Comando di controllo eseguito:** script Python inline che ha validato
  `spec/journal.schema.json` e tutte le 8 coppie in `spec/fixtures/`.
- **Vincoli invariati:** nessun comando rclone è stato eseguito e nessun dato
  reale o segreto è stato letto.

## Fase 1 — verifiche e ripresa

- **Scritto e verificato:** database SQLite locale con registri LWW, stato
  materializzato e FTS5 (fallback substring se non disponibile); HLC; journal
  atomico `.part` → segmento sigillato; lettura incrementale, righe corrotte,
  segmenti incompleti, deduplicazione e collisioni `op`; protezione manuale
  contro assegnazioni automatiche; CLI `init`, `status`, `export` e
  `read-journal`; ricostruzione da journal in un database vuoto.
- **Test:** `make test` — 24 passati; `python3 -m compileall -q worker/src
  worker/tests`; CLI provata solo con directory temporanee locali; test di
  convergenza enumera tutte le permutazioni di un insieme sintetico di eventi,
  duplicati compresi.
- **Ambiente Python:** `uv lock --offline` ha creato `worker/uv.lock` senza
  dipendenze runtime esterne; `.venv` è stato creato dentro il repository e
  usa i pacchetti di sistema già presenti. Non è stato scaricato né installato
  alcun pacchetto.
- **Non verificato:** Hypothesis e Ruff non sono installati e non sono stati
  scaricati; la proprietà è testata con permutazioni deterministiche, mentre
  `make lint` richiederà Ruff. La dipendenza pytest è fornita dall'ambiente di
  sviluppo e non dal lockfile.
- **Prossima fase:** Fase 2, import Takeout e ID/URL offline, doctor, e
  adattatore yt-dlp opt-in con test simulati. Non eseguire l'ingest reale.

## Fase 2 — verifiche e ripresa

- **Scritto e verificato:** parser URL YouTube e file Takeout CSV/JSON; import
  incrementale che scrive video e stato iniziale in journal; adattatore yt-dlp
  flat per `:ytwatchlater` e metadati singoli; coda di arricchimento con stati,
  tentativi, backoff 1/2/4..., limite per esecuzione e ripresa dopo Ctrl+C;
  comandi `ingest ids`, `ingest takeout`, `ingest wl`, `enrich` e `doctor`.
- **Test:** `make test` e `.venv/bin/python -m pytest worker/tests -q` — 42
  passati; test yt-dlp simulati, nessun accesso a YouTube o cookie; parsing,
  idempotenza e ripresa dopo interruzione coperti.
- **API verificata localmente:** yt-dlp 2026.03.17 presente nell'ambiente; le
  opzioni CLI `--flat-playlist`, `--cookies` e `--cookies-from-browser` sono
  state verificate con `--help`. L'estrazione reale non è stata eseguita.
- **Non verificato:** il package yt-dlp non è incluso nel lockfile: il lock è
  offline e non sono state scaricate dipendenze; l'integrazione richiede che
  yt-dlp sia disponibile nell'ambiente di esecuzione. Nessun cookie, token,
  file Takeout o dato YouTube reale è stato letto.
- **Esito:** la Fase 3 è stata completata; verifiche e limiti sono registrati
  nella sezione seguente.

## Fase 3 — verifiche e ripresa

- **Scritto e verificato:** interfacce per Ollama locale e
  Sentence-Transformers; pulizia del testo, embedding normalizzati e cache
  invalidata da testo/modello/dimensione/prompt; batch riprendibili; assegnazione
  con centroidi e k-NN pesato, soglie configurabili e fino a tre suggerimenti.
  Le decisioni manuali non vengono sovrascritte e restano protette dal merge v1.
- **Scritto e verificato:** clustering k-means deterministico con scelta di k
  tramite silhouette (da 2 a 8), nomi/parole chiave/canali rappresentativi e
  proposte persistite solo nel database locale; valutazione leave-one-out delle
  etichette manuali con accuratezza/copertura e soglie, senza raccomandazioni
  quando i dati sono insufficienti (meno di 5 esempi o una sola lista).
- **CLI:** `embed`, `assign`, `evaluate` e `discover`; backend di test finto,
  dati sintetici e directory temporanee. La fixture di discovery contiene 250
  video sintetici in cinque temi.
- **Fonti consultate:** model card pubblica EmbeddingGemma e API pubblica di
  Ollama `/api/embed`; dimensioni supportate e prompt di clustering sono
  registrati nella configurazione. Il client Ollama accetta solo loopback e
  non segue redirect.
- **Test:** `make test` — 49 passati; `python3 -m compileall -q worker/src
  worker/tests`; `git diff --check`. Nessun modello è stato scaricato, nessun
  servizio Ollama contattato, nessun dato YouTube reale letto.
- **Non verificato:** inferenza reale, download/licenza e disponibilità del
  modello nell'ambiente; Ruff non è installato. I test non usano rete.
- **Ripresa:** la Fase 4 è completata; verifiche e limiti sono nella sezione
  seguente.

## Fase 4 — verifiche e ripresa

- **Scritto e verificato:** wrapper Python `wlsorter-sync` con controllo del
  remote in sola lettura (`lsd`) e trasferimenti `copy --ignore-existing`;
  allowlist limitata a `format.json`, `meta.json` e segmenti `.jsonl`, esclusi
  database, file estranei e `.part`. Il pull esclude il dispositivo locale e il
  push include solo i file protocollo del dispositivo corrente.
- **Scritto e verificato:** `scripts/rclone-pull.sh`, `rclone-push.sh` e
  `sync.sh` con lock `flock`, log timestampati, `--dry-run`, controlli di
  sanità e push del lavoro locale anche se `run-once` restituisce errore.
  `run-once` esegue la pipeline configurata e lascia disabilitato di default
  l'ingest della Watch Later.
- **Scritto:** unità systemd utente ogni 15 minuti con `OnCalendar` e
  `Persistent=true`; installer senza `sudo`; guide `RCLONE_SETUP.md` e
  `RUNBOOK.md`. L'installer non è stato eseguito e le unità non sono state
  installate nell'home.
- **Test:** `make test` — 57 passati, incluse simulazioni wrapper e convergenza
  con tre dispositivi su directory temporanee; `compileall`, `git diff --check`,
  `bash -n`, `uv lock --project worker --offline --check` e validazione del
  calendario con `systemd-analyze calendar`.
- **Non verificato:** `shellcheck` non è installato; remote Google Drive,
  credenziali, installazione del timer e trasferimenti reali non sono stati
  verificati. Non è stato eseguito alcun comando rclone.
- **Esito:** Fasi 5–6 implementate; verifiche e blocchi dell'app sono
  registrati nella sezione seguente.

## Fasi 5–6 — implementazione e verifiche

- **Implementato:** progetto Flutter Android/Linux; journal Dart con
  canonicalizzazione, HLC, ULID, merge e parsing delle fixture; database SQLite
  locale Drift con registri/proiezioni; trasporto per cartelle locali e
  allowlist SAF; sync additivo per segmenti immutabili; Home, inbox, filtri,
  assegnazione manuale, liste/tombstone, link condivisi, apertura YouTube,
  preferenze, sync e backup JSON.
- **Decisione SAF:** MethodChannel Kotlin basato su
  `ACTION_OPEN_DOCUMENT_TREE`, `DocumentsContract` e permesso URI persistente;
  nessun permesso storage ampio e nessuna dipendenza AndroidX `DocumentFile`.
  I segmenti vengono scritti in `.part` e rinominati; se il provider non
  supporta la rinomina la scrittura fallisce esplicitamente. Il backup usa
  `ACTION_CREATE_DOCUMENT`. Su Linux il backup passa dal selettore file.
- **Test offline:** `flutter test` — 31 passati, incluse fixture protocollo,
  proiezione SQLite, sync fra due database sintetici, protezione dei `.part`
  esistenti e test widget del dialog lista. `flutter analyze` — nessun problema.
  Nessun dato YouTube reale, dispositivo Android, Drive o comando rclone usato.
- **Completamento Fase 6:** selezione multipla e assegnazione in batch con
  journal immutabile sigillato per segmento; annullamento distinto dalla scelta
  esplicita “Da smistare”; filtro e ripristino dei video nascosti; “Sorprendimi”
  uniforme su tutti i video idonei, senza limite fisso; impostazioni con numero
  di segmenti e file controllati/coperti dall'ultima sincronizzazione. Lo share
  target aggiunge ora oEmbed facoltativo per un singolo nuovo video con timeout,
  limite risposta e fallback al titolo basato sull'ID; colori e icone sono
  visibili sia in Home sia in Gestione liste.
- **Gap-check della specifica:** share target e parsing URL, filtri/ricerca/
  ordinamenti, “Sorprendimi”, selezione multipla, CRUD/riordino liste, tema,
  sync e backup erano già presenti e sono stati controllati senza duplicarli.
  Restano rinviati l'accettazione delle proposte `discover` nell'app (manca un
  formato interoperabile nel journal v1) e il pannello desktop master-detail.
- **Verifica aggiornata:** `cd app && flutter analyze --no-pub` senza problemi;
  `cd app && flutter test --no-pub` — 31 passati; `make test` — 57 passati;
  `git diff --check` eseguito. I test Flutter usano solo dati sintetici e
  directory temporanee locali; oEmbed è testato con risposte simulate, senza
  chiamate a YouTube.
- **Dipendenze Pub:** progetto definito in `app/pubspec.yaml` e lockfile
  presente. La combinazione Drift è fissata a `drift 2.34.4` e
  `drift_dev 2.34.0` per compatibilità con `meta 1.17.0` dell'SDK locale.
- **Build Android non verificata:** eseguito Gradle in modalità `--offline`;
  la configurazione si ferma prima della compilazione per artefatti non
  presenti nella cache (`gradle-kotlin-dsl-plugins 5.2.0`, plugin Kotlin
  Gradle `2.0.21` e dipendenze associate, incluso `gson 2.8.9`). Nessun
  download è stato tentato.
- **Build Linux non verificata:** Flutter segnala `clang` e i file di sviluppo
  GTK 3 mancanti; non è stato installato alcun pacchetto di sistema.
- **Limiti aperti:** SAF e apertura YouTube richiedono prova su Android reale;
  comportamento di rinomina dipende dal provider. Le proposte `discover`
  restano nel database del worker e non sono interoperabili nel journal v1.
  Backup esporta le operazioni del journal, non il database SQLite. La
  disponibilità reale dell'endpoint oEmbed non è stata verificata via rete;
  per messaggi con più URL il titolo resta da arricchire dal worker. Su desktop
  è disponibile la barra laterale di navigazione, ma il dettaglio resta un
  dialogo anziché il pannello affiancato richiesto dalla specifica.

## Fase 7 — documentazione, consolidamento e verifiche finali

- **Scritto e verificato offline:**
  - Checkout consolidato in `/home/matteo/me/liste-youtube` su `main`, `.venv`
    creato con Python 3.14 e `worker` installato editable (`.venv/bin/wlsorter`
    e `.venv/bin/wlsorter-sync` eseguibili).
  - Protocollo v1 esteso con entità `proposal` interoperabile (fixture condivisa
    `case-09`, JSON Schema 2020-12 validato su tutte le 9 fixture), pubblicazione
    idempotente da `wlsorter discover`, accettazione/scarto in Flutter senza
    sovrascrivere assegnazioni manuali e roundtrip worker ↔ app testato.
  - Worker: blending configurabile centroide/descrizione (`description_weight`)
    e naming cluster opt-in tramite Ollama locale (`--llm-model`, loopback-only
    con fallback a parole chiave).
  - App Flutter: pannello desktop master-detail affiancato, pulsante esplicito
    "Conferma" su assegnazioni `auto`, salvataggio selettivo dei soli campi
    modificati, ripristino automatico in "Da smistare" dei video di liste
    tombstonate, contatori `unwatched`/`hidden` corretti, ordinamento `oldest`
    per `wl_position`, raggruppamento in un solo segmento `.jsonl` per batch,
    I/O SAF Android su executor in background e test di ripristino da zero.
  - Documentazione aggiornata: `README.md`, `ARCHITECTURE.md` (con diagrammi
    Mermaid), `SYNC_SPEC.md`, `DECISIONS.md`, `OPEN_QUESTIONS.md`, `RUNBOOK.md`,
    `RCLONE_SETUP.md`, `ANDROID_SYNC.md`, `PRIVACY.md` e `PROJECT.md`.
- **Verifiche eseguite (offline):**
  - `make test`: **62 passati** (`python3 -m compileall -q worker/src worker/tests`
    pulito; validazione `jsonschema` Draft 2020-12 su 9/9 fixture; `bash -n`
    sugli script).
  - `cd app && flutter analyze --no-pub`: **0 problemi**.
  - `cd app && flutter test --no-pub`: **37 passati**.
- **Non eseguito / rimandato (richiede approvazione, rete o dispositivo):**
  - Build nativa Linux desktop (`sudo apt install clang libgtk-3-dev` poi
    `flutter build linux`).
  - Build nativa Android (`cmdline-tools`, `flutter doctor --android-licenses`,
    prima build online Gradle) e prova SAF/YouTube su telefono reale.
  - Download reale `ollama pull embeddinggemma`, ingest Watch Later reale con
    cookie utente, configurazione rclone e installazione timer systemd.
  - Snapshot/compattazione del journal (specificato in `SYNC_SPEC.md` sez. 8).

