import 'dart:convert';
import 'dart:io';

import '../app_controller.dart';

typedef WorkerProcessRunner =
    Future<ProcessResult> Function(
      String executable,
      List<String> arguments, {
      Map<String, String>? environment,
    });

class AiOrganizerService {
  AiOrganizerService({
    WorkerProcessRunner? processRunner,
    bool? isAndroidOverride,
    String? executableOverride,
    String? resolvedExecutableOverride,
    String? configPathOverride,
  }) : _processRunner = processRunner ?? _defaultProcessRunner,
       _isAndroid = isAndroidOverride ?? Platform.isAndroid,
       _executableOverride = executableOverride,
       _resolvedExecutableOverride = resolvedExecutableOverride,
       _configPathOverride = configPathOverride;

  static const String _defaultRepoWorkerPath =
      '/home/matteo/programmi/liste-youtube/.venv/bin/wlsorter';
  static const String _defaultLlmModel = 'qwen3:1.7b';

  final WorkerProcessRunner _processRunner;
  final bool _isAndroid;
  final String? _executableOverride;
  final String? _resolvedExecutableOverride;
  final String? _configPathOverride;

  static Future<ProcessResult> _defaultProcessRunner(
    String executable,
    List<String> arguments, {
    Map<String, String>? environment,
  }) => Process.run(
    executable,
    arguments,
    runInShell: false,
    environment: environment,
  );

  Future<String> suggestNewLists(AppController controller) async {
    if (_isAndroid) {
      return 'La scoperta AI delle liste gira sul worker Linux e si sincronizza tramite la cartella condivisa.';
    }

    final syncLocation = controller.syncLocation?.trim();
    final hasSyncLocation = syncLocation != null && syncLocation.isNotEmpty;
    if (hasSyncLocation) {
      await controller.syncNow();
    }

    final executable = _resolveWorkerExecutable();
    final baseArgs = <String>[
      if (hasSyncLocation) ...['--sync-root', syncLocation],
    ];

    final readError = await _runStep(
      executable,
      [...baseArgs, 'read-journal'],
      stepLabel: 'read-journal',
    );
    if (readError != null) return readError;

    final embedResult = await _runStepWithResult(
      executable,
      [...baseArgs, 'embed'],
      stepLabel: 'embed',
    );
    if (embedResult.error != null) return embedResult.error!;

    final llmModel = _resolveLlmModel();
    final discoverArgs = <String>[
      ...baseArgs,
      'discover',
      if (llmModel != null) ...['--llm-model', llmModel],
    ];
    final discoverResult = await _runStepWithResult(
      executable,
      discoverArgs,
      stepLabel: 'discover',
    );
    if (discoverResult.error != null) return discoverResult.error!;

    if (hasSyncLocation) {
      await controller.syncNow();
    }

    final output = discoverResult.stdout;
    final match = RegExp(
      r'Proposals:\s*(\d+);\s*published:\s*(\d+)',
    ).firstMatch(output);
    if (match != null) {
      final totalClusters = int.tryParse(match.group(1) ?? '') ?? 0;
      final published = int.tryParse(match.group(2) ?? '') ?? 0;
      if (totalClusters == 0) {
        return 'Nessun cluster trovato: importa e arricchisci almeno alcuni video prima di generare proposte.';
      }
      if (published == 0) {
        return 'Nessuna nuova proposta: i $totalClusters cluster trovati erano già presenti.';
      }
      return 'Generate $published nuove proposte di liste ($totalClusters cluster trovati).';
    }
    return 'Analisi completata: proposte aggiornate.';
  }

  Future<String> autoSortVideos(AppController controller) async {
    if (_isAndroid) {
      return 'Lo smistamento automatico AI gira sul worker Linux e si sincronizza tramite la cartella condivisa.';
    }

    final syncLocation = controller.syncLocation?.trim();
    final hasSyncLocation = syncLocation != null && syncLocation.isNotEmpty;
    if (hasSyncLocation) {
      await controller.syncNow();
    }

    final executable = _resolveWorkerExecutable();
    final baseArgs = <String>[
      if (hasSyncLocation) ...['--sync-root', syncLocation],
    ];

    final readError = await _runStep(
      executable,
      [...baseArgs, 'read-journal'],
      stepLabel: 'read-journal',
    );
    if (readError != null) return readError;

    final embedResult = await _runStepWithResult(
      executable,
      [...baseArgs, 'embed'],
      stepLabel: 'embed',
    );
    if (embedResult.error != null) return embedResult.error!;

    final assignResult = await _runStepWithResult(
      executable,
      [...baseArgs, 'assign'],
      stepLabel: 'assign',
    );
    if (assignResult.error != null) return assignResult.error!;

    if (hasSyncLocation) {
      await controller.syncNow();
    }

    final output = assignResult.stdout;
    final match = RegExp(
      r'New assignment operations:\s*(\d+)',
    ).firstMatch(output);
    if (match != null) {
      final updated = int.tryParse(match.group(1) ?? '') ?? 0;
      if (updated == 0) {
        return 'Smistamento completato: nessun nuovo video da aggiornare.';
      }
      return 'Smistamento completato: $updated video aggiornati con assegnazioni o suggerimenti.';
    }
    return 'Smistamento automatico completato.';
  }

  String resolveWorkerExecutable() => _resolveWorkerExecutable();

  String _resolveWorkerExecutable() {
    if (_executableOverride != null && _executableOverride.isNotEmpty) {
      return _executableOverride;
    }
    final envWorker = Platform.environment['WLSORTER_BIN']?.trim();
    if (envWorker != null &&
        envWorker.isNotEmpty &&
        File(envWorker).existsSync()) {
      return envWorker;
    }
    final resolvedExe =
        _resolvedExecutableOverride ?? Platform.resolvedExecutable;
    if (resolvedExe.isNotEmpty) {
      var dir = File(resolvedExe).parent;
      for (var depth = 0; depth < 8; depth++) {
        final candidate = '${dir.path}/.venv/bin/wlsorter';
        if (File(candidate).existsSync()) {
          return candidate;
        }
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }
    final home = Platform.environment['HOME'] ?? '';
    final localCandidates = <String>[
      '${Directory.current.path}/.venv/bin/wlsorter',
      '${Directory.current.parent.path}/.venv/bin/wlsorter',
      if (home.isNotEmpty) '$home/.local/bin/wlsorter',
      _defaultRepoWorkerPath,
    ];
    for (final candidate in localCandidates) {
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }
    return 'wlsorter';
  }

  String? _resolveLlmModel() {
    final configPath =
        _configPathOverride ??
        '${Platform.environment['HOME'] ?? ''}/.local/share/wlsorter/config.json';
    if (configPath.isEmpty) return _defaultLlmModel;
    final file = File(configPath);
    if (!file.existsSync()) return _defaultLlmModel;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, Object?>) {
        final discovery = decoded['discovery'];
        if (discovery is Map<String, Object?>) {
          if (discovery['llm_naming'] == false) {
            return null;
          }
          final configuredModel = discovery['llm_model']?.toString().trim();
          if (configuredModel != null && configuredModel.isNotEmpty) {
            return configuredModel;
          }
        }
      }
    } catch (_) {
      // Fall back to default local model if config cannot be parsed.
    }
    return _defaultLlmModel;
  }

  Future<String?> _runStep(
    String executable,
    List<String> arguments, {
    required String stepLabel,
  }) async {
    final result = await _runStepWithResult(
      executable,
      arguments,
      stepLabel: stepLabel,
    );
    return result.error;
  }

  Future<({String stdout, String? error})> _runStepWithResult(
    String executable,
    List<String> arguments, {
    required String stepLabel,
  }) async {
    try {
      final result = await _processRunner(executable, arguments);
      final stdoutText = result.stdout.toString().trim();
      final stderrText = result.stderr.toString().trim();
      if (result.exitCode != 0) {
        final combined = [
          stderrText,
          stdoutText,
        ].where((part) => part.isNotEmpty).join('\n');
        return (
          stdout: stdoutText,
          error: _formatWorkerError(stepLabel, combined),
        );
      }
      return (stdout: stdoutText, error: null);
    } on ProcessException catch (error) {
      return (
        stdout: '',
        error:
            'Worker wlsorter non trovato ($executable): ${error.message}. Verifica l\'ambiente Python locale.',
      );
    } catch (error) {
      return (
        stdout: '',
        error: 'Errore durante $stepLabel: $error',
      );
    }
  }

  String _formatWorkerError(String stepLabel, String details) {
    final lower = details.toLowerCase();
    if (lower.contains('embeddinggemma') &&
        (lower.contains('not found') || lower.contains('404'))) {
      return 'Modello embeddinggemma non presente in Ollama. Esegui "ollama pull embeddinggemma" e riprova.';
    }
    if (lower.contains('connection refused') ||
        lower.contains('11434') ||
        lower.contains('ollama') && lower.contains('unavailable')) {
      return 'Ollama non è raggiungibile su localhost:11434. Avvia Ollama e riprova.';
    }
    if (lower.contains('not initialized') || lower.contains('wlsorter init')) {
      return 'Worker locale non inizializzato. Esegui "wlsorter init" prima di usare le funzioni AI.';
    }
    if (details.isEmpty) {
      return 'Errore del worker durante "$stepLabel".';
    }
    final firstLine = details.split('\n').first.trim();
    return 'Errore durante "$stepLabel": $firstLine';
  }
}
