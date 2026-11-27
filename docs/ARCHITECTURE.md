# Architettura

## Panoramica dei componenti

- `worker/`: CLI Python per ingest (`yt-dlp` opt-in, Takeout, URL/ID), arricchimento
  riprendibile, embedding locali (**EmbeddingGemma** via Ollama o Sentence-Transformers),
  clustering `discover` (con naming LLM locale opt-in via Ollama), classificazione
  centroidi/k-NN e valutazione leave-one-out. SQLite, coda e vettori restano locali.
- `app/`: client Flutter unico per **Android** e **Linux desktop** con database SQLite
  locale (`drift`), implementazione condivisa del journal/merge in Dart, layout adattivo
  (NavigationRail + pannello dettaglio affiancato su desktop; barra inferiore + dialoghi
  su telefono), gestione proposte `discover`, Share Target Android con oEmbed opzionale
  e trasporto SAF via `MethodChannel` Kotlin.
- `spec/` e [SYNC_SPEC.md](SYNC_SPEC.md): contratto normativo v1 (JSON Schema 2020-12
  e 9 fixture condivise `case-01`–`case-09` verificate sia in Python sia in Dart).
- `scripts/` e `worker/src/wlsorter/sync.py`: sincronizzazione copy-only verso Google
  Drive tramite `rclone copy --ignore-existing` con allowlist protocollare, lock `flock`,
  `--dry-run` e timer utente `systemd`.

## Flusso di sincronizzazione multi-dispositivo

```mermaid
flowchart LR
    subgraph Ubuntu["PC Ubuntu"]
        W["Worker Python (pc-worker)\nSQLite + Embedding cache"]
        A["App Flutter Linux (pc-app)\nSQLite locale Drift"]
        SR["SYNC_ROOT (~/YTLibrarySync)\ndevices/pc-worker/\ndevices/pc-app/\ndevices/phone/ (solo lettura)"]
        W -->|scrive segmenti .jsonl| SR
        A <-->|legge tutti / scrive propri .jsonl| SR
    end

    GD[("Google Drive\ngdrive:YTLibrary\n(solo file journal immutabili)")]

    subgraph Android["Telefono Android"]
        RC["App rclone (copy-only)\no Termux"]
        SAF["Cartella locale (SAF)"]
        P["App Flutter Android (phone)\nSQLite locale Drift"]
        RC <-->|copy --ignore-existing| SAF
        SAF <-->|MethodChannel SAF| P
    end

    SR -->|push devices/pc-*| GD
    GD -->|pull altri device| SR
    GD <-->|copy additiva| RC
```

## Flusso di ingest ed enrichment

```mermaid
flowchart TD
    WL["Watch Later privata\nyt-dlp (opt-in + cookie utente)"] --> ING["wlsorter ingest"]
    TO["Google Takeout CSV/JSON"] --> ING
    IDS["URL / ID singoli"] --> ING
    SH["Share Target Android\n(+ oEmbed facoltativo)"] --> APPJ["Journal devices/phone/"]

    ING -->|operazioni video + video_state| WJ["Journal devices/pc-worker/"]
    APPJ -->|sync + read-journal| Q["Coda enrichment_jobs\n(SQLite locale worker)"]
    WJ --> Q
    Q -->|wlsorter enrich\nrate limit + backoff + riprendibile| YT["yt-dlp metadati singolo video"]
    YT -->|aggiorna titolo, canale, durata, descrizione| WJ
```

## Flusso di embedding, scoperta e assegnazione

```mermaid
flowchart TD
    DB["Stato materializzato locale\n(video, liste, video_state)"] --> EMB["wlsorter embed\nEmbeddingGemma (Ollama / ST)\ncache per text_hash + dim + prompt"]
    EMB --> DISC["wlsorter discover\nk-means + silhouette (k=2..8)\n(+ naming Ollama opt-in)"]
    DISC -->|operazioni entity=proposal| J["Journal devices/pc-worker/"]
    J -->|sync| APP["App Flutter: Gestione liste\nProposte di discover"]
    APP -->|Crea lista / Ignora\nsenza toccare scelte manuali| AJ["Journal client\n(list + proposal=accepted + manual)"]

    EMB --> ASS["wlsorter assign\ncentroidi manuali + peso descrizione\no k-NN pesato (soglie τ, δ)"]
    ASS -->|source=auto + score + top-3 suggestions\nmai sovrascrive manual| J
    EMB --> EVAL["wlsorter evaluate\nleave-one-out su scelte manuali"]
```

## Confini dei dati

```text
Database SQLite          SYNC_ROOT                         Google Drive
locale, non copiato       format.json                       format.json
embedding cache           devices/<id>/meta.json            devices/<id>/meta.json
queue locale              devices/<id>/journal/*.jsonl      devices/<id>/journal/*.jsonl
```

`SYNC_ROOT` deve restare fuori dal repository e il database SQLite deve restare fuori
da entrambi. Ogni dispositivo scrive solo nella propria cartella `devices/<DEVICE_ID>/`
usando segmenti temporanei `.part` rinominati atomicamente in `.jsonl`. Nessun file
`.sqlite` viene mai copiato su Drive e nessuna operazione rclone cancella dati.
