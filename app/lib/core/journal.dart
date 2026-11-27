import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';

const _ulidPattern = r'^[0-7][0-9A-HJKMNP-TV-Z]{25}$';
const _videoIdPattern = r'^[A-Za-z0-9_-]{11}$';
const _deviceIdPattern = r'^[A-Za-z0-9_-]{1,64}$';
const _hlcPattern =
    r'^([0-9]{16})-([0-9]{4})-([A-Za-z0-9][A-Za-z0-9_-]{0,63})$';
const _assignmentFields = {'list_id', 'source', 'score', 'suggestions'};
const _entities = {'video', 'list', 'video_state', 'proposal'};
const _proposalStatuses = {'pending', 'accepted', 'dismissed'};
const _base32 = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

typedef JsonMap = Map<String, Object?>;

String canonicalJson(Object? value) => jsonEncode(_sortJson(value));

List<int> canonicalBytes(Object? value) =>
    utf8.encode('${canonicalJson(value)}\n');

Object? _sortJson(Object? value) {
  if (value is Map) {
    final sorted = SplayTreeMap<String, Object?>();
    for (final entry in value.entries) {
      if (entry.key is! String) {
        throw const FormatException('JSON object keys must be strings');
      }
      sorted[entry.key as String] = _sortJson(entry.value);
    }
    return sorted;
  }
  if (value is List) return value.map(_sortJson).toList(growable: false);
  if (value is double && !value.isFinite) {
    throw const FormatException('JSON numbers must be finite');
  }
  if (value == null || value is String || value is num || value is bool) {
    return value;
  }
  throw FormatException('Unsupported JSON value: ${value.runtimeType}');
}

class HybridLogicalClock implements Comparable<HybridLogicalClock> {
  const HybridLogicalClock(this.physicalMs, this.counter, this.deviceId);

  final int physicalMs;
  final int counter;
  final String deviceId;

  static final _pattern = RegExp(_hlcPattern);

  factory HybridLogicalClock.parse(String value) {
    final match = _pattern.firstMatch(value);
    if (match == null) throw FormatException('Invalid HLC: $value');
    return HybridLogicalClock(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      match.group(3)!,
    );
  }

  @override
  String toString() =>
      '${physicalMs.toString().padLeft(16, '0')}-${counter.toString().padLeft(4, '0')}-$deviceId';

  @override
  int compareTo(HybridLogicalClock other) =>
      toString().compareTo(other.toString());
}

class HybridClock {
  HybridClock(this.deviceId, {this.last, this.maxFutureSkewMs = 300000});

  final String deviceId;
  final int maxFutureSkewMs;
  HybridLogicalClock? last;

  Future<HybridLogicalClock> tick({
    int? nowMs,
    Iterable<HybridLogicalClock> observed = const [],
  }) async {
    final wall = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (wall < 0 || !RegExp(_deviceIdPattern).hasMatch(deviceId)) {
      throw const FormatException('Invalid local clock or device ID');
    }
    final upperBound = wall + maxFutureSkewMs;
    final previous = last;
    if (previous != null && previous.physicalMs > upperBound) {
      throw StateError('Local clock is beyond the permitted future skew');
    }

    final observedClocks = observed.toList(growable: false);
    final candidates = <int>[wall];
    if (previous != null) candidates.add(previous.physicalMs);
    candidates.addAll(
      observedClocks
          .where((clock) => clock.physicalMs <= upperBound)
          .map((clock) => clock.physicalMs),
    );
    final physical = candidates.reduce(max);
    final counters = observedClocks
        .where((clock) => clock.physicalMs == physical)
        .map((clock) => clock.counter)
        .toList();
    if (previous?.physicalMs == physical) counters.add(previous!.counter);
    var counter = counters.isEmpty ? 0 : counters.reduce(max) + 1;
    var nextPhysical = physical;
    if (counter > 9999) {
      if (nowMs != null) {
        throw StateError('HLC counter exhausted within one millisecond');
      }
      do {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        nextPhysical = DateTime.now().millisecondsSinceEpoch;
      } while (nextPhysical <= physical);
      counter = 0;
    }
    return last = HybridLogicalClock(nextPhysical, counter, deviceId);
  }
}

String newUlid({DateTime? now, Random? random}) {
  final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  if (timestamp < 0 || timestamp >= (1 << 48)) {
    throw RangeError.value(timestamp, 'timestamp');
  }
  final source = random ?? Random.secure();
  var entropy = BigInt.zero;
  for (var index = 0; index < 10; index++) {
    entropy = (entropy << 8) | BigInt.from(source.nextInt(256));
  }
  var value = (BigInt.from(timestamp) << 80) | entropy;
  final characters = List<String>.filled(26, '0');
  for (var index = characters.length - 1; index >= 0; index--) {
    characters[index] = _base32[(value & BigInt.from(31)).toInt()];
    value >>= 5;
  }
  return characters.join();
}

class JournalOperation {
  const JournalOperation({
    required this.version,
    required this.op,
    required this.deviceId,
    required this.hlc,
    required this.entity,
    required this.id,
    required this.fields,
  });

  final int version;
  final String op;
  final String deviceId;
  final String hlc;
  final String entity;
  final String id;
  final JsonMap fields;

  factory JournalOperation.fromJson(Object? value) {
    if (value is! Map<String, Object?>) {
      throw const FormatException('Operation must be a JSON object');
    }
    const required = {'v', 'op', 'dev', 'hlc', 'e', 'id', 'f'};
    if (!value.keys.toSet().containsAll(required) ||
        value.keys.toSet().difference(required).isNotEmpty) {
      throw const FormatException('Operation has missing or unexpected fields');
    }
    final version = value['v'];
    if (version is! int || version < 1) {
      throw const FormatException('v must be a positive integer');
    }
    final op = value['op'];
    final deviceId = value['dev'];
    final hlc = value['hlc'];
    final entity = value['e'];
    final id = value['id'];
    final rawFields = value['f'];
    if (op is! String ||
        !RegExp(_ulidPattern).hasMatch(op) ||
        deviceId is! String ||
        !RegExp(_deviceIdPattern).hasMatch(deviceId) ||
        hlc is! String ||
        entity is! String ||
        !_entities.contains(entity) ||
        id is! String ||
        rawFields is! Map<String, Object?> ||
        rawFields.isEmpty) {
      throw const FormatException('Operation contains invalid fields');
    }
    final clock = HybridLogicalClock.parse(hlc);
    if (clock.deviceId != deviceId) {
      throw const FormatException('HLC device ID must match dev');
    }
    final idPattern = (entity == 'list' || entity == 'proposal')
        ? _ulidPattern
        : _videoIdPattern;
    if (!RegExp(idPattern).hasMatch(id)) {
      throw FormatException('Invalid $entity id');
    }
    _validateFields(rawFields);
    if (entity == 'proposal') {
      final createdListId = rawFields['created_list_id'];
      if (createdListId != null &&
          (createdListId is! String ||
              !RegExp(_ulidPattern).hasMatch(createdListId))) {
        throw const FormatException('created_list_id must be a ULID or null');
      }
      final proposalStatus = rawFields['status'];
      if (proposalStatus != null &&
          (proposalStatus is! String ||
              !_proposalStatuses.contains(proposalStatus))) {
        throw const FormatException(
          'proposal status must be pending, accepted, dismissed, or null',
        );
      }
    }
    final assignment = rawFields.keys.toSet().intersection(_assignmentFields);
    if (entity == 'video_state' && assignment.isNotEmpty) {
      if (!{'manual', 'auto'}.contains(rawFields['source']) ||
          !rawFields.containsKey('list_id')) {
        throw const FormatException(
          'Assignment updates require list_id and source',
        );
      }
      final listId = rawFields['list_id'];
      if (listId != null &&
          (listId is! String || !RegExp(_ulidPattern).hasMatch(listId))) {
        throw const FormatException('list_id must be a ULID or null');
      }
      final score = rawFields['score'];
      if (score != null && (score is! num || score < -1 || score > 1)) {
        throw const FormatException('score must be in [-1, 1] or null');
      }
      final suggestions = rawFields['suggestions'];
      if (suggestions != null) {
        if (suggestions is! List || suggestions.length > 3) {
          throw const FormatException(
            'suggestions must contain at most 3 items',
          );
        }
        for (final item in suggestions) {
          if (item is! Map<String, Object?> ||
              item.keys.toSet().difference({'list_id', 'score'}).isNotEmpty ||
              !item.keys.toSet().containsAll({'list_id', 'score'}) ||
              item['list_id'] is! String ||
              !RegExp(_ulidPattern).hasMatch(item['list_id'] as String) ||
              item['score'] is! num ||
              (item['score'] as num) < -1 ||
              (item['score'] as num) > 1) {
            throw const FormatException('Invalid suggestion item');
          }
        }
      }
    }
    return JournalOperation(
      version: version,
      op: op,
      deviceId: deviceId,
      hlc: hlc,
      entity: entity,
      id: id,
      fields: Map<String, Object?>.unmodifiable(rawFields),
    );
  }

  JsonMap toJson() => {
    'v': version,
    'op': op,
    'dev': deviceId,
    'hlc': hlc,
    'e': entity,
    'id': id,
    'f': fields,
  };

  String get canonicalPayload => canonicalJson(toJson());
}

void _validateFields(Map<String, Object?> fields) {
  for (final entry in fields.entries) {
    _sortJson(entry.value);
    final value = entry.value;
    switch (entry.key) {
      case 'title':
      case 'channel_id':
      case 'channel_name':
      case 'description_snippet':
      case 'name':
      case 'description':
      case 'color':
      case 'icon':
      case 'note':
      case 'status':
      case 'first_seen_at':
      case 'last_seen_at':
      case 'enriched_at':
      case 'last_opened_at':
      case 'signature':
      case 'suggested_name':
      case 'created_list_id':
        if (value != null && value is! String) {
          throw FormatException('${entry.key} must be a string or null');
        }
      case 'duration_s':
      case 'score':
        if (value != null && (value is! num || !value.isFinite)) {
          throw FormatException('${entry.key} must be a finite number or null');
        }
      case 'wl_position':
      case 'sort_order':
      case 'size':
        if (value != null && value is! int) {
          throw FormatException('${entry.key} must be an integer or null');
        }
      case 'keywords':
      case 'top_channels':
      case 'representative_videos':
      case 'video_ids':
        if (value != null && value is! List) {
          throw FormatException('${entry.key} must be a list or null');
        }
      case 'is_short':
      case 'archived':
      case 'deleted':
      case 'watched':
      case 'hidden':
        if (value != null && value is! bool) {
          throw FormatException('${entry.key} must be a boolean or null');
        }
    }
  }
}

class JournalIssue {
  const JournalIssue(this.line, this.message);
  final int line;
  final String message;
}

class ParsedSegment {
  const ParsedSegment({
    required this.operations,
    required this.issues,
    required this.complete,
  });

  final List<JournalOperation> operations;
  final List<JournalIssue> issues;
  final bool complete;
}

ParsedSegment parseJournalBytes(List<int> bytes) {
  final operations = <JournalOperation>[];
  final issues = <JournalIssue>[];
  final byId = <String, JournalOperation>{};
  final collisions = <String>{};
  var start = 0;
  var lineNumber = 0;
  while (start < bytes.length) {
    final newline = bytes.indexOf(10, start);
    if (newline < 0) {
      lineNumber++;
      issues.add(JournalIssue(lineNumber, 'incomplete final line'));
      break;
    }
    lineNumber++;
    final line = bytes.sublist(start, newline);
    start = newline + 1;
    if (line.every((byte) => byte == 32 || byte == 9 || byte == 13)) {
      issues.add(JournalIssue(lineNumber, 'empty line'));
      continue;
    }
    try {
      final decoded = jsonDecode(utf8.decode(line));
      if (decoded is Map<String, Object?> && decoded['v'] != 1) {
        issues.add(JournalIssue(lineNumber, 'unsupported version'));
        continue;
      }
      final operation = JournalOperation.fromJson(decoded);
      if (operation.version != 1) {
        issues.add(JournalIssue(lineNumber, 'unsupported version'));
        continue;
      }
      final previous = byId[operation.op];
      if (previous == null) {
        byId[operation.op] = operation;
      } else if (previous.canonicalPayload != operation.canonicalPayload) {
        collisions.add(operation.op);
        issues.add(JournalIssue(lineNumber, 'operation ID collision'));
      }
    } on FormatException catch (error) {
      issues.add(JournalIssue(lineNumber, error.message));
    }
  }
  for (final entry in byId.entries) {
    if (!collisions.contains(entry.key)) operations.add(entry.value);
  }
  return ParsedSegment(
    operations: operations,
    issues: issues,
    complete: bytes.isEmpty || bytes.last == 10,
  );
}

class _Register {
  const _Register(this.value, this.priority, this.hlc, this.op);
  final Object? value;
  final int priority;
  final String hlc;
  final String op;

  bool outranks(_Register other) {
    if (priority != other.priority) return priority > other.priority;
    final clockComparison = hlc.compareTo(other.hlc);
    if (clockComparison != 0) return clockComparison > 0;
    return op.compareTo(other.op) > 0;
  }
}

JsonMap reduceOperations(Iterable<JournalOperation> input) {
  final operations = <String, JournalOperation>{};
  final collisions = <String>{};
  for (final operation in input) {
    final previous = operations[operation.op];
    if (previous == null) {
      operations[operation.op] = operation;
    } else if (previous.canonicalPayload != operation.canonicalPayload) {
      collisions.add(operation.op);
    }
  }
  final registers = <String, _Register>{};
  for (final operation in operations.values) {
    if (collisions.contains(operation.op) || operation.version != 1) continue;
    final fields = operation.fields;
    final assignment =
        operation.entity == 'video_state' &&
        fields.keys.toSet().intersection(_assignmentFields).isNotEmpty;
    if (assignment) {
      final source = fields['source'] as String;
      final value = <String, Object?>{
        'list_id': fields['list_id'],
        'source': source,
        'score': source == 'auto' ? fields['score'] : null,
        'suggestions': source == 'auto' ? fields['suggestions'] : null,
      };
      _consider(
        registers,
        operation,
        '@assignment',
        value,
        source == 'manual' ? 1 : 0,
      );
    }
    for (final entry in fields.entries) {
      if (assignment && _assignmentFields.contains(entry.key)) continue;
      _consider(registers, operation, entry.key, entry.value, 0);
    }
  }

  final records = <String, Map<String, Object?>>{};
  final recordKeys = registers.keys.toList()..sort();
  for (final key in recordKeys) {
    final parts = key.split('\u0000');
    final recordKey = '${parts[0]}\u0000${parts[1]}';
    final fields = records.putIfAbsent(recordKey, () => SplayTreeMap());
    final register = registers[key]!;
    if (parts[2] == '@assignment') {
      fields.addAll(register.value as Map<String, Object?>);
    } else {
      fields[parts[2]] = register.value;
    }
  }
  final keys = records.keys.toList()..sort();
  return {
    'records': [
      for (final key in keys)
        {
          'entity': key.split('\u0000')[0],
          'id': key.split('\u0000')[1],
          'fields': records[key],
        },
    ],
  };
}

void _consider(
  Map<String, _Register> registers,
  JournalOperation operation,
  String field,
  Object? value,
  int priority,
) {
  final key = '${operation.entity}\u0000${operation.id}\u0000$field';
  final candidate = _Register(value, priority, operation.hlc, operation.op);
  final existing = registers[key];
  if (existing == null || candidate.outranks(existing)) {
    registers[key] = candidate;
  }
}

List<String> extractYoutubeIds(String text) {
  final candidates = RegExp(
    r"""(?:https?://)?(?:www\.|m\.)?(?:youtube\.com|youtu\.be)/[^\s<>"']+""",
    caseSensitive: false,
  ).allMatches(text);
  final ids = <String>[];
  final seen = <String>{};
  for (final match in candidates) {
    var raw = match.group(0)!;
    raw = raw.replaceFirst(RegExp(r"""^[<("']+"""), '');
    raw = raw.replaceFirst(RegExp(r'[.,;!?)\]]+$'), '');
    if (!raw.startsWith(RegExp(r'https?://', caseSensitive: false))) {
      raw = 'https://$raw';
    }
    final uri = Uri.tryParse(raw);
    if (uri == null) continue;
    String? id;
    if (uri.host.toLowerCase().endsWith('youtu.be')) {
      id = uri.pathSegments.isEmpty ? null : uri.pathSegments.first;
    } else if (uri.host.toLowerCase().endsWith('youtube.com')) {
      if (uri.path == '/watch') {
        id = uri.queryParameters['v'];
      } else if (uri.pathSegments.length >= 2 &&
          {'shorts', 'live', 'embed', 'v'}.contains(uri.pathSegments.first)) {
        id = uri.pathSegments[1];
      }
    }
    if (id != null && RegExp(_videoIdPattern).hasMatch(id) && seen.add(id)) {
      ids.add(id);
    }
  }
  return ids;
}

String youtubeThumbnail(String videoId) =>
    'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';
