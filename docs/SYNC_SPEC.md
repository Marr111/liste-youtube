# Specifica del journal e del merge (v1)

Questa è la fonte normativa condivisa per le implementazioni Python e Dart. I
file JSONL sono append-only; il database SQLite è una proiezione locale
ricostruibile. Non copiare mai un database SQLite su Drive.

## 1. Struttura su disco

```text
YTLibrary/
  format.json                         # {"format_version": 1}
  devices/<device-id>/
    meta.json                         # descrizione non sensibile del dispositivo
    journal/YYYY-MM/<ULID>.jsonl      # segmento sigillato e immutabile
snapshots/                            # riservato a una fase futura
```

Il client scrive esclusivamente in `devices/<proprio-device-id>/`. Un segmento
viene creato come `<ULID>.jsonl.part`, scritto e sincronizzato su disco, quindi
rinominato atomicamente in `.jsonl` nella stessa directory. I `.part` non si
leggono né si copiano. Un segmento sigillato non viene mai riaperto o modificato.
Il trasporto usa solo copie additive (`copy --ignore-existing`); non cancella o
rinomina file remoti.

`format.json` è creato solo quando manca e non contiene segreti. `meta.json` non
contiene credenziali, cookie o token. Per il ripristino basta una copia della
cartella YTLibrary: si importa ogni segmento valido in un database locale nuovo.

## 2. Operazione JSON

Ogni riga è un oggetto JSON UTF-8 indipendente, seguito da LF:

```json
{"v":1,"op":"01J00000000000000000000001","dev":"phone","hlc":"0001731283200000-0000-phone","e":"video_state","id":"dQw4w9WgXcQ","f":{"list_id":"01J00000000000000000000002","source":"manual"}}
```

Campi obbligatori:

- `v`: versione intera positiva; la v1 è `1`.
- `op`: ULID univoco dell'operazione, chiave di deduplicazione.
- `dev`: ID stabile del dispositivo autore, limitato a caratteri ASCII sicuri.
- `hlc`: clock ibrido nel formato `PPPPPPPPPPPPPPPP-CCCC-DEVICE`, dove `P` è
  millisecondi Unix a 16 cifre e `C` è contatore a 4 cifre.
- `e`: entità `video`, `list`, `video_state` o `proposal`.
- `id`: ID YouTube per `video` e `video_state`; ULID per `list` e `proposal`.
- `f`: oggetto non vuoto di campi aggiornati. Un valore `null` è distinto
  dall'assenza del campo e rappresenta una cancellazione del valore del campo.

Le cancellazioni di entità sono tombstone (`deleted: true`), mai cancellazioni
fisiche. L'entità `proposal` trasporta le proposte di clustering generate da
`wlsorter discover` (`signature`, `suggested_name`, `description`, `size`,
`keywords`, `top_channels`, `representative_videos`, `video_ids`, `status` tra
`pending`/`accepted`/`dismissed`, `created_list_id`); i client aggiornano lo
stato tramite normali registri LWW senza mai sovrascrivere scelte manuali sui
video. Il JSON Schema in `spec/journal.schema.json` definisce i vincoli formali.

## 3. Identificatori e canonicalizzazione

- ID video: esattamente 11 caratteri `[A-Za-z0-9_-]`.
- ID lista e `op`: ULID Crockford maiuscolo di 26 caratteri; il primo carattere
  è `0`–`7`.
- ID dispositivo: 1–64 caratteri ASCII `[A-Za-z0-9_-]`.
- Il contenuto semantico dell'operazione è indipendente dall'ordine delle chiavi
  JSON. Gli scrittori serializzano UTF-8, chiavi ordinate lessicograficamente,
  separatori JSON compatti e un LF finale.
- Un `op` duplicato con payload identico si ignora. Lo stesso `op` con payload
  diverso è una collisione: si segnala e si ignorano entrambe le versioni
  ambigue; non si sceglie in base all'ordine di scansione.

## 4. HLC

Il confronto HLC è lessicografico byte per byte: larghezza fissa per millisecondi
e contatore, poi ID dispositivo ASCII. Per generare un clock locale:

1. `physical = max(wall_clock_ms, last_local_physical_ms)`; non usare un tempo
   locale oltre `wall_clock_ms + 300000`.
2. Se il physical resta quello dell'ultimo clock locale, incrementare il
   contatore; altrimenti azzerarlo.
3. Se il contatore supera `9999`, attendere il millisecondo successivo senza
   pubblicare un timestamp malformato.
4. Al primo clock locale dopo aver letto operazioni remote, scegliere un
   physical maggiore tra l'ora locale e il massimo physical osservato, entro il
   limite di skew locale. Se un clock remoto supera l'ora locale di oltre cinque
   minuti, loggare un avviso; non riscriverne il valore.

Gli orologi remoti sono dati firmati solo logicamente dal device ID, non
autenticati. Il limite di cinque minuti protegge la generazione locale da un
clock locale errato, ma non rifiuta timestamp remoti: rifiutarli in modo diverso
su dispositivi diversi romperebbe la convergenza. L'utente deve correggere
l'orologio del dispositivo che produce timestamp anomali.

## 5. Merge LWW e stato

La proiezione mantiene per ogni campo (o registro atomico) il valore e l'HLC del
vincitore. L'operazione viene applicata se il suo HLC è maggiore. A HLC uguale
vince la stessa operazione su ogni dispositivo perché il confronto include il
device ID; se due operazioni hanno identico HLC, il tie-break deterministico è
il maggiore `op` lessicografico.

Per `video_state`, `list_id`, `source`, `score` e `suggestions` sono un unico
registro **assignment**. Una scrittura che aggiorna uno di questi campi deve
fornire `source`; il registro sostituisce atomicamente solo i campi assignment
presenti nell'evento, azzerando `score`/`suggestions` quando una nuova scelta
manuale non li specifica. `source` accettati: `manual` o `auto`.

Regola di priorità dell'assignment:

1. `manual` prevale sempre su `auto`, a prescindere da HLC.
2. A parità di source, prevale la coppia maggiore `(hlc, op)`.
3. Un assignment `manual` può sostituire un `manual` precedente seguendo LWW;
   un assignment `auto` non può modificare un assignment manuale.

Gli altri campi di `video_state` (es. `watched`, `hidden`, `note`,
`last_opened_at`) e i campi `video`/`list` sono registri LWW indipendenti. Il
valore JSON `null` è un valore registrato, non equivale a omissione. `deleted`
è un campo booleano LWW e la tombstone non viene rimossa automaticamente.

La riduzione di tutti gli eventi validi è un massimo per registro sotto un ordine
totale deterministico. Dunque duplicati, ordine di scansione e raggruppamento in
segmenti non cambiano lo stato finale.

## 6. Lettura, errori e versioni

Scansionare ricorsivamente `devices/*/journal/YYYY-MM/*.jsonl` in ordine
lessicografico del percorso e poi della riga. È possibile saltare segmenti
segnalati come già applicati, ma gli `op` visti rimangono il criterio
autorevole di idempotenza.

- Un `.part` viene ignorato.
- JSON malformato, riga vuota o operazione che non rispetta lo schema: loggare
  percorso e numero riga, saltare solo quella riga e continuare.
- Versione `v` sconosciuta: warning e skip dell'operazione, non crash.
- Una directory non disponibile o un errore I/O interrompe la scansione con
  errore esplicito; non marcare i segmenti come applicati.
- Un segmento troncato non viene considerato completo se manca LF finale:
  ignora l'ultima riga incompleta e riprova al giro successivo.
- Un crash durante l'applicazione locale non deve marcare una riga come vista
  senza aver committato insieme la sua proiezione e la chiave `op`.

## 7. Stato canonico e fixture

Lo stato di test è serializzato come
`{"records":[{"entity":...,"id":...,"fields":{...}}]}`. Escludere metadati
locali (clock di lettura, file già visti), ordinare i record per
`(entity, id)` e le chiavi `fields` per nome. La codifica canonica è JSON UTF-8
compatto, senza escaping ASCII non necessario, con chiavi ordinate e LF finale.

Ogni `spec/fixtures/case-*.jsonl` ha il corrispondente
`case-*.expected.json`. Le 9 fixture (`case-01`–`case-09`) includono LWW,
parità, protezione manuale, tombstone, duplicati, ordine inverso, versione
ignota, riga corrotta e ciclo di vita delle proposte `discover`. Le
implementazioni Python e Dart devono produrre gli stessi byte canonici e
diagnostiche per righe ignorate.

## 8. Snapshot futuro

La v1 non legge né crea snapshot. Una futura versione potrà aggiungere un file
immutabile `snapshots/<ULID>.json` con `format_version`, watermark per device,
stato canonico e digest dei segmenti coperti. I client dovranno validare
integrità e compatibilità prima di usarlo; i segmenti originali non verranno
cancellati automaticamente. La regola per dispositivi offline da lungo tempo
va definita prima di abilitare la compattazione.

