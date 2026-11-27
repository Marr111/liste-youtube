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
6. La build Android offline richiede `cmdline-tools` nell'Android SDK,
   l'accettazione delle licenze (`flutter doctor --android-licenses`) e la prima
   risoluzione online degli artefatti Gradle (`gradle-kotlin-dsl-plugins:5.2.0`,
   plugin Kotlin Gradle `2.0.21`, ecc.). Per la build Linux desktop mancano sul
   sistema solo `clang` e `libgtk-3-dev` (`sudo apt install clang libgtk-3-dev`).
   Non installare pacchetti senza autorizzazione; una volta installati,
   compilare le due piattaforme e provare SAF su dispositivo senza concedere
   permessi storage ampi.
7. L'endpoint oEmbed non è stato contattato durante le prove offline. La prima
   richiesta reale, quando viene condiviso un singolo nuovo video, dipende
   dalla disponibilità pubblica di YouTube; se fallisce l'import resta valido
   e il worker può completare i metadati. I messaggi con più URL non fanno
   richieste oEmbed per evitare traffico inatteso.
8. Il pannello desktop master-detail affiancato è implementato e coperto da
   widget test, ma resta da verificare visivamente su una build Linux nativa
   dopo l'installazione di `clang` e `libgtk-3-dev`.

