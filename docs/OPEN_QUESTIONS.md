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
4. Verificare su dispositivo Android quali provider SAF supportano la
   rinomina del segmento `.part` senza alterarne il contenuto. L'app usa un
   MethodChannel nativo e fallisce esplicitamente se la rinomina non è
   supportata.
5. La model card pubblica di EmbeddingGemma e la documentazione pubblica di
   Ollama `/api/embed` sono state consultate; non sono stati verificati
   installazione, disponibilità o licenza del modello nel sistema dell'utente.
   Prima dell'inferenza reale occorre predisporre esplicitamente il backend e
   accettare gli eventuali termini del modello.
6. La build Android offline richiede artefatti Gradle non presenti nella cache:
   `gradle-kotlin-dsl-plugins:5.2.0`, plugin e componenti Kotlin Gradle
   `2.0.21` e `gson:2.8.9` (fra gli altri). Flutter segnala inoltre `clang` e i
   file di sviluppo GTK 3 mancanti per la build Linux. Non installare pacchetti
   senza autorizzazione; quando le dipendenze saranno disponibili, compilare le
   due piattaforme e provare SAF su dispositivo senza concedere permessi storage
   ampi.
7. L'endpoint oEmbed non è stato contattato durante le prove offline. La prima
   richiesta reale, quando viene condiviso un singolo nuovo video, dipende
   dalla disponibilità pubblica di YouTube; se fallisce l'import resta valido
   e il worker può completare i metadati. I messaggi con più URL non fanno
   richieste oEmbed per evitare traffico inatteso.
8. La versione desktop usa una barra laterale ma apre il dettaglio video in un
   dialogo: il pannello master-detail affiancato della specifica non è ancora
   implementato. Non è stato provato il layout su un desktop reale.

