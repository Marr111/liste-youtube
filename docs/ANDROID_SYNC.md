# Sincronizzazione Android

L'app Flutter Android implementa l'accesso a una cartella tramite SAF, ma
build nativa e compatibilità dei provider non sono ancora verificate su
dispositivo. L'app non si connette direttamente a Google Drive: un trasporto
esterno deve mantenere aggiornata la cartella locale. Questa guida resta
un'alternativa manuale e non presume nomi o schermate correnti di Round Sync o
RCX.

## Cartella e direzioni

Usa una cartella locale dedicata a `YTLibrary`, selezionata tramite il
Storage Access Framework (SAF) e un permesso persistente. Non concedere permessi
di archiviazione ampi se non necessari.

Configura due attività distinte nell'app rclone scelta:

- **Pull:** copia `gdrive:YTLibrary` nella cartella Android, senza sovrascrivere
  o cancellare file locali esistenti. Escludi `devices/phone/**` dal pull.
- **Push:** copia soltanto la sottocartella locale `devices/phone/` verso
  `gdrive:YTLibrary/devices/phone/`, senza eliminare o sovrascrivere file.

Entrambe le direzioni devono avere semantica additiva copy ed escludere
`*.part`. Se l'app non offre copie additive sicure o propone solo modalità che
possono cancellare file, non usarla con questa cartella. Ogni device scrive nel
proprio journal; gli altri sono letti e copiati, non modificati.

Round Sync e RCX sono esempi da valutare, non una raccomandazione verificata:
disponibilità, manutenzione, permessi SAF e opzioni di copia possono cambiare.
Prima dell'uso, verifica le funzioni nell'app corrente e fai una prova su una
cartella temporanea non contenente dati reali.

## Alternativa Termux

È possibile valutare Termux con rclone e script dedicati, configurando lo stesso
remote e le stesse due direzioni copy. La configurazione OAuth resta nel
perimetro privato di rclone; non copiarla nell'app o nel repository. Anche in
questo caso i test del progetto non eseguono rclone.

## Trasporto SAF dell'app

L'app seleziona la cartella con `ACTION_OPEN_DOCUMENT_TREE`, conserva il
permesso SAF e legge/scrive solo file protocollo quando l'utente sceglie
“Sincronizza ora”. I segmenti vengono prima scritti in `.part` e poi rinominati;
se il provider non supporta la rinomina l'operazione fallisce esplicitamente.
Non avvia trasferimenti verso Drive. La compatibilità SAF reale resta da
verificare su dispositivo; fino ad allora usa solo una cartella temporanea non
contenente dati reali.
