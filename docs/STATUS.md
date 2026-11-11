# Stato del progetto

Aggiornare questo documento alla fine di ogni fase, distinguendo ciò che è
verificato da ciò che è soltanto scritto.

## Stato corrente

- Fase completata: 0 — Fondamenta.
- Checkout: branch `marr111-implementa-specifica-progetto`, derivato da `main`.
- Specifica di riferimento: prompt allegato letto integralmente.
- Path applicato: checkout registrato con trattino; nessun accesso alla cartella
  esterna con spazio.

## Fasi

| Fase | Stato | Note |
|---|---|---|
| 0 — Fondamenta | Completata | Specifica di merge, schema JSON, 8 coppie di fixture, piano, decisioni e Makefile aggiunti |
| 1 — Core worker | Non iniziata | |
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

## Fase 0 — verifiche e ripresa

- **Scritto e verificato:** JSON Schema 2020-12 analizzato; tutte le fixture
  leggibili; operazioni v1 validate con `jsonschema`; la fixture corrotta
  contiene esattamente una riga non valida.
- **Non verificato:** implementazioni Python e Dart del merge, non ancora
  realizzate; test `make test` e `make lint` richiedono le fasi successive.
- **Comando di controllo eseguito:** script Python inline che ha validato
  `spec/journal.schema.json` e tutte le 8 coppie in `spec/fixtures/`.
- **Prossima fase:** Fase 1, database SQLite locale, HLC, journal append-only,
  merge idempotente/commutativo e CLI minima. Usare le fixture come contratto.
- **Vincoli invariati:** nessun comando rclone è stato eseguito e nessun dato
  reale o segreto è stato letto.

