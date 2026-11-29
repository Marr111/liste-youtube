import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/journal.dart';
import 'data/database.dart';
import 'data/sync_service.dart';
import 'data/sync_store.dart';
import 'data/youtube_oembed.dart';

typedef DrivePushRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

class AppController extends ChangeNotifier {
  AppController._({
    required this.database,
    required this.deviceId,
    required this.deviceName,
    required this.privateStore,
    required this.oembedLookup,
    required this.themeMode,
    required this.syncLocation,
    required this.syncCommand,
    required this.markWatchedOnOpen,
    required DrivePushRunner drivePushRunner,
    String? pushScriptOverride,
    String? lastPushedFingerprint,
    this.lastDriveSyncAt,
  }) : _drivePushRunner = drivePushRunner,
       _pushScriptOverride = pushScriptOverride,
       _lastPushedFingerprint = lastPushedFingerprint ?? '' {
    _configureSyncService();
  }

  static const Duration defaultAutoSaveInterval = Duration(seconds: 10);

  static Future<ProcessResult> _defaultDrivePushRunner(
    String executable,
    List<String> arguments,
  ) => Process.run(executable, arguments, runInShell: false);

  final AppDatabase database;
  final String deviceId;
  final FolderSyncStore privateStore;
  final YoutubeOEmbedLookup oembedLookup;
  final DrivePushRunner _drivePushRunner;
  final String? _pushScriptOverride;
  late JournalSyncService _syncService;

  Timer? _autoSaveTimer;
  bool _disposed = false;
  bool _isAutoSaving = false;
  bool _hasPendingLocalChanges = false;
  String _lastPushedFingerprint;

  String deviceName;
  ThemeMode themeMode;
  String? syncLocation;
  String syncCommand;
  bool markWatchedOnOpen;
  bool isSyncing = false;
  bool isAutoPushing = false;
  bool isLoading = true;
  String? lastError;
  String? lastDriveError;
  DateTime? lastSyncAt;
  DateTime? lastDriveSyncAt;
  int lastAppliedOperations = 0;
  int lastSyncSegments = 0;
  int lastCopiedFiles = 0;
  List<ListSummary> listSummaries = const [];
  List<ProposalSummary> pendingProposals = const [];
  ListSummary inbox = const ListSummary(
    id: '',
    fields: {'name': 'Da smistare'},
    total: 0,
    unwatched: 0,
  );
  int totalVideos = 0;

  static Future<AppController> create({
    YoutubeOEmbedLookup? oembedLookup,
    AppDatabase? database,
    FolderSyncStore? privateStore,
    Duration? autoSaveInterval,
    DrivePushRunner? drivePushRunner,
    String? pushScriptOverride,
  }) async {
    final localDatabase = database ?? await AppDatabase.open();
    final prefix = Platform.isAndroid ? 'phone' : 'pc-app';
    final id =
        await localDatabase.setting('device_id') ??
        '$prefix-${newUlid().substring(18).toLowerCase()}';
    await localDatabase.setSetting('device_id', id);
    final name =
        await localDatabase.setting('device_name') ??
        (Platform.isAndroid ? 'Telefono' : 'Computer');
    final storedTheme = await localDatabase.setting('theme_mode') ?? 'system';
    final storedDriveSync = await localDatabase.setting('last_drive_sync_at');
    final controller = AppController._(
      database: localDatabase,
      deviceId: id,
      deviceName: name,
      privateStore: privateStore ?? await FolderSyncStore.privateRoot(),
      oembedLookup: oembedLookup ?? YoutubeOEmbedLookup(),
      themeMode: _parseThemeMode(storedTheme),
      syncLocation: await localDatabase.setting('sync_path'),
      syncCommand: await localDatabase.setting('sync_command') ?? '',
      markWatchedOnOpen:
          (await localDatabase.setting('mark_watched_on_open')) == 'true',
      drivePushRunner: drivePushRunner ?? _defaultDrivePushRunner,
      pushScriptOverride: pushScriptOverride,
      lastPushedFingerprint:
          await localDatabase.setting('last_drive_push_fingerprint'),
      lastDriveSyncAt: storedDriveSync == null
          ? null
          : DateTime.tryParse(storedDriveSync),
    );
    await controller._syncService.prepareLocalStore();
    await controller.reload();
    if (Platform.isAndroid) {
      AndroidSafSyncStore.setSharedTextHandler((text) async {
        await controller.addSharedText(text);
      });
      final initial = await AndroidSafSyncStore.consumeInitialSharedText();
      if (initial != null) await controller.addSharedText(initial);
    } else {
      final isTestEnv = Platform.environment.containsKey('FLUTTER_TEST');
      final effectiveInterval =
          autoSaveInterval ?? (isTestEnv ? null : defaultAutoSaveInterval);
      if (effectiveInterval != null && effectiveInterval > Duration.zero) {
        controller._startAutoSave(effectiveInterval);
      }
    }
    return controller;
  }

  void _startAutoSave(Duration interval) {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer.periodic(interval, (_) {
      unawaited(runAutoSaveIfNeeded());
    });
  }

  Future<void> _commitOperation({
    required String entity,
    required String id,
    required Map<String, Object?> fields,
  }) async {
    await _syncService.commitOperation(entity: entity, id: id, fields: fields);
    _hasPendingLocalChanges = true;
  }

  Future<void> _commitOperations(
    List<({String entity, String id, Map<String, Object?> fields})> drafts,
  ) async {
    await _syncService.commitOperations(drafts);
    if (drafts.isNotEmpty) {
      _hasPendingLocalChanges = true;
    }
  }

  static ThemeMode _parseThemeMode(String value) => switch (value) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  void _configureSyncService() {
    _syncService = JournalSyncService(
      database: database,
      localStore: privateStore,
      deviceId: deviceId,
      deviceName: deviceName,
      platformName: Platform.isAndroid ? 'android' : 'linux',
    );
  }

  Future<void> reload() async {
    isLoading = true;
    notifyListeners();
    try {
      listSummaries = await database.listSummaries();
      pendingProposals = await database.pendingProposals();
      inbox = await database.inboxSummary();
      totalVideos = await database.videoCount();
      final storedSync = await database.setting('last_sync_at');
      lastSyncAt = storedSync == null ? null : DateTime.tryParse(storedSync);
      final storedApplied = await database.setting('last_sync_applied');
      lastAppliedOperations = int.tryParse(storedApplied ?? '') ?? 0;
      final storedSegments = await database.setting('last_sync_segments');
      lastSyncSegments = int.tryParse(storedSegments ?? '') ?? 0;
      final storedCopied = await database.setting('last_sync_copied');
      lastCopiedFiles = int.tryParse(storedCopied ?? '') ?? 0;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<List<String>> videoIds({
    String? search,
    String? listId,
    bool unassignedOnly = false,
    bool? watched,
    bool? shorts,
    int? durationBucket,
    String? channel,
    bool includeHidden = false,
  }) => database.videoIds(
    search: search,
    listId: listId,
    unassignedOnly: unassignedOnly,
    watched: watched,
    shorts: shorts,
    durationBucket: durationBucket,
    channel: channel,
    includeHidden: includeHidden,
  );

  Future<List<VideoRecord>> videosPage({
    int offset = 0,
    int limit = 60,
    String? search,
    String? listId,
    bool unassignedOnly = false,
    bool? watched,
    bool? shorts,
    int? durationBucket,
    String? channel,
    bool includeHidden = false,
    String order = 'recent',
  }) => database.videosPage(
    offset: offset,
    limit: limit,
    search: search,
    listId: listId,
    unassignedOnly: unassignedOnly,
    watched: watched,
    shorts: shorts,
    durationBucket: durationBucket,
    channel: channel,
    includeHidden: includeHidden,
    order: order,
  );

  Future<List<String>> channels() => database.channels();

  Future<int> addSharedText(String text) async {
    final ids = extractYoutubeIds(text);
    final now = DateTime.now().toUtc().toIso8601String();
    final existing = <String, bool>{};
    for (final id in ids) {
      existing[id] = await database.record('video', id) != null;
    }
    final newlyAdded = ids.where((id) => existing[id] == false).toList();
    final titles = <String, String>{};
    if (newlyAdded.length == 1) {
      final title = await oembedLookup.titleFor(newlyAdded.single);
      if (title != null) titles[newlyAdded.single] = title;
    }
    await _commitOperations([
      for (final id in ids)
        (
          entity: 'video',
          id: id,
          fields: {
            if (!existing[id]!) 'status': 'pending_enrich',
            if (!existing[id]!) 'first_seen_at': now,
            if (titles[id] != null) 'title': titles[id],
            'last_seen_at': now,
          },
        ),
    ]);
    await reload();
    return newlyAdded.length;
  }

  Future<void> createList({
    required String name,
    String description = '',
    String color = '#5B6C8F',
    String icon = 'play_circle',
  }) async {
    final id = newUlid();
    await _commitOperation(
      entity: 'list',
      id: id,
      fields: {
        'name': name.trim(),
        'description': description.trim(),
        'color': color,
        'icon': icon,
        'sort_order': listSummaries.length,
        'archived': false,
        'deleted': false,
      },
    );
    await reload();
  }

  Future<void> updateList(String id, Map<String, Object?> fields) async {
    await _commitOperation(entity: 'list', id: id, fields: fields);
    await reload();
  }

  Future<String> acceptProposal(
    ProposalSummary proposal, {
    required String name,
    String description = '',
    String color = '#536B8E',
    String icon = 'play_circle',
  }) async {
    final listId = newUlid();
    final drafts = <({String entity, String id, Map<String, Object?> fields})>[
      (
        entity: 'list',
        id: listId,
        fields: {
          'name': name.trim(),
          'description': description.trim(),
          'color': color,
          'icon': icon,
          'sort_order': listSummaries.length,
          'archived': false,
          'deleted': false,
        },
      ),
      (
        entity: 'proposal',
        id: proposal.id,
        fields: {'status': 'accepted', 'created_list_id': listId},
      ),
    ];
    for (final videoId in proposal.videoIds.toSet()) {
      final current = await database.record('video_state', videoId);
      if (current?['source'] == 'manual') continue;
      drafts.add((
        entity: 'video_state',
        id: videoId,
        fields: {'list_id': listId, 'source': 'manual'},
      ));
    }
    await _commitOperations(drafts);
    await reload();
    return listId;
  }

  Future<void> dismissProposal(String proposalId) async {
    await _commitOperation(
      entity: 'proposal',
      id: proposalId,
      fields: {'status': 'dismissed'},
    );
    await reload();
  }

  Future<void> reorderLists(int oldIndex, int newIndex) async {
    final ordered = listSummaries
        .where((summary) => summary.fields['archived'] != true)
        .toList();
    final archived = listSummaries
        .where((summary) => summary.fields['archived'] == true)
        .toList();
    if (oldIndex < 0 ||
        oldIndex >= ordered.length ||
        newIndex < 0 ||
        newIndex > ordered.length) {
      return;
    }
    if (newIndex > oldIndex) newIndex--;
    final moved = ordered.removeAt(oldIndex);
    ordered.insert(newIndex, moved);
    await _commitOperations([
      for (var index = 0; index < ordered.length; index++)
        (
          entity: 'list',
          id: ordered[index].id,
          fields: {'sort_order': index},
        ),
      for (var index = 0; index < archived.length; index++)
        (
          entity: 'list',
          id: archived[index].id,
          fields: {'sort_order': ordered.length + index},
        ),
    ]);
    await reload();
  }

  Future<void> assignVideo(String videoId, String? listId) async {
    await assignVideos([videoId], listId);
  }

  Future<void> assignVideos(Iterable<String> videoIds, String? listId) async {
    await _commitOperations([
      for (final videoId in videoIds.toSet())
        (
          entity: 'video_state',
          id: videoId,
          fields: {'list_id': listId, 'source': 'manual'},
        ),
    ]);
    await reload();
  }

  Future<void> deleteVideo(String videoId) async {
    await deleteVideos([videoId]);
  }

  Future<void> deleteVideos(Iterable<String> videoIds) async {
    final ids = videoIds.toSet();
    if (ids.isEmpty) return;
    await _commitOperations([
      for (final videoId in ids)
        (entity: 'video_state', id: videoId, fields: const {'deleted': true}),
    ]);
    await reload();
  }

  Future<void> updateVideoDetails(
    String videoId, {
    bool updateAssignment = false,
    String? listId,
    bool? watched,
    bool? hidden,
    bool updateNote = false,
    String? note,
  }) async {
    final fields = <String, Object?>{
      if (updateAssignment) ...{'list_id': listId, 'source': 'manual'},
      'watched': ?watched,
      'hidden': ?hidden,
      if (updateNote) 'note': (note == null || note.isEmpty) ? null : note,
    };
    if (fields.isEmpty) return;
    await _commitOperation(
      entity: 'video_state',
      id: videoId,
      fields: fields,
    );
    await reload();
  }

  Future<void> setWatched(String videoId, bool watched) async {
    await _commitOperation(
      entity: 'video_state',
      id: videoId,
      fields: {'watched': watched},
    );
    await reload();
  }

  Future<void> setHidden(String videoId, bool hidden) async {
    await _commitOperation(
      entity: 'video_state',
      id: videoId,
      fields: {'hidden': hidden},
    );
    await reload();
  }

  Future<void> setNote(String videoId, String note) async {
    await _commitOperation(
      entity: 'video_state',
      id: videoId,
      fields: {'note': note.isEmpty ? null : note},
    );
    await reload();
  }

  Future<void> openVideo(VideoRecord video) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _commitOperation(
      entity: 'video_state',
      id: video.id,
      fields: {'last_opened_at': now},
    );
    if (markWatchedOnOpen) await setWatched(video.id, true);
    final url = Uri.https('www.youtube.com', '/watch', {'v': video.id});
    if (Platform.isAndroid) {
      await AndroidSafSyncStore.openYoutube(url.toString());
    } else {
      final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!opened) {
        throw StateError('Impossibile aprire il browser predefinito');
      }
    }
    await reload();
  }

  Future<VideoRecord?> surprise(String listId) async {
    return database.randomUnwatchedVideo(listId);
  }

  Future<void> chooseSyncFolder() async {
    if (Platform.isAndroid) {
      final chosen = await AndroidSafSyncStore.chooseFolder();
      if (!chosen) return;
      syncLocation = await AndroidSafSyncStore.getSelectedFolderUri();
    } else {
      final selected = await FolderSyncStore.chooseFolder();
      if (selected == null) return;
      syncLocation = selected;
      await database.setSetting('sync_path', selected);
    }
    notifyListeners();
  }

  Future<void> syncNow() async {
    if (isSyncing) return;
    isSyncing = true;
    lastError = null;
    notifyListeners();
    try {
      final sharedStore = Platform.isAndroid
          ? AndroidSafSyncStore()
          : FolderSyncStore(Directory(syncLocation ?? ''));
      if (!Platform.isAndroid &&
          (syncLocation == null || syncLocation!.isEmpty)) {
        throw StateError('Scegli una cartella di sincronizzazione');
      }
      final report = await _syncService.sync(sharedStore);
      lastSyncAt = report.completedAt;
      lastAppliedOperations = report.appliedOperations;
      lastSyncSegments = report.segmentCount;
      lastCopiedFiles = report.copiedFiles;
      await database.setSetting(
        'last_sync_at',
        report.completedAt.toIso8601String(),
      );
      await database.setSetting(
        'last_sync_applied',
        report.appliedOperations.toString(),
      );
      await database.setSetting(
        'last_sync_segments',
        report.segmentCount.toString(),
      );
      await database.setSetting(
        'last_sync_copied',
        report.copiedFiles.toString(),
      );
      if (report.issues.isNotEmpty) lastError = report.issues.join('\n');
      await reload();
    } catch (error, stackTrace) {
      lastError = error.toString();
      developer.log(
        'Sincronizzazione non riuscita',
        name: 'liste_youtube.sync',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    } finally {
      isSyncing = false;
      notifyListeners();
    }
  }

  Future<String> exportBackup() async {
    final operations = await database.allOperations();
    final state = <String, Object?>{
      'format_version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'operations': operations.map((operation) => operation.toJson()).toList(),
    };
    return canonicalBackup(state);
  }

  Future<void> updateDeviceName(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == deviceName) return;
    deviceName = trimmed;
    await database.setSetting('device_name', trimmed);
    _configureSyncService();
    notifyListeners();
  }

  Future<void> updateSyncCommand(String value) async {
    syncCommand = value.trim();
    await database.setSetting('sync_command', syncCommand);
    notifyListeners();
  }

  Future<String> runLinuxSyncCommand() async {
    if (Platform.isAndroid) {
      throw StateError('Il comando esterno è disponibile solo su Linux');
    }
    if (syncCommand.isEmpty) {
      throw StateError('Configura prima il percorso dello script di sync');
    }
    final result = await Process.run(syncCommand, const [], runInShell: false);
    final output = [
      result.stdout.toString().trim(),
      result.stderr.toString().trim(),
    ].where((part) => part.isNotEmpty).join('\n');
    if (result.exitCode != 0) {
      throw ProcessException(syncCommand, const [], output, result.exitCode);
    }
    return output;
  }

  Future<void> updateTheme(ThemeMode value) async {
    themeMode = value;
    final stored = switch (value) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await database.setSetting('theme_mode', stored);
    notifyListeners();
  }

  Future<void> updateMarkWatchedOnOpen(bool value) async {
    markWatchedOnOpen = value;
    await database.setSetting('mark_watched_on_open', value.toString());
    notifyListeners();
  }

  Future<bool> runAutoSaveIfNeeded({bool forceSync = false}) async {
    if (_disposed || Platform.isAndroid || _isAutoSaving || isSyncing) {
      return false;
    }
    final location = syncLocation?.trim();
    if (location == null || location.isEmpty || !Directory(location).existsSync()) {
      return false;
    }
    _isAutoSaving = true;
    try {
      if (_hasPendingLocalChanges || forceSync) {
        final hadPending = _hasPendingLocalChanges;
        _hasPendingLocalChanges = false;
        try {
          await syncNow();
        } catch (_) {
          if (hadPending) _hasPendingLocalChanges = true;
          return false;
        }
      }
      if (_disposed) return false;
      final fingerprint = _computeLocalDevicesFingerprint(location);
      if (fingerprint.isEmpty || fingerprint == _lastPushedFingerprint) {
        return false;
      }
      final pushScript = _resolvePushScript(location);
      if (pushScript == null) return false;
      isAutoPushing = true;
      if (!_disposed) notifyListeners();
      final result = await _drivePushRunner(pushScript, const []);
      if (_disposed) return false;
      if (result.exitCode == 0) {
        _lastPushedFingerprint = fingerprint;
        lastDriveSyncAt = DateTime.now().toUtc();
        lastDriveError = null;
        await database.setSetting('last_drive_push_fingerprint', fingerprint);
        await database.setSetting(
          'last_drive_sync_at',
          lastDriveSyncAt!.toIso8601String(),
        );
        return true;
      }
      final details = [
        result.stderr.toString().trim(),
        result.stdout.toString().trim(),
      ].where((part) => part.isNotEmpty).join('\n');
      lastDriveError = details.isEmpty
          ? 'Push Drive fallito (codice ${result.exitCode})'
          : details.split('\n').first;
      developer.log(
        'Salvataggio automatico su Drive non riuscito: $lastDriveError',
        name: 'liste_youtube.autosave',
      );
      return false;
    } catch (error, stackTrace) {
      lastDriveError = error.toString();
      developer.log(
        'Errore salvataggio automatico su Drive',
        name: 'liste_youtube.autosave',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    } finally {
      _isAutoSaving = false;
      isAutoPushing = false;
      if (!_disposed) notifyListeners();
    }
  }

  String _computeLocalDevicesFingerprint(String rootPath) {
    final devicesDir = Directory('$rootPath/devices');
    if (!devicesDir.existsSync()) return '';
    final entries = <String>[];
    for (final entity in devicesDir.listSync(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      if (name != deviceId &&
          name != 'pc-worker' &&
          !name.startsWith('pc-app-')) {
        continue;
      }
      for (final file in entity.listSync(recursive: true, followLinks: false)) {
        if (file is! File) continue;
        final path = file.path;
        if (!path.endsWith('.jsonl') && !path.endsWith('meta.json')) continue;
        final relative = path.substring(devicesDir.path.length + 1);
        final stat = file.statSync();
        entries.add('$relative:${stat.size}');
      }
    }
    entries.sort();
    return entries.join('\n');
  }

  String? _resolvePushScript(String rootPath) {
    if (_pushScriptOverride != null && _pushScriptOverride.isNotEmpty) {
      return _pushScriptOverride;
    }
    if (syncCommand.isNotEmpty && File(syncCommand).existsSync()) {
      return syncCommand;
    }
    final resolvedExe = Platform.resolvedExecutable;
    if (resolvedExe.isNotEmpty) {
      var dir = File(resolvedExe).parent;
      for (var depth = 0; depth < 8; depth++) {
        final candidate = '${dir.path}/scripts/rclone-push.sh';
        if (File(candidate).existsSync()) return candidate;
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }
    final candidates = <String>[
      '${Directory(rootPath).parent.path}/scripts/rclone-push.sh',
      '${Directory.current.path}/scripts/rclone-push.sh',
      '${Directory.current.parent.path}/scripts/rclone-push.sh',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _autoSaveTimer?.cancel();
    database.close();
    super.dispose();
  }
}
