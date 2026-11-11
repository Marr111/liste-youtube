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
    for (var index = 1; index <= 8; index++) {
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
      for (final entity in ['list', 'video', 'video_state']) {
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
}

class _LastIndexRandom implements Random {
  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => max - 1;
}
