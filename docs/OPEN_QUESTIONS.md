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
4. Per il client Android, quale plugin SAF compatibile con la versione Flutter
   installata è mantenuto? Da decidere solo dopo la verifica della toolchain e
   delle dipendenze disponibili.
5. La model card pubblica di EmbeddingGemma e la documentazione pubblica di
   Ollama `/api/embed` sono state consultate; non sono stati verificati
   installazione, disponibilità o licenza del modello nel sistema dell'utente.
   Prima dell'inferenza reale occorre predisporre esplicitamente il backend e
   accettare gli eventuali termini del modello.
6. Dart 3.11.4 è presente; il controllo versione Flutter ha tentato di creare
   un archivio SDK e si è bloccato, quindi la versione Flutter non è verificata.
   La disponibilità offline di Drift, `flutter_test` e di un plugin SAF
   mantenuto resta sconosciuta. Prima della Fase 5 occorre verificare le
   dipendenze senza concedere permessi storage ampi su Android.

