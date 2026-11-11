import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_controller.dart';
import 'features/library_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final controller = await AppController.create();
    runApp(ListeYoutubeApp(controller: controller));
  } catch (error, stackTrace) {
    developer.log(
      'Avvio dell’app non riuscito',
      name: 'liste_youtube.startup',
      error: error,
      stackTrace: stackTrace,
    );
    runApp(StartupFailure(error: error));
  }
}

class ListeYoutubeApp extends StatelessWidget {
  const ListeYoutubeApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => MaterialApp(
      title: 'Liste YouTube',
      debugShowCheckedModeBanner: false,
      locale: const Locale('it'),
      supportedLocales: const [Locale('it')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: controller.themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF536B8E),
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF9BB5DA),
          brightness: Brightness.dark,
        ),
      ),
      home: LibraryShell(controller: controller),
    ),
  );
}

class StartupFailure extends StatelessWidget {
  const StartupFailure({super.key, required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Liste YouTube',
    locale: const Locale('it'),
    supportedLocales: const [Locale('it')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(
      appBar: AppBar(title: const Text('Liste YouTube')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Non è stato possibile aprire il database locale.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              SelectableText(error.toString()),
            ],
          ),
        ),
      ),
    ),
  );
}
