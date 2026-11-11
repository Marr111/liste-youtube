# Architettura

```text
yt-dlp (opt-in) ──> worker Python ──> SQLite locale
                           │               │
                           └── journal immutabili in SYNC_ROOT
                                      │
                              rclone copy only
                                      │
                          Google Drive / YTLibrary
                                      │
                         copie additive degli altri device
```

## Componenti

- `worker/`: CLI per ingest, metadati, merge, embedding, assegnazione e
  clustering. SQLite e vettori sono locali. yt-dlp è caricato solo dai comandi
  che lo richiedono; l'ingest della Watch Later in `run-once` è disabilitato
  per default.
- `spec/` e `docs/SYNC_SPEC.md`: formato condiviso v1. Ogni device scrive
  esclusivamente in `devices/<DEVICE_ID>/`; operazioni e segmenti sono
  append-only.
- `scripts/` e `worker/src/wlsorter/sync.py`: controllo read-only del remote,
  copia pull degli altri dispositivi e push della sola directory del writer.
  La allowlist del wrapper esclude database SQLite, file arbitrari e `.part`.
- `FolderTransport`: copia additiva di file protocollo per test offline e
  simulazioni locali.
- `app/`: non ancora presente. Le fasi Flutter sono rimandate; vedere
  `docs/STATUS.md`.

## Confini dei dati

```text
Database SQLite          SYNC_ROOT                         Drive
locale, non copiato       format.json                       format.json
embedding cache           devices/<id>/meta.json            devices/<id>/meta.json
queue e proposte           devices/<id>/journal/*.jsonl      devices/<id>/journal/*.jsonl
```

`SYNC_ROOT` deve restare fuori dal repository e il database deve restare fuori
da entrambi. L'importazione legge journal `.jsonl` sigillati; segmenti `.part`
e righe finali incomplete non si considerano complete. Nessun tombstone o
segmento viene eliminato automaticamente.

## Pipeline automatica

`scripts/sync.sh` acquisisce il lock, esegue pull, lancia
`wlsorter run-once` e infine prova il push. Se il worker fallisce, il push viene
comunque tentato per non trattenere lavoro locale già scritto nei journal.
`--dry-run` prova pull e push senza eseguire il worker. Il timer systemd è
facoltativo e usa `OnCalendar` ogni 15 minuti con `Persistent=true`.

I test di trasporto simulano tre dispositivi con cartelle locali; nessun test
usa rclone o accede a Drive.
