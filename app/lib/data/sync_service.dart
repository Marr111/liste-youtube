import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../core/journal.dart';
import 'database.dart';
import 'sync_store.dart';

class SyncReport {
  const SyncReport({
    required this.appliedOperations,
    required this.copiedFiles,
    required this.segmentCount,
    required this.completedAt,
    required this.issues,
  });

  final int appliedOperations;
  final int copiedFiles;
  final int segmentCount;
  final DateTime completedAt;
  final List<String> issues;
}

class JournalSyncService {
  JournalSyncService({
    required this.database,
    required this.localStore,
    required this.deviceId,
    required this.deviceName,
    required this.platformName,
  });

  final AppDatabase database;
  final SyncStore localStore;
  final String deviceId;
  final String deviceName;
  final String platformName;

  Future<JournalOperation> commitOperation({
    required String entity,
    required String id,
    required Map<String, Object?> fields,
  }) async => (await commitOperations([
    (entity: entity, id: id, fields: fields),
  ])).single;

  Future<List<JournalOperation>> commitOperations(
    Iterable<({String entity, String id, Map<String, Object?> fields})> drafts,
  ) async {
    final pending = drafts.toList(growable: false);
    if (pending.isEmpty) return const [];
    await prepareLocalStore();
    final existing = await database.allOperations();
    final observed = existing
        .map((operation) => HybridLogicalClock.parse(operation.hlc))
        .toList();
    final ownClocks =
        observed.where((clock) => clock.deviceId == deviceId).toList()
          ..sort((left, right) => left.compareTo(right));
    final clock = HybridClock(
      deviceId,
      last: ownClocks.isEmpty ? null : ownClocks.last,
    );
    final operations = <JournalOperation>[];
    for (final draft in pending) {
      final hlc = await clock.tick(observed: observed);
      operations.add(
        JournalOperation.fromJson({
          'v': 1,
          'op': newUlid(),
          'dev': deviceId,
          'hlc': hlc.toString(),
          'e': draft.entity,
          'id': draft.id,
          'f': draft.fields,
        }),
      );
    }

    final now = DateTime.now().toUtc();
    final month =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
    final segmentId = newUlid();
    final path = 'devices/$deviceId/journal/$month/$segmentId.jsonl';
    final buffer = BytesBuilder(copy: false);
    for (final operation in operations) {
      buffer.add(canonicalBytes(operation.toJson()));
    }
    final bytes = buffer.takeBytes();
    await _copyBytesImmutable(localStore, path, bytes);
    await database.applyOperations(
      operations,
      segment: (path: path, digest: sha256.convert(bytes).toString()),
    );
    return List.unmodifiable(operations);
  }

  Future<void> prepareLocalStore() async {
    await localStore.ensureRoot();
    await _ensureMetadata(localStore);
  }

  Future<SyncReport> sync(SyncStore sharedStore) async {
    await prepareLocalStore();
    await sharedStore.ensureRoot();
    var copied = 0;
    var applied = 0;
    var segmentCount = 0;
    final issues = <String>[];

    final localPaths = await localStore.listProtocolPaths();
    for (final path in localPaths.where(_isLocalWritePath)) {
      copied += await _copyImmutable(localStore, sharedStore, path);
    }

    final sharedPaths = await sharedStore.listProtocolPaths();
    for (final path in sharedPaths) {
      final bytes = await sharedStore.readFile(path);
      if (path.endsWith('.jsonl')) {
        final parsed = parseJournalBytes(bytes);
        for (final issue in parsed.issues) {
          final message = '$path:${issue.line}: ${issue.message}';
          issues.add(message);
          developer.log(message, name: 'liste_youtube.journal');
        }
        if (!parsed.complete) {
          applied += await database.applyOperations(parsed.operations);
          continue;
        }
        copied += await _copyBytesImmutable(localStore, path, bytes);
        applied += await database.applyOperations(
          parsed.operations,
          segment: (path: path, digest: sha256.convert(bytes).toString()),
        );
        segmentCount++;
      } else {
        copied += await _copyBytesImmutable(localStore, path, bytes);
      }
    }
    return SyncReport(
      appliedOperations: applied,
      copiedFiles: copied,
      segmentCount: segmentCount,
      completedAt: DateTime.now().toUtc(),
      issues: List.unmodifiable(issues),
    );
  }

  Future<void> _ensureMetadata(SyncStore store) async {
    const formatPath = 'format.json';
    final format = Uint8List.fromList(canonicalBytes({'format_version': 1}));
    await _writeIfMissingOrVerify(store, formatPath, format);

    final metaPath = 'devices/$deviceId/meta.json';
    final meta = Uint8List.fromList(
      canonicalBytes({
        'device_id': deviceId,
        'name': deviceName,
        'platform': platformName,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }),
    );
    final created = await store.writeImmutable(metaPath, meta);
    if (!created) {
      final existing = jsonDecode(utf8.decode(await store.readFile(metaPath)));
      if (existing is! Map<String, Object?> ||
          existing['device_id'] != deviceId) {
        throw StateError('Metadati del dispositivo non validi: $metaPath');
      }
    }
  }

  Future<int> _copyImmutable(
    SyncStore source,
    SyncStore destination,
    String path,
  ) async {
    final bytes = await source.readFile(path);
    return _copyBytesImmutable(destination, path, bytes);
  }

  Future<int> _copyBytesImmutable(
    SyncStore destination,
    String path,
    Uint8List bytes,
  ) async {
    final created = await destination.writeImmutable(path, bytes);
    if (created) return 1;
    final existing = await destination.readFile(path);
    if (sha256.convert(existing).toString() !=
        sha256.convert(bytes).toString()) {
      throw StateError('Il segmento immutabile esistente è diverso: $path');
    }
    return 0;
  }

  Future<void> _writeIfMissingOrVerify(
    SyncStore store,
    String path,
    Uint8List bytes,
  ) async {
    final created = await store.writeImmutable(path, bytes);
    if (!created) {
      final existing = await store.readFile(path);
      if (sha256.convert(existing).toString() !=
          sha256.convert(bytes).toString()) {
        throw StateError('Il file protocollo esistente è diverso: $path');
      }
    }
  }

  bool _isLocalWritePath(String path) =>
      path == 'format.json' || path.startsWith('devices/$deviceId/');
}

String canonicalBackup(Map<String, Object?> state) =>
    utf8.decode(canonicalBytes(state));
