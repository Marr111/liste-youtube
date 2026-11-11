# Configurazione di rclone

Questa guida prepara il remote a caricare e scaricare i journal immutabili.
Gli script del progetto usano `rclone lsd` solo per il controllo preliminare e
`rclone copy` con `--ignore-existing` per i trasferimenti. Non usano modalità
che eliminano o rinominano file.

## Remote Google Drive

1. Installa rclone seguendo la documentazione ufficiale per Ubuntu; il progetto
   non installa pacchetti di sistema.
2. Sul primo dispositivo avvia `rclone config` e crea un remote chiamato
   `gdrive` di tipo Google Drive. Non inserire mai il file di configurazione
   nel repository. Proteggi la configurazione locale con permessi `0600`.
3. Per ridurre le quote condivise, è consigliato un `client_id` e
   `client_secret` OAuth personali, creati in un progetto Google Cloud con
   Drive API abilitata. Usa lo stesso client OAuth su tutti i dispositivi; i
   token restano nella configurazione rclone di ciascun dispositivo.
4. Lo scope `drive.file` è la scelta a privilegi minimi, ma rclone vede solo i
   file creati o aperti dalla stessa applicazione OAuth. Per una cartella
   preesistente può servire lo scope `drive` insieme al `root_folder_id`
   dell'utente: concede accesso più ampio e va scelto consapevolmente.
5. Verifica manualmente che il remote sia raggiungibile e che la cartella
   `YTLibrary` sia quella prevista, usando i comandi di sola lettura
   `rclone lsd gdrive:YTLibrary` e `rclone ls gdrive:YTLibrary`.
   Crea la cartella `YTLibrary` dall'interfaccia di Drive se non esiste.
6. Configura allo stesso modo gli altri dispositivi, mantenendo lo stesso nome
   remote, remote path e client OAuth. Non condividere il database SQLite.

## Prova e uso degli script

Inizializza il worker e assicurati che `SYNC_ROOT` esista fuori dal repository
e fuori dal database locale. Prima della prima esecuzione trasferisci solo in
modalità di prova:

```bash
scripts/rclone-pull.sh --dry-run
scripts/rclone-push.sh --dry-run
scripts/sync.sh --dry-run
```

Controlla remote, esclusioni e log in `SYNC_ROOT/.logs/`. Quando la prova è
stata esaminata, l'utente può avviare `scripts/sync.sh` per eseguire pull,
worker e push. Gli script verificano che `SYNC_ROOT` esista, interrogano il
remote in sola lettura prima del trasferimento, usano un lock `flock` e
scrivono solo con `copy --ignore-existing`. Il pull esclude il journal del
dispositivo corrente e i file `*.part`; il push invia solo
`devices/<DEVICE_ID>/`. Il riepilogo rclone è scritto nel log con timestamp.

Il primo trasferimento di prova può essere ripetuto senza sovrascrivere i file
esistenti. Se si sospetta un problema, interrompi il timer, conserva una copia
locale della cartella `YTLibrary` e ispeziona i log e i segmenti; non cancellare
né rinominare journal remoti. Per ricostruire il database locale, inizializza
un database vuoto, scarica la cartella con il pull e usa `wlsorter read-journal`.

## Timer utente

Con worker e wrapper installati nella `.venv` del repository, puoi installare
il timer senza `sudo`:

```bash
scripts/install-systemd-timer.sh
systemctl --user status wlsorter-sync.timer
systemctl --user list-timers wlsorter-sync.timer
```

Il timer esegue pull → `wlsorter run-once` → push ogni 15 minuti e recupera
un'esecuzione persa con `Persistent=true`. L'installer scrive le unità in
`~/.config/systemd/user/`; non è stato eseguito durante lo sviluppo.

## Riferimenti

- Documentazione ufficiale rclone: https://rclone.org/drive/
- Filtri e trasferimenti: https://rclone.org/filtering/
- Scope Google Drive e `root_folder_id`: https://rclone.org/drive/#drive-scope
