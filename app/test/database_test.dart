import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/core/journal.dart';
import 'package:liste_youtube/data/database.dart';

void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  test('SQLite projection matches every shared journal fixture', () async {
    for (var index = 1; index <= 9; index++) {
      if (index > 1) {
        await database.close();
        database = AppDatabase.inMemory();
      }
      final name = 'case-${index.toString().padLeft(2, '0')}';
      final segment = parseJournalBytes(
        File('../spec/fixtures/$name.jsonl').readAsBytesSync(),
      );
      final expected = jsonDecode(
        File('../spec/fixtures/$name.expected.json').readAsStringSync(),
      );
      final actual = await database.applyOperations(segment.operations);
      final records = <Map<String, Object?>>[];
      for (final entity in ['list', 'proposal', 'video', 'video_state']) {
        for (final record in await database.records(entity)) {
          records.add({
            'entity': entity,
            'id': record.entityId,
            'fields': jsonDecode(record.fieldsJson) as Map<String, Object?>,
          });
        }
      }
      records.sort((left, right) {
        final byEntity = (left['entity'] as String).compareTo(
          right['entity'] as String,
        );
        return byEntity != 0
            ? byEntity
            : (left['id'] as String).compareTo(right['id'] as String);
      });

      expect(
        canonicalBytes({'records': records}),
        canonicalBytes(expected),
        reason: name,
      );
      expect(actual, segment.operations.length);
    }
  });

  test(
    'duplicate operations are idempotent and segment digests are sealed',
    () async {
      final parsed = parseJournalBytes(
        File('../spec/fixtures/case-01.jsonl').readAsBytesSync(),
      );
      final first = parsed.operations.first;
      expect(await database.applyOperations([first]), 1);
      expect(await database.applyOperations([first]), 0);

      expect(
        await database.applyOperations(
          parsed.operations,
          segment: (
            path: 'devices/pc-worker/journal/2025-01/demo.jsonl',
            digest: 'abc',
          ),
        ),
        1,
      );
      expect(
        await database.applyOperations(
          parsed.operations,
          segment: (
            path: 'devices/pc-worker/journal/2025-01/demo.jsonl',
            digest: 'abc',
          ),
        ),
        0,
      );
      expect(
        await database.applyOperations(
          parsed.operations,
          segments: [
            (
              path: 'devices/pc-worker/journal/2025-01/batch-a.jsonl',
              digest: 'first',
            ),
            (
              path: 'devices/pc-worker/journal/2025-01/batch-b.jsonl',
              digest: 'second',
            ),
          ],
        ),
        0,
      );
      await expectLater(
        database.applyOperations(
          const [],
          segments: [
            (
              path: 'devices/pc-worker/journal/2025-01/batch-a.jsonl',
              digest: 'changed',
            ),
          ],
        ),
        throwsStateError,
      );
      await expectLater(
        database.applyOperations(
          const [],
          segment: (
            path: 'devices/pc-worker/journal/2025-01/demo.jsonl',
            digest: 'changed',
          ),
        ),
        throwsStateError,
      );
    },
  );

  test('an operation ID collision removes both ambiguous operations', () async {
    final first = JournalOperation.fromJson({
      'v': 1,
      'op': '01J00000000000000000000001',
      'dev': 'phone',
      'hlc': '0000000000000100-0000-phone',
      'e': 'video',
      'id': 'dQw4w9WgXcQ',
      'f': {'title': 'First'},
    });
    final collision = JournalOperation.fromJson({
      'v': 1,
      'op': '01J00000000000000000000001',
      'dev': 'phone',
      'hlc': '0000000000000100-0000-phone',
      'e': 'video',
      'id': 'dQw4w9WgXcQ',
      'f': {'title': 'Different'},
    });

    await database.applyOperations([first]);
    await database.applyOperations([collision]);

    expect(await database.record('video', 'dQw4w9WgXcQ'), isNull);
    expect(await database.operationCount(), 0);
  });

  test(
    'random video selection reaches beyond 5000 and can recover hidden rows',
    () async {
      await database.customStatement('''
WITH RECURSIVE seq(n) AS (
  SELECT 0
  UNION ALL
  SELECT n + 1 FROM seq WHERE n < 5000
)
INSERT INTO materialized_records (entity, entity_id, fields_json)
SELECT 'video',
       printf('video-%05d', n),
       json_object('title', printf('Video %05d', n), 'first_seen_at', printf('%05d', n))
FROM seq
''');
      await database.customStatement('''
WITH RECURSIVE seq(n) AS (
  SELECT 0
  UNION ALL
  SELECT n + 1 FROM seq WHERE n < 5000
)
INSERT INTO materialized_records (entity, entity_id, fields_json)
SELECT 'video_state',
       printf('video-%05d', n),
       json_object('list_id', 'list-1', 'watched', 0, 'hidden', 0)
FROM seq
''');
      await database.customStatement('''
INSERT INTO materialized_records (entity, entity_id, fields_json)
VALUES ('video', 'video-hidden', '{"title":"Hidden","first_seen_at":"99999"}')
''');
      await database.customStatement('''
INSERT INTO materialized_records (entity, entity_id, fields_json)
VALUES ('video_state', 'video-hidden',
        '{"list_id":"list-1","watched":0,"hidden":1}')
''');

      final last = await database.randomUnwatchedVideo(
        'list-1',
        random: _LastIndexRandom(),
      );
      expect(last?.id, 'video-05000');

      final visible = await database.videosPage(listId: 'list-1', limit: 6000);
      expect(visible.any((video) => video.id == 'video-hidden'), isFalse);
      final includingHidden = await database.videosPage(
        listId: 'list-1',
        limit: 6000,
        includeHidden: true,
      );
      expect(
        includingHidden.any((video) => video.id == 'video-hidden'),
        isTrue,
      );
    },
  );

  test(
    'deleted lists return videos to inbox, empty lists report zero unwatched, and oldest uses wl_position',
    () async {
      const deletedListId = '01J00000000000000000000010';
      const emptyListId = '01J00000000000000000000011';
      await database.applyOperations([
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000001',
          'dev': 'pc-worker',
          'hlc': '0000000000000100-0000-pc-worker',
          'e': 'list',
          'id': deletedListId,
          'f': {'name': 'Da rimuovere', 'deleted': false, 'sort_order': 0},
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000002',
          'dev': 'pc-worker',
          'hlc': '0000000000000101-0000-pc-worker',
          'e': 'list',
          'id': emptyListId,
          'f': {'name': 'Vuota', 'deleted': false, 'sort_order': 1},
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000003',
          'dev': 'pc-worker',
          'hlc': '0000000000000102-0000-pc-worker',
          'e': 'video',
          'id': 'AbCdEfGh123',
          'f': {
            'title': 'Secondo',
            'first_seen_at': '2026-01-01T00:00:00Z',
            'wl_position': 20,
            'duration_s': null,
          },
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000004',
          'dev': 'pc-worker',
          'hlc': '0000000000000103-0000-pc-worker',
          'e': 'video',
          'id': 'AbCdEfGh124',
          'f': {
            'title': 'Primo',
            'first_seen_at': '2026-01-01T00:00:00Z',
            'wl_position': 5,
            'duration_s': 120,
          },
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000005',
          'dev': 'pc-worker',
          'hlc': '0000000000000104-0000-pc-worker',
          'e': 'video_state',
          'id': 'AbCdEfGh123',
          'f': {'list_id': deletedListId, 'source': 'manual'},
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000006',
          'dev': 'pc-app',
          'hlc': '0000000000000200-0000-pc-app',
          'e': 'list',
          'id': deletedListId,
          'f': {'deleted': true},
        }),
      ]);

      final summaries = await database.listSummaries();
      expect(summaries, hasLength(1));
      expect(summaries.single.id, emptyListId);
      expect(summaries.single.total, 0);
      expect(summaries.single.unwatched, 0);

      final inbox = await database.inboxSummary();
      expect(inbox.total, 2);
      expect(inbox.unwatched, 2);

      final oldest = await database.videosPage(
        unassignedOnly: true,
        order: 'oldest',
      );
      expect(oldest.map((video) => video.id), ['AbCdEfGh124', 'AbCdEfGh123']);

      final byDuration = await database.videosPage(
        unassignedOnly: true,
        order: 'duration',
      );
      expect(byDuration.map((video) => video.id), [
        'AbCdEfGh124',
        'AbCdEfGh123',
      ]);
    },
  );

  test(
    'deleted videos are excluded from all queries including includeHidden',
    () async {
      const listId = '01J00000000000000000000020';
      await database.applyOperations([
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000021',
          'dev': 'pc-worker',
          'hlc': '0000000000000100-0000-pc-worker',
          'e': 'list',
          'id': listId,
          'f': {'name': 'Musica', 'deleted': false, 'sort_order': 0},
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000022',
          'dev': 'pc-worker',
          'hlc': '0000000000000101-0000-pc-worker',
          'e': 'video',
          'id': 'VidActive01',
          'f': {
            'title': 'Attivo in lista',
            'channel_name': 'Canale Attivo',
            'first_seen_at': '2026-01-01T00:00:00Z',
          },
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000023',
          'dev': 'pc-worker',
          'hlc': '0000000000000102-0000-pc-worker',
          'e': 'video',
          'id': 'VidDelete01',
          'f': {
            'title': 'Eliminato in lista',
            'channel_name': 'Canale Eliminato',
            'first_seen_at': '2026-01-02T00:00:00Z',
          },
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000024',
          'dev': 'pc-worker',
          'hlc': '0000000000000103-0000-pc-worker',
          'e': 'video',
          'id': 'VidDelete02',
          'f': {
            'title': 'Eliminato in inbox',
            'channel_name': 'Canale Solo Inbox',
            'first_seen_at': '2026-01-03T00:00:00Z',
          },
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000025',
          'dev': 'pc-worker',
          'hlc': '0000000000000104-0000-pc-worker',
          'e': 'video_state',
          'id': 'VidActive01',
          'f': {'list_id': listId, 'source': 'manual'},
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000026',
          'dev': 'pc-worker',
          'hlc': '0000000000000105-0000-pc-worker',
          'e': 'video_state',
          'id': 'VidDelete01',
          'f': {'list_id': listId, 'source': 'manual', 'deleted': true},
        }),
        JournalOperation.fromJson({
          'v': 1,
          'op': '01J00000000000000000000027',
          'dev': 'pc-worker',
          'hlc': '0000000000000106-0000-pc-worker',
          'e': 'video_state',
          'id': 'VidDelete02',
          'f': {'deleted': true},
        }),
      ]);

      expect(await database.videoCount(), 1);
      expect(await database.channels(), ['Canale Attivo']);

      final page = await database.videosPage(listId: listId);
      expect(page.map((v) => v.id), ['VidActive01']);

      final pageWithHidden = await database.videosPage(
        listId: listId,
        includeHidden: true,
      );
      expect(pageWithHidden.map((v) => v.id), ['VidActive01']);

      final inboxPage = await database.videosPage(
        unassignedOnly: true,
        includeHidden: true,
      );
      expect(inboxPage, isEmpty);

      final summaries = await database.listSummaries();
      expect(summaries, hasLength(1));
      expect(summaries.single.total, 1);
      expect(summaries.single.unwatched, 1);

      final inbox = await database.inboxSummary();
      expect(inbox.total, 0);
      expect(inbox.unwatched, 0);

      final picked = await database.randomUnwatchedVideo(
        listId,
        random: _LastIndexRandom(),
      );
      expect(picked?.id, 'VidActive01');
    },
  );
}

class _LastIndexRandom implements Random {
  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => max - 1;
}
