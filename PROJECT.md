# Liste YouTube

## Nome & Descrizione del Progetto
**Liste YouTube** (`Marr111/liste-youtube`) è un'applicazione personale local-first, gratuita e indipendente per importare la Watch Later privata di YouTube (e singoli link), organizzare migliaia di video in liste manuali o semantiche e consultarli su Ubuntu e Android. Non modifica la Watch Later reale né elimina video da YouTube.

## Livello dell'Utente & Preferenze
- **Profilo**: studente di ingegneria elettronica, a proprio agio con Linux e programmazione.
- **Lingua**: interfaccia utente e documentazione in italiano; codice, identificatori, commenti e commit in inglese.
- **Principi**: soluzioni semplici, affidabili e verificabili; zero servizi cloud a pagamento; rispetto rigoroso della privacy (nessun cookie, token o segreto salvato nel repository); il lavoro manuale dell'utente prevale sempre sulle assegnazioni automatiche.

## Visione Generale & Obiettivi Principali
1. Importare in modo incrementale e riprendibile la Watch Later privata (via `yt-dlp`) e fallback locali (Takeout, URL/ID, share target Android).
2. Classificare e proporre liste tramite embedding semantici locali (**EmbeddingGemma** su CPU, preferibilmente via Ollama, con opzione LLM locale per il naming dei cluster).
3. Sincronizzare più dispositivi (`pc-worker`, `pc-app`, `phone`) tramite **Google Drive + `rclone copy --ignore-existing`** usando esclusivamente journal JSONL immutabili per dispositivo (`devices/<DEVICE_ID>/`) e merge deterministico LWW/HLC, senza mai condividere file SQLite.
4. Offrire un client fluido Android + Linux Desktop per sfogliare, filtrare, smistare in blocco e aprire i video nell'app ufficiale YouTube o nel browser.

## Stack Tecnologico & Struttura
- **Protocollo condiviso (`spec/`)**: JSON Schema 2020-12 (`journal.schema.json`) e fixture LWW condivise tra Python e Dart.
- **Worker CLI (`worker/`)**: Python 3.11+, SQLite locale (LWW + FTS5), `yt-dlp` opt-in, embedder `Ollama` / `sentence-transformers`, clustering k-means, classificazione centroidi/k-NN e valutazione LOO.
- **Client UI (`app/`)**: Flutter + Dart (Android `minSdk` 26 + Linux Desktop), database locale Drift/SQLite, Storage Access Framework (SAF) via `MethodChannel` Kotlin, Share Target Android e oEmbed opzionale.
- **Sincronizzazione (`scripts/`)**: script Bash copy-only con `flock`, wrapper Python con allowlist protocollare e timer utente `systemd`.
- **Documentazione (`docs/`)**: architettura, specifica sync, piano, decisioni, stato, privacy, setup rclone/Android e runbook.
