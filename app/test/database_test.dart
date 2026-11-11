import 'dart:convert';
import 'dart:io';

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
}
