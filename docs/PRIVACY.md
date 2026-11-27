# Privacy e dati locali

## Dove sono i dati

- Il database SQLite, la coda di arricchimento, gli embedding e le proposte di
  clustering restano nel percorso dati locale del worker.
- L'app Flutter mantiene database e preferenze nell'area privata del sistema;
  la sincronizzazione copia solo file del journal e non il database SQLite.
  Il backup JSON esporta operazioni che possono contenere titoli, canali,
  note e assegnazioni.
- `SYNC_ROOT` contiene `format.json`, metadati non sensibili del dispositivo e
  segmenti journal immutabili. Il database SQLite e la cache di embedding non
  vengono sincronizzati.
- Google Drive riceve solo file di protocollo tramite rclone copy. Le unità
  mobili leggono e scrivono la propria cartella `devices/<DEVICE_ID>/`.
- `wlsorter export` produce un dump locale: può contenere titoli, canali,
  descrizioni, note e assegnazioni; custodiscilo come un backup privato.

## Cookie e credenziali

Il progetto non memorizza né legge automaticamente cookie, token o chiavi.
yt-dlp usa cookie solo quando l'utente avvia esplicitamente un comando e
seleziona un browser o un file tramite `WLSORTER_COOKIES_FILE`. Il contenuto
non viene copiato nel repository o nel journal.

Il token OAuth di rclone rimane nella configurazione privata dell'utente; il
progetto non legge né modifica quel file. Proteggilo con permessi `0600` e non
condividerlo. Non inserire segreti nei file di configurazione del progetto,
negli issue o nei log condivisi.

## Rete e modello

`doctor`, i test e il trasporto simulato sono offline. yt-dlp contatta YouTube
solo su richiesta o quando l'utente abilita l'ingest programmato. Quando
l'utente condivide un singolo nuovo link con l'app, questa
può richiedere il titolo all'endpoint pubblico oEmbed di YouTube: invia solo
l'URL pubblico del video, senza credenziali, con timeout di due secondi e
redirect disabilitati. Se la richiesta fallisce, il video resta importato con
ID e miniatura; i testi con più video non attivano richieste oEmbed. Le
miniature visibili sono caricate da `i.ytimg.com`; l'apertura del video avvia
YouTube o il browser solo su richiesta dell'utente.
L'embedder Ollama accetta solo HTTP loopback e non segue redirect. Non è stato
configurato alcun servizio di embedding remoto. Il backend
Sentence-Transformers può scaricare un modello quando viene avviato
esplicitamente; l'utente deve verificare e accettare la licenza Gemma e
gestire autonomamente l'eventuale token.

La cartella Drive contiene identificativi video YouTube e metadati associati:
considerali dati personali anche se non include i video stessi. La cancellazione
nel catalogo è una tombstone logica; il worker non cancella la Watch Later
reale e non rimuove journal sincronizzati.
