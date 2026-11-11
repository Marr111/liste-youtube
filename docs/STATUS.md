# Stato del progetto

Aggiornare questo documento alla fine di ogni fase, distinguendo ciò che è
verificato da ciò che è soltanto scritto.

## Stato corrente

- Fasi completate: 0 — Fondamenta; 1 — Core worker offline.
- Checkout: branch `marr111-implementa-specifica-progetto`, derivato da `main`.
- Specifica di riferimento: prompt allegato letto integralmente.
- Path applicato: checkout registrato con trattino; nessun accesso alla cartella
  esterna con spazio.

## Fasi

| Fase | Stato | Note |
|---|---|---|
| 0 — Fondamenta | Completata | Specifica di merge, schema JSON, 8 coppie di fixture, piano, decisioni e Makefile aggiunti |
| 1 — Core worker | Completata | SQLite locale, HLC, journal append-only, merge LWW e CLI essenziale |
| 2 — Ingest | Non iniziata | |
| 3 — Embedding/categorizzazione | Non iniziata | |
| 4 — Sync Ubuntu | Non iniziata | Nessun comando rclone eseguito |
| 5 — App base Flutter | Non iniziata | Toolchain da verificare |
| 6 — App completa | Non iniziata | |
| 7 — Rifinitura | Non iniziata | |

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
- **Non verificato:** implementazioni Python e Dart del merge, non ancora
  realizzate; test `make test` e `make lint` richiedono le fasi successive.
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

