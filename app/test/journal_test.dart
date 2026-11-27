import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:liste_youtube/core/journal.dart';

void main() {
  group('shared journal fixtures', () {
    for (var index = 1; index <= 9; index++) {
      final name = 'case-${index.toString().padLeft(2, '0')}';
      test(name, () {
        final bytes = File('../spec/fixtures/$name.jsonl').readAsBytesSync();
        final expected = jsonDecode(
          File('../spec/fixtures/$name.expected.json').readAsStringSync(),
        );
        final parsed = parseJournalBytes(bytes);
        final actual = reduceOperations(parsed.operations);

        expect(canonicalBytes(actual), canonicalBytes(expected));
        if (index == 8) {
          expect(parsed.issues, hasLength(1));
          expect(parsed.issues.single.message, contains('Unexpected'));
        }
        if (index == 7) {
          expect(parsed.operations, hasLength(1));
          expect(parsed.issues, hasLength(1));
        }
      });
    }
  });

  test('ignores a final line without LF and retries it on next scan', () {
    const operation =
        '{"v":1,"op":"01J00000000000000000000001","dev":"phone","hlc":"0000000000000100-0000-phone","e":"video","id":"dQw4w9WgXcQ","f":{"title":"video"}}';
    final parsed = parseJournalBytes(utf8.encode(operation));

    expect(parsed.complete, isFalse);
    expect(parsed.operations, isEmpty);
    expect(parsed.issues.single.message, 'incomplete final line');
  });

  test('manual assignment outranks later automatic assignment', () {
    final parsed = parseJournalBytes(
      File('../spec/fixtures/case-03.jsonl').readAsBytesSync(),
    );
    final state = reduceOperations(parsed.operations);
    final fields =
        ((state['records'] as List<Object?>).single
                as Map<String, Object?>)['fields']
            as Map<String, Object?>;

    expect(fields['source'], 'manual');
    expect(fields['score'], isNull);
    expect(fields['suggestions'], isNull);
  });

  test(
    'HLC increments a local counter and observes a bounded remote clock',
    () async {
      final clock = HybridClock(
        'phone',
        last: const HybridLogicalClock(1000, 3, 'phone'),
      );
      final next = await clock.tick(
        nowMs: 1000,
        observed: [const HybridLogicalClock(1000, 7, 'pc-worker')],
      );

      expect(next.toString(), '0000000000001000-0008-phone');
    },
  );

  test('ULID generation returns a valid v1 identifier', () {
    final id = newUlid(now: DateTime.utc(2025), random: _FixedRandom());
    expect(id, matches(RegExp(r'^[0-7][0-9A-HJKMNP-TV-Z]{25}$')));
  });

  test('extracts and deduplicates common YouTube link forms', () {
    expect(
      extractYoutubeIds(
        'Watch https://youtu.be/dQw4w9WgXcQ?t=3, '
        'https://www.youtube.com/watch?feature=share&v=abcdefghijk '
        'https://m.youtube.com/shorts/Zyxwvutsrq0?si=demo '
        'https://youtube.com/live/dQw4w9WgXcQ',
      ),
      ['dQw4w9WgXcQ', 'abcdefghijk', 'Zyxwvutsrq0'],
    );
  });

  test('rejects invalid entity IDs and assignment payloads', () {
    final valid = <String, Object?>{
      'v': 1,
      'op': '01J00000000000000000000001',
      'dev': 'phone',
      'hlc': '0000000000000100-0000-phone',
      'e': 'video_state',
      'id': 'dQw4w9WgXcQ',
      'f': {'list_id': null},
    };

    expect(() => JournalOperation.fromJson(valid), throwsFormatException);
    expect(
      () => JournalOperation.fromJson({...valid, 'id': 'not-an-id'}),
      throwsFormatException,
    );
  });
}

class _FixedRandom implements Random {
  var _value = 0;

  @override
  bool nextBool() => nextInt(2) == 1;

  @override
  double nextDouble() => nextInt(1 << 20) / (1 << 20);

  @override
  int nextInt(int max) => _value++ % max;
}
