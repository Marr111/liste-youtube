# Piano di lavoro

## Obiettivo

Costruire un gestore local-first della Watch Later di YouTube, con worker Python
offline, journal immutabili sincronizzabili e app Flutter quando l'ambiente lo
consente. Il checkout registrato usa il percorso con trattino
`/home/matteo/me/liste-youtube`; la cartella esterna con spazio non fa parte del
lavoro e non verrà modificata.

## Fasi

| Fase | Obiettivo | Verifica prevista |
|---|---|---|
| 0 — Fondamenta | Piano, decisioni, specifica journal, schema, fixture e Makefile | Convalida JSON e fixture |
| 1 — Core worker | SQLite locale, HLC, journal atomico, merge deterministico e CLI essenziale | Test offline e ripristino da journal |
| 2 — Ingest | Parser URL/Takeout e integrazione yt-dlp senza memorizzare credenziali | Input sintetici e yt-dlp simulato |
| 3 — Classificazione | Interfaccia embedding, assegnazione e valutazione con vettori finti | Test offline deterministici |
| 4 — Sincronizzazione | Script copy-only, timer utente e trasporto locale simulato | Test su directory temporanee |
| 5 — App base | Flutter, persistenza, journal condiviso, schermate essenziali | `flutter analyze` e test |
| 6 — App completa | Condivisione, filtri, impostazioni, sync e backup | Test Flutter |
| 7 — Rifinitura | Guide d'uso, privacy, troubleshooting e stato finale | Verifiche end-to-end non distruttive |

Le fasi successive si affrontano soltanto dopo aver completato e registrato le
precedenti. Se l'ambiente non consente una parte, la si lascia documentata come
non verificata o rimandata, senza simulare un'accettazione.

## Rischi e limiti

- Il protocollo di merge deve essere identico in Python e Dart; le fixture
  condivise sono il contratto verificabile.
- Il journal è append-only: non condividere mai database SQLite e non cancellare
  dati sincronizzati.
- yt-dlp e l'autenticazione YouTube possono cambiare; l'ingest di rete sarà
  opt-in e non verrà eseguito nei test.
- EmbeddingGemma può richiedere download, licenza/token o un servizio locale.
  Nessun modello verrà scaricato: i test useranno vettori sintetici.
- Non eseguire comandi rclone di configurazione o trasferimento in questo task.
  Gli script accetteranno solo copie additive e i test useranno directory locali
  temporanee.
- Flutter/Dart, rclone e strumenti di lint potrebbero non essere disponibili. Lo
  stato distinguerà le verifiche eseguite da quelle non eseguite.

## Decisioni aperte

Le decisioni di implementazione prese per procedere sono registrate in
`DECISIONS.md`. Le domande che necessitano davvero dell'utente saranno elencate
in `OPEN_QUESTIONS.md`; non si inseriranno segreti o credenziali nei file del
progetto.
