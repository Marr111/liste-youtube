# Liste YouTube

Client Flutter per Android e Linux. Usa SQLite locale (Drift) e il journal
condiviso v1; non sincronizza il database. Android accede alla cartella
condivisa tramite SAF e permesso persistente. Le dipendenze Dart sono fissate in
`pubspec.lock`.

## Verifica

Da questa directory, con Flutter 3.41.6 e Dart 3.11.4:

```sh
flutter pub get --offline
flutter analyze --no-pub
flutter test --no-pub
```

Il build Android richiede gli artefatti Gradle/Kotlin usati dal progetto. Il
build Linux richiede CMake, Ninja e GTK 3 (`gtk+-3.0`). Le prove sul provider
SAF richiedono un dispositivo Android; consulta `../docs/STATUS.md` per i
blocchi verificati dell'ambiente corrente.
