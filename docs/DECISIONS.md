# Decisioni

1. **Checkout corretto** — Il repository registrato è quello nel percorso con
   trattino `/home/matteo/me/liste-youtube`; la directory omonima con spazio è
   esterna al progetto e non va modificata. Scartata la path letterale del
   prompt perché la registrazione del repository identifica univocamente il
   checkout di lavoro.
2. **Una lista per video in v1** — `video_state.list_id` è singolo o nullo.
   Rimandati i molti-a-molti: complicano conflitti, UI e merge senza essere
   necessari al primo rilascio.
3. **Assegnazione come registro atomico** — Per `video_state`, `list_id`,
   `source`, `score` e `suggestions` costituiscono un solo registro di
   assegnazione. Si evita che operazioni concorrenti producano combinazioni
   incoerenti (ad esempio lista manuale con sorgente automatica).
4. **Tombstone persistenti** — Le cancellazioni sono campi `deleted: true`;
   nessuna sincronizzazione elimina file o righe. Le tombstone non si rimuovono
   finché non esiste un protocollo di snapshot con garanzie di convergenza.
5. **Nessun database condiviso** — SQLite è locale a ciascun dispositivo; su
   Drive si copiano solo segmenti journal sigillati e immutabili.
6. **Trasporto iniziale a cartelle** — `FolderTransport` è il confine tra il
   core e i file che un trasporto esterno mantiene allineati. I test useranno
   solo copie locali temporanee; non verrà eseguito alcun comando rclone.
7. **Embedding e ingest sono opt-in** — Nessun cookie, token o credenziale è
   letto dal repository; niente rete o download di modelli nei test. La parte
   core funziona con metadati sintetici e embedder deterministici.
8. **App Flutter condizionata alla toolchain** — L'implementazione parte solo
   quando SDK e dipendenze sono disponibili e verificabili. Flutter/Dart sono
   ora presenti, le dipendenze Pub sono fissate nel lockfile e il codice app
   supera test/analisi; i build nativi restano bloccati dalle dipendenze di
   sistema/Gradle mancanti nell'ambiente offline.
9. **Schema JSON Schema 2020-12** — Il formato v1 usa tipi e vincoli
   interoperabili; il lettore tratta separatamente versioni future e non deve
   bloccarsi per una singola riga sconosciuta.
10. **Clock skew** — Il clock fisico di un'operazione locale è limitato a non
    oltre cinque minuti nel futuro. I lettori non alterano timestamp remoti,
    preservando merge deterministico; un timestamp remoto oltre tale soglia è
    accettato per convergenza ma segnalato come anomalia. Un futuro protocollo
    di quarantena richiederebbe una regola comune e deterministica.
11. **Accesso Android alla cartella** — L'app usa Storage Access Framework
    (SAF) tramite MethodChannel Kotlin con `ACTION_OPEN_DOCUMENT_TREE`,
    `DocumentsContract` e permesso URI persistente, senza permessi storage
    ampi né dipendenza AndroidX `DocumentFile`. Per i segmenti immutabili
    scrive un `.part` e lo rinomina; se il provider non supporta la rinomina,
    segnala errore e lascia il temporaneo senza dichiarare il commit. Il
    backup usa `ACTION_CREATE_DOCUMENT`. La compatibilità effettiva dei
    provider resta da verificare su dispositivo.
12. **Più sorgenti di ingest** — Takeout e ID/URL sono ingressi di fallback;
    yt-dlp resta l'ingest previsto per Watch Later privata. L'import non
    rimuove elementi dal catalogo quando spariscono dalla playlist YouTube.
13. **Test d'ingest senza rete** — L'API yt-dlp è caricata solo al momento del
    comando e i test la sostituiscono con un doppio. `yt-dlp` è opzionale e non
    è stato aggiunto a `uv.lock`, perché non è stato consentito scaricare
    dipendenze durante il lavoro offline.
14. **Embedding, proposte interoperabili e naming locale** — La cache usa testo,
    modello, dimensione e formato prompt come chiave logica; i vettori sono
    normalizzati. Ollama è limitato a HTTP loopback e i redirect sono
    disabilitati. Gli assignment automatici entrano nel journal v1 con priorità
    inferiore ai manuali; i centroidi supportano il blending configurabile con
    la descrizione della lista (`description_weight`). Le proposte `discover`
    vengono emesse nel journal come entità `proposal` (ID ULID, deduplicate per
    `signature`, fixture condivisa `case-09`) così i client Flutter possono
    mostrarle, accettarle (creando lista e assegnando solo video non già
    manuali) o ignorarle via LWW. Il naming tramite LLM locale Ollama è opt-in
    (`--llm-model` o `discovery.llm_naming`) con fallback automatico alle parole
    chiave. I test usano vettori e namer finti.
15. **Sync copy-only** — Il wrapper Python verifica il remote con `lsd` (sola
    lettura) e trasferisce soltanto `format.json`, `meta.json` e segmenti
    `.jsonl` con `copy --ignore-existing`; i database e gli altri file non
    rientrano nella allowlist. Gli script serializzano le esecuzioni con
    `flock`; il timer usa `OnCalendar` così `Persistent=true` recupera gli
    avvii persi. Test e integrazione a tre dispositivi usano copie locali e
    wrapper finti, senza invocare rclone.
16. **Backup applicativo** — Il backup esporta un JSON canonico delle
    operazioni del journal; non copia il database SQLite né embedding/cache.
    Linux usa il selettore file e Android `ACTION_CREATE_DOCUMENT`, così
    l'utente sceglie esplicitamente la destinazione.
17. **oEmbed facoltativo** — Per un singolo nuovo video condiviso, l'app può
    chiedere il titolo all'endpoint pubblico YouTube oEmbed, con timeout di due
    secondi, risposta limitata e redirect disabilitati. Le richieste non
    includono credenziali; fallimenti lasciano valido l'import minimo. Per
    evitare richieste a raffica, i messaggi con più video non interrogano
    oEmbed. I test usano risposte sintetiche e non accedono alla rete.
18. **Liste eliminate e segmenti batch in Flutter** — Quando una lista riceve la
    tombstone `deleted: true`, le query di "Da smistare" trattano i video il cui
    `list_id` punta a una lista eliminata come non assegnati senza emettere
    mutazioni distruttive, garantendo convergenza anche in caso di conflitti
    concorrenti. Il client Flutter raggruppa le operazioni di un batch
    (`commitOperations`) in un unico segmento `.jsonl` multi-riga e sposta le
    operazioni I/O SAF Android su un executor dedicato fuori dal main thread.

