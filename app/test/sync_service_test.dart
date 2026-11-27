import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/data/database.dart';
import 'package:liste_youtube/data/sync_service.dart';
import 'package:liste_youtube/data/sync_store.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory temporaryDirectory;
  late AppDatabase senderDatabase;
  late AppDatabase receiverDatabase;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'liste-youtube-sync-',
    );
    senderDatabase = AppDatabase.inMemory();
    receiverDatabase = AppDatabase.inMemory();
  });

  tearDown(() async {
    await senderDatabase.close();
    await receiverDatabase.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test(
    'copies immutable journal segments and applies them on another device',
    () async {
      final sender = JournalSyncService(
        database: senderDatabase,
        localStore: FolderSyncStore(
          Directory('${temporaryDirectory.path}/sender'),
        ),
        deviceId: 'pc-app-test',
        deviceName: 'Test computer',
        platformName: 'linux',
      );
      final receiver = JournalSyncService(
        database: receiverDatabase,
        localStore: FolderSyncStore(
          Directory('${temporaryDirectory.path}/receiver'),
        ),
        deviceId: 'phone-test',
        deviceName: 'Test phone',
        platformName: 'android',
      );
      final shared = FolderSyncStore(
        Directory('${temporaryDirectory.path}/shared'),
      );

      await sender.commitOperations([
        (
          entity: 'video',
          id: 'dQw4w9WgXcQ',
          fields: {'status': 'pending_enrich', 'title': 'Synthetic fixture'},
        ),
        (
          entity: 'video_state',
          id: 'dQw4w9WgXcQ',
          fields: {'list_id': '01J00000000000000000000001', 'source': 'manual'},
        ),
      ]);
      final pushed = await sender.sync(shared);
      final pulled = await receiver.sync(shared);

      expect(pushed.copiedFiles, 3);
      expect(pulled.appliedOperations, 2);
      expect(pulled.segmentCount, 1);
      expect(
        (await receiverDatabase.record('video', 'dQw4w9WgXcQ'))?['title'],
        'Synthetic fixture',
      );
      expect(
        (await receiverDatabase.record(
          'video_state',
          'dQw4w9WgXcQ',
        ))?['list_id'],
        '01J00000000000000000000001',
      );
      expect(
        (await shared.listProtocolPaths()).every(
          (path) => path == 'format.json' || path.startsWith('devices/'),
        ),
        isTrue,
      );
      expect(
        await receiver.sync(shared).then((report) => report.appliedOperations),
        0,
      );
    },
  );

  test('does not overwrite an abandoned local staging file', () async {
    final store = FolderSyncStore(
      Directory('${temporaryDirectory.path}/shared'),
    );
    final path =
        'devices/pc-app-test/journal/2026-03/01J00000000000000000000001.jsonl';
    await store.ensureRoot();
    final part = File('${store.root.path}/$path.part');
    await part.parent.create(recursive: true);
    await part.writeAsString('preserve');

    await expectLater(
      store.writeImmutable(path, Uint8List.fromList([1, 2, 3])),
      throwsA(isA<FileSystemException>()),
    );
    expect(await part.readAsString(), 'preserve');
  });
}
