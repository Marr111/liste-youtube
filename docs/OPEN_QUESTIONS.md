# Domande aperte

1. Quale nome visualizzato e quale piattaforma associare ai dispositivi
   `pc-worker`, `pc-app` e `phone`? Il core userà questi ID predefiniti senza
   registrarli sul Drive; l'utente potrà modificarli in configurazione locale.
2. Quale applicazione Android per rclone (Round Sync o RCX) è disponibile e
   preferita sul telefono? Le schermate e le opzioni correnti non sono state
   verificate; la guida non presume etichette o procedure specifiche.
3. Il flusso per EmbeddingGemma richiede all'utente di scegliere/accettare una
   licenza del modello e predisporre Ollama oppure Hugging Face? Nessun token è
   richiesto o raccolto dal progetto.
4. Per il client Android, quale plugin SAF compatibile con Flutter 3.41.6 è
   mantenuto? La toolchain è presente; il plugin non è stato scelto né
   verificato offline.
5. La model card pubblica di EmbeddingGemma e la documentazione pubblica di
   Ollama `/api/embed` sono state consultate; non sono stati verificati
   installazione, disponibilità o licenza del modello nel sistema dell'utente.
   Prima dell'inferenza reale occorre predisporre esplicitamente il backend e
   accettare gli eventuali termini del modello.
6. Flutter 3.41.6 e Dart 3.11.4 sono presenti nella cache SDK locale; anche
   `flutter_test` è incluso nell'SDK. Il precedente controllo versione era
   stato lanciato con HOME temporanea e si è bloccato tentando di creare un
   archivio SDK, probabilmente per la cache diversa risolta dal launcher Snap.
   Drift non risulta nella cache Pub standard ispezionata; il plugin SAF non è
   ancora stato selezionato. Nessun pacchetto è stato installato. Prima della
   Fase 5 occorre scegliere e verificare offline queste dipendenze, senza
   concedere permessi storage ampi su Android.

