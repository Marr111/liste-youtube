import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

import '../core/journal.dart';

part 'database.g.dart';

@DataClassName('StoredOperation')
class JournalOperations extends Table {
  TextColumn get op => text()();
  TextColumn get payload => text()();

  @override
  Set<Column<Object>> get primaryKey => {op};
}

class JournalCollisions extends Table {
  TextColumn get op => text()();

  @override
  Set<Column<Object>> get primaryKey => {op};
}

class RegisterRows extends Table {
  TextColumn get entity => text()();
  TextColumn get entityId => text().named('entity_id')();
  TextColumn get field => text()();
  TextColumn get valueJson => text().named('value_json')();
  IntColumn get priority => integer()();
  TextColumn get hlc => text()();
  TextColumn get op => text()();

  @override
  Set<Column<Object>> get primaryKey => {entity, entityId, field};
}

class MaterializedRecords extends Table {
  TextColumn get entity => text()();
  TextColumn get entityId => text().named('entity_id')();
  TextColumn get fieldsJson => text().named('fields_json')();

  @override
  Set<Column<Object>> get primaryKey => {entity, entityId};
}

class ImportedSegments extends Table {
  TextColumn get path => text()();
  TextColumn get digest => text()();

  @override
  Set<Column<Object>> get primaryKey => {path};
}

class LocalPreferences extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    JournalOperations,
    JournalCollisions,
    RegisterRows,
    MaterializedRecords,
    ImportedSegments,
    LocalPreferences,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  static Future<AppDatabase> open() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    final file = File(
      '${directory.path}${Platform.pathSeparator}wlsorter.sqlite',
    );
    return AppDatabase(NativeDatabase.createInBackground(file));
  }

  static AppDatabase inMemory() => AppDatabase(NativeDatabase.memory());

  @override
  int get schemaVersion => 1;

  Future<int> applyOperations(
    Iterable<JournalOperation> operations, {
    ({String path, String digest})? segment,
    Iterable<({String path, String digest})> segments = const [],
  }) {
    return transaction(() async {
      final digests = <String, String>{};
      for (final item in [...segments, ?segment]) {
        final previous = digests[item.path];
        if (previous != null && previous != item.digest) {
          throw StateError(
            'Conflicting digests for journal segment: ${item.path}',
          );
        }
        digests[item.path] = item.digest;
      }
      final missingSegments = <({String path, String digest})>[];
      for (final item in digests.entries) {
        final existingSegment = await (select(
          importedSegments,
        )..where((row) => row.path.equals(item.key))).getSingleOrNull();
        if (existingSegment != null) {
          if (existingSegment.digest != item.value) {
            throw StateError('A sealed journal segment changed: ${item.key}');
          }
        } else {
          missingSegments.add((path: item.key, digest: item.value));
        }
      }

      var applied = 0;
      var rebuild = false;
      for (final operation in operations) {
        final collision = await (select(
          journalCollisions,
        )..where((row) => row.op.equals(operation.op))).getSingleOrNull();
        if (collision != null) continue;

        final payload = operation.canonicalPayload;
        final existing = await (select(
          journalOperations,
        )..where((row) => row.op.equals(operation.op))).getSingleOrNull();
        if (existing != null) {
          if (existing.payload == payload) continue;
          await (delete(
            journalOperations,
          )..where((row) => row.op.equals(operation.op))).go();
          await into(journalCollisions).insert(
            JournalCollisionsCompanion.insert(op: operation.op),
            mode: InsertMode.insertOrIgnore,
          );
          rebuild = true;
          continue;
        }

        await into(journalOperations).insert(
          JournalOperationsCompanion.insert(op: operation.op, payload: payload),
        );
        await _applyOperation(operation);
        applied++;
      }

      if (rebuild) await _rebuildProjection();
      for (final item in missingSegments) {
        await into(importedSegments).insert(
          ImportedSegmentsCompanion.insert(
            path: item.path,
            digest: item.digest,
          ),
        );
      }
      return applied;
    });
  }

  Future<void> _applyOperation(JournalOperation operation) async {
    final fields = operation.fields;
    final hasAssignment =
        operation.entity == 'video_state' &&
        fields.keys.toSet().intersection({
          'list_id',
          'source',
          'score',
          'suggestions',
        }).isNotEmpty;
    if (hasAssignment) {
      final source = fields['source'] as String;
      await _upsertRegister(operation, '@assignment', {
        'list_id': fields['list_id'],
        'source': source,
        'score': source == 'auto' ? fields['score'] : null,
        'suggestions': source == 'auto' ? fields['suggestions'] : null,
      }, source == 'manual' ? 1 : 0);
    }
    for (final entry in fields.entries) {
      if (hasAssignment &&
          const {
            'list_id',
            'source',
            'score',
            'suggestions',
          }.contains(entry.key)) {
        continue;
      }
      await _upsertRegister(operation, entry.key, entry.value, 0);
    }
    await _refreshMaterialized(operation.entity, operation.id);
  }

  Future<void> _upsertRegister(
    JournalOperation operation,
    String field,
    Object? value,
    int priority,
  ) async {
    final previous =
        await (select(registerRows)..where(
              (row) =>
                  row.entity.equals(operation.entity) &
                  row.entityId.equals(operation.id) &
                  row.field.equals(field),
            ))
            .getSingleOrNull();
    if (previous != null) {
      final priorityComparison = priority.compareTo(previous.priority);
      final clockComparison = operation.hlc.compareTo(previous.hlc);
      final rankComparison = priorityComparison != 0
          ? priorityComparison
          : clockComparison != 0
          ? clockComparison
          : operation.op.compareTo(previous.op);
      if (rankComparison <= 0) return;
    }
    await into(registerRows).insertOnConflictUpdate(
      RegisterRowsCompanion.insert(
        entity: operation.entity,
        entityId: operation.id,
        field: field,
        valueJson: canonicalJson(value),
        priority: priority,
        hlc: operation.hlc,
        op: operation.op,
      ),
    );
  }

  Future<void> _refreshMaterialized(String entity, String entityId) async {
    final registers =
        await (select(registerRows)..where(
              (row) =>
                  row.entity.equals(entity) & row.entityId.equals(entityId),
            ))
            .get();
    final fields = <String, Object?>{};
    for (final register in registers) {
      final value = jsonDecode(register.valueJson);
      if (register.field == '@assignment') {
        fields.addAll(value as Map<String, Object?>);
      } else {
        fields[register.field] = value;
      }
    }
    if (fields.isEmpty) {
      await (delete(materializedRecords)..where(
            (row) => row.entity.equals(entity) & row.entityId.equals(entityId),
          ))
          .go();
    } else {
      await into(materializedRecords).insertOnConflictUpdate(
        MaterializedRecordsCompanion.insert(
          entity: entity,
          entityId: entityId,
          fieldsJson: canonicalJson(fields),
        ),
      );
    }
  }

  Future<void> _rebuildProjection() async {
    await delete(registerRows).go();
    await delete(materializedRecords).go();
    final operations = await select(journalOperations).get();
    for (final row in operations) {
      await _applyOperation(JournalOperation.fromJson(jsonDecode(row.payload)));
    }
  }

  Future<List<JournalOperation>> allOperations() async {
    final rows = await select(journalOperations).get();
    return rows
        .map((row) => JournalOperation.fromJson(jsonDecode(row.payload)))
        .toList(growable: false);
  }

  Future<List<MaterializedRecord>> records(String entity) =>
      (select(materializedRecords)
            ..where((row) => row.entity.equals(entity))
            ..orderBy([(row) => OrderingTerm.asc(row.entityId)]))
          .get();

  Future<Map<String, Object?>?> record(String entity, String id) async {
    final row =
        await (select(materializedRecords)..where(
              (item) => item.entity.equals(entity) & item.entityId.equals(id),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return jsonDecode(row.fieldsJson) as Map<String, Object?>;
  }

  ({String where, List<Variable<Object>> variables}) _videoFilterClause({
    String? search,
    String? listId,
    bool unassignedOnly = false,
    bool? watched,
    bool? shorts,
    int? durationBucket,
    String? channel,
    bool includeHidden = false,
  }) {
    final conditions = <String>[
      "v.entity = 'video'",
      "COALESCE(json_extract(s.fields_json, '\$.deleted'), 0) = 0",
    ];
    final variables = <Variable<Object>>[];
    void add(String condition, Object? value) {
      conditions.add(condition);
      variables.add(Variable<Object>(value));
    }

    if (!includeHidden) {
      conditions.add(
        "COALESCE(json_extract(s.fields_json, '\$.hidden'), 0) = 0",
      );
    }
    if (listId != null) {
      add("json_extract(s.fields_json, '\$.list_id') = ?", listId);
    } else if (unassignedOnly) {
      conditions.add("l.entity_id IS NULL");
    }
    if (watched != null) {
      add(
        "COALESCE(json_extract(s.fields_json, '\$.watched'), 0) = ?",
        watched ? 1 : 0,
      );
    }
    if (shorts != null) {
      add(
        "COALESCE(json_extract(v.fields_json, '\$.is_short'), 0) = ?",
        shorts ? 1 : 0,
      );
    }
    if (channel != null && channel.isNotEmpty) {
      add("json_extract(v.fields_json, '\$.channel_name') = ?", channel);
    }
    if (search != null && search.trim().isNotEmpty) {
      conditions.add(
        "(json_extract(v.fields_json, '\$.title') LIKE ? COLLATE NOCASE "
        "OR json_extract(v.fields_json, '\$.channel_name') LIKE ? COLLATE NOCASE)",
      );
      final pattern = '%${search.trim()}%';
      variables
        ..add(Variable<String>(pattern))
        ..add(Variable<String>(pattern));
    }
    switch (durationBucket) {
      case 0:
        conditions.add("json_extract(v.fields_json, '\$.duration_s') < 600");
      case 1:
        conditions.add(
          "json_extract(v.fields_json, '\$.duration_s') >= 600 "
          "AND json_extract(v.fields_json, '\$.duration_s') < 1800",
        );
      case 2:
        conditions.add(
          "json_extract(v.fields_json, '\$.duration_s') >= 1800 "
          "AND json_extract(v.fields_json, '\$.duration_s') < 3600",
        );
      case 3:
        conditions.add("json_extract(v.fields_json, '\$.duration_s') >= 3600");
    }
    return (where: conditions.join(' AND '), variables: variables);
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
  }) async {
    final filter = _videoFilterClause(
      search: search,
      listId: listId,
      unassignedOnly: unassignedOnly,
      watched: watched,
      shorts: shorts,
      durationBucket: durationBucket,
      channel: channel,
      includeHidden: includeHidden,
    );
    final rows = await customSelect('''
SELECT v.entity_id AS video_id
FROM materialized_records AS v
LEFT JOIN materialized_records AS s
  ON s.entity = 'video_state' AND s.entity_id = v.entity_id
LEFT JOIN materialized_records AS l
  ON l.entity = 'list'
 AND l.entity_id = json_extract(s.fields_json, '\$.list_id')
 AND COALESCE(json_extract(l.fields_json, '\$.deleted'), 0) = 0
WHERE ${filter.where}
''', variables: filter.variables).get();
    return rows
        .map((row) => row.read<String>('video_id'))
        .toList(growable: false);
  }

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
  }) async {
    final filter = _videoFilterClause(
      search: search,
      listId: listId,
      unassignedOnly: unassignedOnly,
      watched: watched,
      shorts: shorts,
      durationBucket: durationBucket,
      channel: channel,
      includeHidden: includeHidden,
    );
    final variables = <Variable<Object>>[...filter.variables];
    final sort = switch (order) {
      'oldest' =>
        "json_extract(v.fields_json, '\$.first_seen_at') ASC, "
            "COALESCE(json_extract(v.fields_json, '\$.wl_position'), 2147483647) ASC",
      'duration' =>
        "CASE WHEN json_extract(v.fields_json, '\$.duration_s') IS NULL THEN 1 ELSE 0 END ASC, "
            "json_extract(v.fields_json, '\$.duration_s') ASC",
      'channel' =>
        "json_extract(v.fields_json, '\$.channel_name') COLLATE NOCASE ASC",
      _ =>
        "json_extract(v.fields_json, '\$.first_seen_at') DESC, "
            "COALESCE(json_extract(v.fields_json, '\$.wl_position'), 2147483647) ASC",
    };
    variables
      ..add(Variable<int>(limit))
      ..add(Variable<int>(offset));
    final rows = await customSelect('''
SELECT v.entity_id AS video_id,
       v.fields_json AS video_fields,
       COALESCE(s.fields_json, '{}') AS state_fields
FROM materialized_records AS v
LEFT JOIN materialized_records AS s
  ON s.entity = 'video_state' AND s.entity_id = v.entity_id
LEFT JOIN materialized_records AS l
  ON l.entity = 'list'
 AND l.entity_id = json_extract(s.fields_json, '\$.list_id')
 AND COALESCE(json_extract(l.fields_json, '\$.deleted'), 0) = 0
WHERE ${filter.where}
ORDER BY $sort, v.entity_id
LIMIT ? OFFSET ?
''', variables: variables).get();
    return rows
        .map(
          (row) => VideoRecord(
            id: row.read<String>('video_id'),
            video:
                jsonDecode(row.read<String>('video_fields'))
                    as Map<String, Object?>,
            state:
                jsonDecode(row.read<String>('state_fields'))
                    as Map<String, Object?>,
          ),
        )
        .toList(growable: false);
  }

  Future<VideoRecord?> randomUnwatchedVideo(
    String listId, {
    Random? random,
  }) async {
    const candidates = '''
FROM materialized_records AS v
JOIN materialized_records AS s
  ON s.entity = 'video_state' AND s.entity_id = v.entity_id
WHERE v.entity = 'video'
  AND json_extract(s.fields_json, '\$.list_id') = ?
  AND COALESCE(json_extract(s.fields_json, '\$.watched'), 0) = 0
  AND COALESCE(json_extract(s.fields_json, '\$.hidden'), 0) = 0
  AND COALESCE(json_extract(s.fields_json, '\$.deleted'), 0) = 0
''';
    return transaction(() async {
      final count = await customSelect(
        'SELECT COUNT(*) AS video_count $candidates',
        variables: [Variable<String>(listId)],
      ).getSingle();
      final videoCount = count.read<int>('video_count');
      if (videoCount == 0) return null;
      final offset = (random ?? Random.secure()).nextInt(videoCount);
      final row = await customSelect(
        '''
SELECT v.entity_id AS video_id,
       v.fields_json AS video_fields,
       s.fields_json AS state_fields
$candidates
ORDER BY v.entity_id
LIMIT 1 OFFSET ?
''',
        variables: [Variable<String>(listId), Variable<int>(offset)],
      ).getSingleOrNull();
      if (row == null) return null;
      return VideoRecord(
        id: row.read<String>('video_id'),
        video:
            jsonDecode(row.read<String>('video_fields'))
                as Map<String, Object?>,
        state:
            jsonDecode(row.read<String>('state_fields'))
                as Map<String, Object?>,
      );
    });
  }

  Future<List<ListSummary>> listSummaries() async {
    const query = '''
SELECT l.entity_id AS list_id,
       l.fields_json AS list_fields,
       COUNT(v.entity_id) AS total_count,
       COALESCE(SUM(
         CASE WHEN v.entity_id IS NOT NULL
               AND COALESCE(json_extract(s.fields_json, '\$.watched'), 0) = 0
              THEN 1 ELSE 0 END
       ), 0) AS unwatched_count
FROM materialized_records AS l
LEFT JOIN materialized_records AS s
  ON s.entity = 'video_state'
 AND json_extract(s.fields_json, '\$.list_id') = l.entity_id
 AND COALESCE(json_extract(s.fields_json, '\$.hidden'), 0) = 0
 AND COALESCE(json_extract(s.fields_json, '\$.deleted'), 0) = 0
LEFT JOIN materialized_records AS v
  ON v.entity = 'video' AND v.entity_id = s.entity_id
WHERE l.entity = 'list' AND COALESCE(json_extract(l.fields_json, '\$.deleted'), 0) = 0
GROUP BY l.entity_id
ORDER BY COALESCE(json_extract(l.fields_json, '\$.sort_order'), 999999), l.entity_id
''';
    final rows = await customSelect(query).get();
    return rows
        .map(
          (row) => ListSummary(
            id: row.read<String>('list_id'),
            fields:
                jsonDecode(row.read<String>('list_fields'))
                    as Map<String, Object?>,
            total: row.read<int>('total_count'),
            unwatched: row.read<int>('unwatched_count'),
          ),
        )
        .toList(growable: false);
  }

  Future<ListSummary> inboxSummary() async {
    const query = '''
SELECT COUNT(v.entity_id) AS total_count,
       COALESCE(SUM(
         CASE WHEN v.entity_id IS NOT NULL
               AND COALESCE(json_extract(s.fields_json, '\$.watched'), 0) = 0
              THEN 1 ELSE 0 END
       ), 0) AS unwatched_count
FROM materialized_records AS v
LEFT JOIN materialized_records AS s
  ON s.entity = 'video_state' AND s.entity_id = v.entity_id
LEFT JOIN materialized_records AS l
  ON l.entity = 'list'
 AND l.entity_id = json_extract(s.fields_json, '\$.list_id')
 AND COALESCE(json_extract(l.fields_json, '\$.deleted'), 0) = 0
WHERE v.entity = 'video'
  AND l.entity_id IS NULL
  AND COALESCE(json_extract(s.fields_json, '\$.hidden'), 0) = 0
  AND COALESCE(json_extract(s.fields_json, '\$.deleted'), 0) = 0
''';
    final row = await customSelect(query).getSingle();
    return ListSummary(
      id: '',
      fields: const {'name': 'Da smistare'},
      total: row.read<int>('total_count'),
      unwatched: row.read<int>('unwatched_count'),
    );
  }

  Future<int> videoCount() async {
    final row = await customSelect("""
SELECT COUNT(*) AS count
FROM materialized_records AS v
LEFT JOIN materialized_records AS s
  ON s.entity = 'video_state' AND s.entity_id = v.entity_id
WHERE v.entity = 'video'
  AND COALESCE(json_extract(s.fields_json, '\$.deleted'), 0) = 0
""").getSingle();
    return row.read<int>('count');
  }

  Future<List<String>> channels() async {
    final rows = await customSelect("""
SELECT DISTINCT json_extract(v.fields_json, '\$.channel_name') AS channel
FROM materialized_records AS v
LEFT JOIN materialized_records AS s
  ON s.entity = 'video_state' AND s.entity_id = v.entity_id
WHERE v.entity = 'video'
  AND json_extract(v.fields_json, '\$.channel_name') IS NOT NULL
  AND COALESCE(json_extract(s.fields_json, '\$.deleted'), 0) = 0
ORDER BY channel COLLATE NOCASE
""").get();
    return rows.map((row) => row.read<String>('channel')).toList();
  }

  Future<String?> setting(String key) async => (await (select(
    localPreferences,
  )..where((row) => row.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setSetting(String key, String value) =>
      into(localPreferences).insertOnConflictUpdate(
        LocalPreferencesCompanion.insert(key: key, value: value),
      );

  Future<int> operationCount() async {
    final count = journalOperations.op.count();
    final query = selectOnly(journalOperations)..addColumns([count]);
    return (await query.getSingle()).read(count)!;
  }

  Future<List<ProposalSummary>> pendingProposals() async {
    const query = '''
SELECT entity_id AS proposal_id, fields_json
FROM materialized_records
WHERE entity = 'proposal'
  AND COALESCE(json_extract(fields_json, '\$.status'), 'pending') = 'pending'
  AND COALESCE(json_extract(fields_json, '\$.deleted'), 0) = 0
ORDER BY COALESCE(json_extract(fields_json, '\$.size'), 0) DESC, entity_id ASC
''';
    final rows = await customSelect(query).get();
    return rows
        .map(
          (row) => ProposalSummary(
            id: row.read<String>('proposal_id'),
            fields:
                jsonDecode(row.read<String>('fields_json'))
                    as Map<String, Object?>,
          ),
        )
        .toList(growable: false);
  }
}

class VideoRecord {
  const VideoRecord({
    required this.id,
    required this.video,
    required this.state,
  });

  final String id;
  final Map<String, Object?> video;
  final Map<String, Object?> state;
}

class ListSummary {
  const ListSummary({
    required this.id,
    required this.fields,
    required this.total,
    required this.unwatched,
  });

  final String id;
  final Map<String, Object?> fields;
  final int total;
  final int unwatched;
}

class ProposalSummary {
  const ProposalSummary({required this.id, required this.fields});

  final String id;
  final Map<String, Object?> fields;

  String get suggestedName =>
      fields['suggested_name'] as String? ?? 'Nuova lista';

  String get description => fields['description'] as String? ?? '';

  int get size => (fields['size'] as num?)?.toInt() ?? videoIds.length;

  List<String> get keywords => (fields['keywords'] as List<Object?>? ?? const [])
      .whereType<String>()
      .toList(growable: false);

  List<Map<String, Object?>> get topChannels =>
      (fields['top_channels'] as List<Object?>? ?? const [])
          .whereType<Map<String, Object?>>()
          .toList(growable: false);

  List<Map<String, Object?>> get representativeVideos =>
      (fields['representative_videos'] as List<Object?>? ?? const [])
          .whereType<Map<String, Object?>>()
          .toList(growable: false);

  List<String> get videoIds =>
      (fields['video_ids'] as List<Object?>? ?? const [])
          .whereType<String>()
          .toList(growable: false);
}
