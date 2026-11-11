// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $JournalOperationsTable extends JournalOperations
    with TableInfo<$JournalOperationsTable, StoredOperation> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $JournalOperationsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _opMeta = const VerificationMeta('op');
  @override
  late final GeneratedColumn<String> op = GeneratedColumn<String>(
    'op',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [op, payload];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'journal_operations';
  @override
  VerificationContext validateIntegrity(
    Insertable<StoredOperation> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('op')) {
      context.handle(_opMeta, op.isAcceptableOrUnknown(data['op']!, _opMeta));
    } else if (isInserting) {
      context.missing(_opMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {op};
  @override
  StoredOperation map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StoredOperation(
      op: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}op'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
    );
  }

  @override
  $JournalOperationsTable createAlias(String alias) {
    return $JournalOperationsTable(attachedDatabase, alias);
  }
}

class StoredOperation extends DataClass implements Insertable<StoredOperation> {
  final String op;
  final String payload;
  const StoredOperation({required this.op, required this.payload});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['op'] = Variable<String>(op);
    map['payload'] = Variable<String>(payload);
    return map;
  }

  JournalOperationsCompanion toCompanion(bool nullToAbsent) {
    return JournalOperationsCompanion(op: Value(op), payload: Value(payload));
  }

  factory StoredOperation.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StoredOperation(
      op: serializer.fromJson<String>(json['op']),
      payload: serializer.fromJson<String>(json['payload']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'op': serializer.toJson<String>(op),
      'payload': serializer.toJson<String>(payload),
    };
  }

  StoredOperation copyWith({String? op, String? payload}) =>
      StoredOperation(op: op ?? this.op, payload: payload ?? this.payload);
  StoredOperation copyWithCompanion(JournalOperationsCompanion data) {
    return StoredOperation(
      op: data.op.present ? data.op.value : this.op,
      payload: data.payload.present ? data.payload.value : this.payload,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StoredOperation(')
          ..write('op: $op, ')
          ..write('payload: $payload')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(op, payload);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StoredOperation &&
          other.op == this.op &&
          other.payload == this.payload);
}

class JournalOperationsCompanion extends UpdateCompanion<StoredOperation> {
  final Value<String> op;
  final Value<String> payload;
  final Value<int> rowid;
  const JournalOperationsCompanion({
    this.op = const Value.absent(),
    this.payload = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  JournalOperationsCompanion.insert({
    required String op,
    required String payload,
    this.rowid = const Value.absent(),
  }) : op = Value(op),
       payload = Value(payload);
  static Insertable<StoredOperation> custom({
    Expression<String>? op,
    Expression<String>? payload,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (op != null) 'op': op,
      if (payload != null) 'payload': payload,
      if (rowid != null) 'rowid': rowid,
    });
  }

  JournalOperationsCompanion copyWith({
    Value<String>? op,
    Value<String>? payload,
    Value<int>? rowid,
  }) {
    return JournalOperationsCompanion(
      op: op ?? this.op,
      payload: payload ?? this.payload,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (op.present) {
      map['op'] = Variable<String>(op.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('JournalOperationsCompanion(')
          ..write('op: $op, ')
          ..write('payload: $payload, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $JournalCollisionsTable extends JournalCollisions
    with TableInfo<$JournalCollisionsTable, JournalCollision> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $JournalCollisionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _opMeta = const VerificationMeta('op');
  @override
  late final GeneratedColumn<String> op = GeneratedColumn<String>(
    'op',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [op];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'journal_collisions';
  @override
  VerificationContext validateIntegrity(
    Insertable<JournalCollision> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('op')) {
      context.handle(_opMeta, op.isAcceptableOrUnknown(data['op']!, _opMeta));
    } else if (isInserting) {
      context.missing(_opMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {op};
  @override
  JournalCollision map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return JournalCollision(
      op: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}op'],
      )!,
    );
  }

  @override
  $JournalCollisionsTable createAlias(String alias) {
    return $JournalCollisionsTable(attachedDatabase, alias);
  }
}

class JournalCollision extends DataClass
    implements Insertable<JournalCollision> {
  final String op;
  const JournalCollision({required this.op});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['op'] = Variable<String>(op);
    return map;
  }

  JournalCollisionsCompanion toCompanion(bool nullToAbsent) {
    return JournalCollisionsCompanion(op: Value(op));
  }

  factory JournalCollision.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return JournalCollision(op: serializer.fromJson<String>(json['op']));
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'op': serializer.toJson<String>(op)};
  }

  JournalCollision copyWith({String? op}) =>
      JournalCollision(op: op ?? this.op);
  JournalCollision copyWithCompanion(JournalCollisionsCompanion data) {
    return JournalCollision(op: data.op.present ? data.op.value : this.op);
  }

  @override
  String toString() {
    return (StringBuffer('JournalCollision(')
          ..write('op: $op')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => op.hashCode;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is JournalCollision && other.op == this.op);
}

class JournalCollisionsCompanion extends UpdateCompanion<JournalCollision> {
  final Value<String> op;
  final Value<int> rowid;
  const JournalCollisionsCompanion({
    this.op = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  JournalCollisionsCompanion.insert({
    required String op,
    this.rowid = const Value.absent(),
  }) : op = Value(op);
  static Insertable<JournalCollision> custom({
    Expression<String>? op,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (op != null) 'op': op,
      if (rowid != null) 'rowid': rowid,
    });
  }

  JournalCollisionsCompanion copyWith({Value<String>? op, Value<int>? rowid}) {
    return JournalCollisionsCompanion(
      op: op ?? this.op,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (op.present) {
      map['op'] = Variable<String>(op.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('JournalCollisionsCompanion(')
          ..write('op: $op, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RegisterRowsTable extends RegisterRows
    with TableInfo<$RegisterRowsTable, RegisterRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RegisterRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _entityMeta = const VerificationMeta('entity');
  @override
  late final GeneratedColumn<String> entity = GeneratedColumn<String>(
    'entity',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fieldMeta = const VerificationMeta('field');
  @override
  late final GeneratedColumn<String> field = GeneratedColumn<String>(
    'field',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueJsonMeta = const VerificationMeta(
    'valueJson',
  );
  @override
  late final GeneratedColumn<String> valueJson = GeneratedColumn<String>(
    'value_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _priorityMeta = const VerificationMeta(
    'priority',
  );
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
    'priority',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hlcMeta = const VerificationMeta('hlc');
  @override
  late final GeneratedColumn<String> hlc = GeneratedColumn<String>(
    'hlc',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _opMeta = const VerificationMeta('op');
  @override
  late final GeneratedColumn<String> op = GeneratedColumn<String>(
    'op',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    entity,
    entityId,
    field,
    valueJson,
    priority,
    hlc,
    op,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'register_rows';
  @override
  VerificationContext validateIntegrity(
    Insertable<RegisterRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('entity')) {
      context.handle(
        _entityMeta,
        entity.isAcceptableOrUnknown(data['entity']!, _entityMeta),
      );
    } else if (isInserting) {
      context.missing(_entityMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('field')) {
      context.handle(
        _fieldMeta,
        field.isAcceptableOrUnknown(data['field']!, _fieldMeta),
      );
    } else if (isInserting) {
      context.missing(_fieldMeta);
    }
    if (data.containsKey('value_json')) {
      context.handle(
        _valueJsonMeta,
        valueJson.isAcceptableOrUnknown(data['value_json']!, _valueJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_valueJsonMeta);
    }
    if (data.containsKey('priority')) {
      context.handle(
        _priorityMeta,
        priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta),
      );
    } else if (isInserting) {
      context.missing(_priorityMeta);
    }
    if (data.containsKey('hlc')) {
      context.handle(
        _hlcMeta,
        hlc.isAcceptableOrUnknown(data['hlc']!, _hlcMeta),
      );
    } else if (isInserting) {
      context.missing(_hlcMeta);
    }
    if (data.containsKey('op')) {
      context.handle(_opMeta, op.isAcceptableOrUnknown(data['op']!, _opMeta));
    } else if (isInserting) {
      context.missing(_opMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {entity, entityId, field};
  @override
  RegisterRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RegisterRow(
      entity: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      field: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}field'],
      )!,
      valueJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value_json'],
      )!,
      priority: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}priority'],
      )!,
      hlc: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc'],
      )!,
      op: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}op'],
      )!,
    );
  }

  @override
  $RegisterRowsTable createAlias(String alias) {
    return $RegisterRowsTable(attachedDatabase, alias);
  }
}

class RegisterRow extends DataClass implements Insertable<RegisterRow> {
  final String entity;
  final String entityId;
  final String field;
  final String valueJson;
  final int priority;
  final String hlc;
  final String op;
  const RegisterRow({
    required this.entity,
    required this.entityId,
    required this.field,
    required this.valueJson,
    required this.priority,
    required this.hlc,
    required this.op,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['entity'] = Variable<String>(entity);
    map['entity_id'] = Variable<String>(entityId);
    map['field'] = Variable<String>(field);
    map['value_json'] = Variable<String>(valueJson);
    map['priority'] = Variable<int>(priority);
    map['hlc'] = Variable<String>(hlc);
    map['op'] = Variable<String>(op);
    return map;
  }

  RegisterRowsCompanion toCompanion(bool nullToAbsent) {
    return RegisterRowsCompanion(
      entity: Value(entity),
      entityId: Value(entityId),
      field: Value(field),
      valueJson: Value(valueJson),
      priority: Value(priority),
      hlc: Value(hlc),
      op: Value(op),
    );
  }

  factory RegisterRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RegisterRow(
      entity: serializer.fromJson<String>(json['entity']),
      entityId: serializer.fromJson<String>(json['entityId']),
      field: serializer.fromJson<String>(json['field']),
      valueJson: serializer.fromJson<String>(json['valueJson']),
      priority: serializer.fromJson<int>(json['priority']),
      hlc: serializer.fromJson<String>(json['hlc']),
      op: serializer.fromJson<String>(json['op']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'entity': serializer.toJson<String>(entity),
      'entityId': serializer.toJson<String>(entityId),
      'field': serializer.toJson<String>(field),
      'valueJson': serializer.toJson<String>(valueJson),
      'priority': serializer.toJson<int>(priority),
      'hlc': serializer.toJson<String>(hlc),
      'op': serializer.toJson<String>(op),
    };
  }

  RegisterRow copyWith({
    String? entity,
    String? entityId,
    String? field,
    String? valueJson,
    int? priority,
    String? hlc,
    String? op,
  }) => RegisterRow(
    entity: entity ?? this.entity,
    entityId: entityId ?? this.entityId,
    field: field ?? this.field,
    valueJson: valueJson ?? this.valueJson,
    priority: priority ?? this.priority,
    hlc: hlc ?? this.hlc,
    op: op ?? this.op,
  );
  RegisterRow copyWithCompanion(RegisterRowsCompanion data) {
    return RegisterRow(
      entity: data.entity.present ? data.entity.value : this.entity,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      field: data.field.present ? data.field.value : this.field,
      valueJson: data.valueJson.present ? data.valueJson.value : this.valueJson,
      priority: data.priority.present ? data.priority.value : this.priority,
      hlc: data.hlc.present ? data.hlc.value : this.hlc,
      op: data.op.present ? data.op.value : this.op,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RegisterRow(')
          ..write('entity: $entity, ')
          ..write('entityId: $entityId, ')
          ..write('field: $field, ')
          ..write('valueJson: $valueJson, ')
          ..write('priority: $priority, ')
          ..write('hlc: $hlc, ')
          ..write('op: $op')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(entity, entityId, field, valueJson, priority, hlc, op);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RegisterRow &&
          other.entity == this.entity &&
          other.entityId == this.entityId &&
          other.field == this.field &&
          other.valueJson == this.valueJson &&
          other.priority == this.priority &&
          other.hlc == this.hlc &&
          other.op == this.op);
}

class RegisterRowsCompanion extends UpdateCompanion<RegisterRow> {
  final Value<String> entity;
  final Value<String> entityId;
  final Value<String> field;
  final Value<String> valueJson;
  final Value<int> priority;
  final Value<String> hlc;
  final Value<String> op;
  final Value<int> rowid;
  const RegisterRowsCompanion({
    this.entity = const Value.absent(),
    this.entityId = const Value.absent(),
    this.field = const Value.absent(),
    this.valueJson = const Value.absent(),
    this.priority = const Value.absent(),
    this.hlc = const Value.absent(),
    this.op = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RegisterRowsCompanion.insert({
    required String entity,
    required String entityId,
    required String field,
    required String valueJson,
    required int priority,
    required String hlc,
    required String op,
    this.rowid = const Value.absent(),
  }) : entity = Value(entity),
       entityId = Value(entityId),
       field = Value(field),
       valueJson = Value(valueJson),
       priority = Value(priority),
       hlc = Value(hlc),
       op = Value(op);
  static Insertable<RegisterRow> custom({
    Expression<String>? entity,
    Expression<String>? entityId,
    Expression<String>? field,
    Expression<String>? valueJson,
    Expression<int>? priority,
    Expression<String>? hlc,
    Expression<String>? op,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (entity != null) 'entity': entity,
      if (entityId != null) 'entity_id': entityId,
      if (field != null) 'field': field,
      if (valueJson != null) 'value_json': valueJson,
      if (priority != null) 'priority': priority,
      if (hlc != null) 'hlc': hlc,
      if (op != null) 'op': op,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RegisterRowsCompanion copyWith({
    Value<String>? entity,
    Value<String>? entityId,
    Value<String>? field,
    Value<String>? valueJson,
    Value<int>? priority,
    Value<String>? hlc,
    Value<String>? op,
    Value<int>? rowid,
  }) {
    return RegisterRowsCompanion(
      entity: entity ?? this.entity,
      entityId: entityId ?? this.entityId,
      field: field ?? this.field,
      valueJson: valueJson ?? this.valueJson,
      priority: priority ?? this.priority,
      hlc: hlc ?? this.hlc,
      op: op ?? this.op,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (entity.present) {
      map['entity'] = Variable<String>(entity.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (field.present) {
      map['field'] = Variable<String>(field.value);
    }
    if (valueJson.present) {
      map['value_json'] = Variable<String>(valueJson.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (hlc.present) {
      map['hlc'] = Variable<String>(hlc.value);
    }
    if (op.present) {
      map['op'] = Variable<String>(op.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RegisterRowsCompanion(')
          ..write('entity: $entity, ')
          ..write('entityId: $entityId, ')
          ..write('field: $field, ')
          ..write('valueJson: $valueJson, ')
          ..write('priority: $priority, ')
          ..write('hlc: $hlc, ')
          ..write('op: $op, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MaterializedRecordsTable extends MaterializedRecords
    with TableInfo<$MaterializedRecordsTable, MaterializedRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MaterializedRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _entityMeta = const VerificationMeta('entity');
  @override
  late final GeneratedColumn<String> entity = GeneratedColumn<String>(
    'entity',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fieldsJsonMeta = const VerificationMeta(
    'fieldsJson',
  );
  @override
  late final GeneratedColumn<String> fieldsJson = GeneratedColumn<String>(
    'fields_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [entity, entityId, fieldsJson];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'materialized_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<MaterializedRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('entity')) {
      context.handle(
        _entityMeta,
        entity.isAcceptableOrUnknown(data['entity']!, _entityMeta),
      );
    } else if (isInserting) {
      context.missing(_entityMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('fields_json')) {
      context.handle(
        _fieldsJsonMeta,
        fieldsJson.isAcceptableOrUnknown(data['fields_json']!, _fieldsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_fieldsJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {entity, entityId};
  @override
  MaterializedRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MaterializedRecord(
      entity: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      fieldsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fields_json'],
      )!,
    );
  }

  @override
  $MaterializedRecordsTable createAlias(String alias) {
    return $MaterializedRecordsTable(attachedDatabase, alias);
  }
}

class MaterializedRecord extends DataClass
    implements Insertable<MaterializedRecord> {
  final String entity;
  final String entityId;
  final String fieldsJson;
  const MaterializedRecord({
    required this.entity,
    required this.entityId,
    required this.fieldsJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['entity'] = Variable<String>(entity);
    map['entity_id'] = Variable<String>(entityId);
    map['fields_json'] = Variable<String>(fieldsJson);
    return map;
  }

  MaterializedRecordsCompanion toCompanion(bool nullToAbsent) {
    return MaterializedRecordsCompanion(
      entity: Value(entity),
      entityId: Value(entityId),
      fieldsJson: Value(fieldsJson),
    );
  }

  factory MaterializedRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MaterializedRecord(
      entity: serializer.fromJson<String>(json['entity']),
      entityId: serializer.fromJson<String>(json['entityId']),
      fieldsJson: serializer.fromJson<String>(json['fieldsJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'entity': serializer.toJson<String>(entity),
      'entityId': serializer.toJson<String>(entityId),
      'fieldsJson': serializer.toJson<String>(fieldsJson),
    };
  }

  MaterializedRecord copyWith({
    String? entity,
    String? entityId,
    String? fieldsJson,
  }) => MaterializedRecord(
    entity: entity ?? this.entity,
    entityId: entityId ?? this.entityId,
    fieldsJson: fieldsJson ?? this.fieldsJson,
  );
  MaterializedRecord copyWithCompanion(MaterializedRecordsCompanion data) {
    return MaterializedRecord(
      entity: data.entity.present ? data.entity.value : this.entity,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      fieldsJson: data.fieldsJson.present
          ? data.fieldsJson.value
          : this.fieldsJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MaterializedRecord(')
          ..write('entity: $entity, ')
          ..write('entityId: $entityId, ')
          ..write('fieldsJson: $fieldsJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(entity, entityId, fieldsJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MaterializedRecord &&
          other.entity == this.entity &&
          other.entityId == this.entityId &&
          other.fieldsJson == this.fieldsJson);
}

class MaterializedRecordsCompanion extends UpdateCompanion<MaterializedRecord> {
  final Value<String> entity;
  final Value<String> entityId;
  final Value<String> fieldsJson;
  final Value<int> rowid;
  const MaterializedRecordsCompanion({
    this.entity = const Value.absent(),
    this.entityId = const Value.absent(),
    this.fieldsJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MaterializedRecordsCompanion.insert({
    required String entity,
    required String entityId,
    required String fieldsJson,
    this.rowid = const Value.absent(),
  }) : entity = Value(entity),
       entityId = Value(entityId),
       fieldsJson = Value(fieldsJson);
  static Insertable<MaterializedRecord> custom({
    Expression<String>? entity,
    Expression<String>? entityId,
    Expression<String>? fieldsJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (entity != null) 'entity': entity,
      if (entityId != null) 'entity_id': entityId,
      if (fieldsJson != null) 'fields_json': fieldsJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MaterializedRecordsCompanion copyWith({
    Value<String>? entity,
    Value<String>? entityId,
    Value<String>? fieldsJson,
    Value<int>? rowid,
  }) {
    return MaterializedRecordsCompanion(
      entity: entity ?? this.entity,
      entityId: entityId ?? this.entityId,
      fieldsJson: fieldsJson ?? this.fieldsJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (entity.present) {
      map['entity'] = Variable<String>(entity.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (fieldsJson.present) {
      map['fields_json'] = Variable<String>(fieldsJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MaterializedRecordsCompanion(')
          ..write('entity: $entity, ')
          ..write('entityId: $entityId, ')
          ..write('fieldsJson: $fieldsJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ImportedSegmentsTable extends ImportedSegments
    with TableInfo<$ImportedSegmentsTable, ImportedSegment> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ImportedSegmentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _digestMeta = const VerificationMeta('digest');
  @override
  late final GeneratedColumn<String> digest = GeneratedColumn<String>(
    'digest',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [path, digest];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'imported_segments';
  @override
  VerificationContext validateIntegrity(
    Insertable<ImportedSegment> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('path')) {
      context.handle(
        _pathMeta,
        path.isAcceptableOrUnknown(data['path']!, _pathMeta),
      );
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    if (data.containsKey('digest')) {
      context.handle(
        _digestMeta,
        digest.isAcceptableOrUnknown(data['digest']!, _digestMeta),
      );
    } else if (isInserting) {
      context.missing(_digestMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {path};
  @override
  ImportedSegment map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ImportedSegment(
      path: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}path'],
      )!,
      digest: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}digest'],
      )!,
    );
  }

  @override
  $ImportedSegmentsTable createAlias(String alias) {
    return $ImportedSegmentsTable(attachedDatabase, alias);
  }
}

class ImportedSegment extends DataClass implements Insertable<ImportedSegment> {
  final String path;
  final String digest;
  const ImportedSegment({required this.path, required this.digest});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['path'] = Variable<String>(path);
    map['digest'] = Variable<String>(digest);
    return map;
  }

  ImportedSegmentsCompanion toCompanion(bool nullToAbsent) {
    return ImportedSegmentsCompanion(path: Value(path), digest: Value(digest));
  }

  factory ImportedSegment.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ImportedSegment(
      path: serializer.fromJson<String>(json['path']),
      digest: serializer.fromJson<String>(json['digest']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'path': serializer.toJson<String>(path),
      'digest': serializer.toJson<String>(digest),
    };
  }

  ImportedSegment copyWith({String? path, String? digest}) =>
      ImportedSegment(path: path ?? this.path, digest: digest ?? this.digest);
  ImportedSegment copyWithCompanion(ImportedSegmentsCompanion data) {
    return ImportedSegment(
      path: data.path.present ? data.path.value : this.path,
      digest: data.digest.present ? data.digest.value : this.digest,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ImportedSegment(')
          ..write('path: $path, ')
          ..write('digest: $digest')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(path, digest);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ImportedSegment &&
          other.path == this.path &&
          other.digest == this.digest);
}

class ImportedSegmentsCompanion extends UpdateCompanion<ImportedSegment> {
  final Value<String> path;
  final Value<String> digest;
  final Value<int> rowid;
  const ImportedSegmentsCompanion({
    this.path = const Value.absent(),
    this.digest = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ImportedSegmentsCompanion.insert({
    required String path,
    required String digest,
    this.rowid = const Value.absent(),
  }) : path = Value(path),
       digest = Value(digest);
  static Insertable<ImportedSegment> custom({
    Expression<String>? path,
    Expression<String>? digest,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (path != null) 'path': path,
      if (digest != null) 'digest': digest,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ImportedSegmentsCompanion copyWith({
    Value<String>? path,
    Value<String>? digest,
    Value<int>? rowid,
  }) {
    return ImportedSegmentsCompanion(
      path: path ?? this.path,
      digest: digest ?? this.digest,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (digest.present) {
      map['digest'] = Variable<String>(digest.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ImportedSegmentsCompanion(')
          ..write('path: $path, ')
          ..write('digest: $digest, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalPreferencesTable extends LocalPreferences
    with TableInfo<$LocalPreferencesTable, LocalPreference> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalPreferencesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_preferences';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalPreference> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  LocalPreference map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalPreference(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $LocalPreferencesTable createAlias(String alias) {
    return $LocalPreferencesTable(attachedDatabase, alias);
  }
}

class LocalPreference extends DataClass implements Insertable<LocalPreference> {
  final String key;
  final String value;
  const LocalPreference({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  LocalPreferencesCompanion toCompanion(bool nullToAbsent) {
    return LocalPreferencesCompanion(key: Value(key), value: Value(value));
  }

  factory LocalPreference.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalPreference(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  LocalPreference copyWith({String? key, String? value}) =>
      LocalPreference(key: key ?? this.key, value: value ?? this.value);
  LocalPreference copyWithCompanion(LocalPreferencesCompanion data) {
    return LocalPreference(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalPreference(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalPreference &&
          other.key == this.key &&
          other.value == this.value);
}

class LocalPreferencesCompanion extends UpdateCompanion<LocalPreference> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const LocalPreferencesCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalPreferencesCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<LocalPreference> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalPreferencesCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return LocalPreferencesCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalPreferencesCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $JournalOperationsTable journalOperations =
      $JournalOperationsTable(this);
  late final $JournalCollisionsTable journalCollisions =
      $JournalCollisionsTable(this);
  late final $RegisterRowsTable registerRows = $RegisterRowsTable(this);
  late final $MaterializedRecordsTable materializedRecords =
      $MaterializedRecordsTable(this);
  late final $ImportedSegmentsTable importedSegments = $ImportedSegmentsTable(
    this,
  );
  late final $LocalPreferencesTable localPreferences = $LocalPreferencesTable(
    this,
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    journalOperations,
    journalCollisions,
    registerRows,
    materializedRecords,
    importedSegments,
    localPreferences,
  ];
}

typedef $$JournalOperationsTableCreateCompanionBuilder =
    JournalOperationsCompanion Function({
      required String op,
      required String payload,
      Value<int> rowid,
    });
typedef $$JournalOperationsTableUpdateCompanionBuilder =
    JournalOperationsCompanion Function({
      Value<String> op,
      Value<String> payload,
      Value<int> rowid,
    });

class $$JournalOperationsTableFilterComposer
    extends Composer<_$AppDatabase, $JournalOperationsTable> {
  $$JournalOperationsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get op => $composableBuilder(
    column: $table.op,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );
}

class $$JournalOperationsTableOrderingComposer
    extends Composer<_$AppDatabase, $JournalOperationsTable> {
  $$JournalOperationsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get op => $composableBuilder(
    column: $table.op,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$JournalOperationsTableAnnotationComposer
    extends Composer<_$AppDatabase, $JournalOperationsTable> {
  $$JournalOperationsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get op =>
      $composableBuilder(column: $table.op, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);
}

class $$JournalOperationsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $JournalOperationsTable,
          StoredOperation,
          $$JournalOperationsTableFilterComposer,
          $$JournalOperationsTableOrderingComposer,
          $$JournalOperationsTableAnnotationComposer,
          $$JournalOperationsTableCreateCompanionBuilder,
          $$JournalOperationsTableUpdateCompanionBuilder,
          (
            StoredOperation,
            BaseReferences<
              _$AppDatabase,
              $JournalOperationsTable,
              StoredOperation
            >,
          ),
          StoredOperation,
          PrefetchHooks Function()
        > {
  $$JournalOperationsTableTableManager(
    _$AppDatabase db,
    $JournalOperationsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$JournalOperationsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$JournalOperationsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$JournalOperationsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> op = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => JournalOperationsCompanion(
                op: op,
                payload: payload,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String op,
                required String payload,
                Value<int> rowid = const Value.absent(),
              }) => JournalOperationsCompanion.insert(
                op: op,
                payload: payload,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$JournalOperationsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $JournalOperationsTable,
      StoredOperation,
      $$JournalOperationsTableFilterComposer,
      $$JournalOperationsTableOrderingComposer,
      $$JournalOperationsTableAnnotationComposer,
      $$JournalOperationsTableCreateCompanionBuilder,
      $$JournalOperationsTableUpdateCompanionBuilder,
      (
        StoredOperation,
        BaseReferences<_$AppDatabase, $JournalOperationsTable, StoredOperation>,
      ),
      StoredOperation,
      PrefetchHooks Function()
    >;
typedef $$JournalCollisionsTableCreateCompanionBuilder =
    JournalCollisionsCompanion Function({required String op, Value<int> rowid});
typedef $$JournalCollisionsTableUpdateCompanionBuilder =
    JournalCollisionsCompanion Function({Value<String> op, Value<int> rowid});

class $$JournalCollisionsTableFilterComposer
    extends Composer<_$AppDatabase, $JournalCollisionsTable> {
  $$JournalCollisionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get op => $composableBuilder(
    column: $table.op,
    builder: (column) => ColumnFilters(column),
  );
}

class $$JournalCollisionsTableOrderingComposer
    extends Composer<_$AppDatabase, $JournalCollisionsTable> {
  $$JournalCollisionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get op => $composableBuilder(
    column: $table.op,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$JournalCollisionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $JournalCollisionsTable> {
  $$JournalCollisionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get op =>
      $composableBuilder(column: $table.op, builder: (column) => column);
}

class $$JournalCollisionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $JournalCollisionsTable,
          JournalCollision,
          $$JournalCollisionsTableFilterComposer,
          $$JournalCollisionsTableOrderingComposer,
          $$JournalCollisionsTableAnnotationComposer,
          $$JournalCollisionsTableCreateCompanionBuilder,
          $$JournalCollisionsTableUpdateCompanionBuilder,
          (
            JournalCollision,
            BaseReferences<
              _$AppDatabase,
              $JournalCollisionsTable,
              JournalCollision
            >,
          ),
          JournalCollision,
          PrefetchHooks Function()
        > {
  $$JournalCollisionsTableTableManager(
    _$AppDatabase db,
    $JournalCollisionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$JournalCollisionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$JournalCollisionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$JournalCollisionsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> op = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => JournalCollisionsCompanion(op: op, rowid: rowid),
          createCompanionCallback:
              ({required String op, Value<int> rowid = const Value.absent()}) =>
                  JournalCollisionsCompanion.insert(op: op, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$JournalCollisionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $JournalCollisionsTable,
      JournalCollision,
      $$JournalCollisionsTableFilterComposer,
      $$JournalCollisionsTableOrderingComposer,
      $$JournalCollisionsTableAnnotationComposer,
      $$JournalCollisionsTableCreateCompanionBuilder,
      $$JournalCollisionsTableUpdateCompanionBuilder,
      (
        JournalCollision,
        BaseReferences<
          _$AppDatabase,
          $JournalCollisionsTable,
          JournalCollision
        >,
      ),
      JournalCollision,
      PrefetchHooks Function()
    >;
typedef $$RegisterRowsTableCreateCompanionBuilder =
    RegisterRowsCompanion Function({
      required String entity,
      required String entityId,
      required String field,
      required String valueJson,
      required int priority,
      required String hlc,
      required String op,
      Value<int> rowid,
    });
typedef $$RegisterRowsTableUpdateCompanionBuilder =
    RegisterRowsCompanion Function({
      Value<String> entity,
      Value<String> entityId,
      Value<String> field,
      Value<String> valueJson,
      Value<int> priority,
      Value<String> hlc,
      Value<String> op,
      Value<int> rowid,
    });

class $$RegisterRowsTableFilterComposer
    extends Composer<_$AppDatabase, $RegisterRowsTable> {
  $$RegisterRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get field => $composableBuilder(
    column: $table.field,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get valueJson => $composableBuilder(
    column: $table.valueJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlc => $composableBuilder(
    column: $table.hlc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get op => $composableBuilder(
    column: $table.op,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RegisterRowsTableOrderingComposer
    extends Composer<_$AppDatabase, $RegisterRowsTable> {
  $$RegisterRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get field => $composableBuilder(
    column: $table.field,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get valueJson => $composableBuilder(
    column: $table.valueJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlc => $composableBuilder(
    column: $table.hlc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get op => $composableBuilder(
    column: $table.op,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RegisterRowsTableAnnotationComposer
    extends Composer<_$AppDatabase, $RegisterRowsTable> {
  $$RegisterRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get entity =>
      $composableBuilder(column: $table.entity, builder: (column) => column);

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get field =>
      $composableBuilder(column: $table.field, builder: (column) => column);

  GeneratedColumn<String> get valueJson =>
      $composableBuilder(column: $table.valueJson, builder: (column) => column);

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<String> get hlc =>
      $composableBuilder(column: $table.hlc, builder: (column) => column);

  GeneratedColumn<String> get op =>
      $composableBuilder(column: $table.op, builder: (column) => column);
}

class $$RegisterRowsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RegisterRowsTable,
          RegisterRow,
          $$RegisterRowsTableFilterComposer,
          $$RegisterRowsTableOrderingComposer,
          $$RegisterRowsTableAnnotationComposer,
          $$RegisterRowsTableCreateCompanionBuilder,
          $$RegisterRowsTableUpdateCompanionBuilder,
          (
            RegisterRow,
            BaseReferences<_$AppDatabase, $RegisterRowsTable, RegisterRow>,
          ),
          RegisterRow,
          PrefetchHooks Function()
        > {
  $$RegisterRowsTableTableManager(_$AppDatabase db, $RegisterRowsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RegisterRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RegisterRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RegisterRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> entity = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> field = const Value.absent(),
                Value<String> valueJson = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<String> hlc = const Value.absent(),
                Value<String> op = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RegisterRowsCompanion(
                entity: entity,
                entityId: entityId,
                field: field,
                valueJson: valueJson,
                priority: priority,
                hlc: hlc,
                op: op,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String entity,
                required String entityId,
                required String field,
                required String valueJson,
                required int priority,
                required String hlc,
                required String op,
                Value<int> rowid = const Value.absent(),
              }) => RegisterRowsCompanion.insert(
                entity: entity,
                entityId: entityId,
                field: field,
                valueJson: valueJson,
                priority: priority,
                hlc: hlc,
                op: op,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RegisterRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RegisterRowsTable,
      RegisterRow,
      $$RegisterRowsTableFilterComposer,
      $$RegisterRowsTableOrderingComposer,
      $$RegisterRowsTableAnnotationComposer,
      $$RegisterRowsTableCreateCompanionBuilder,
      $$RegisterRowsTableUpdateCompanionBuilder,
      (
        RegisterRow,
        BaseReferences<_$AppDatabase, $RegisterRowsTable, RegisterRow>,
      ),
      RegisterRow,
      PrefetchHooks Function()
    >;
typedef $$MaterializedRecordsTableCreateCompanionBuilder =
    MaterializedRecordsCompanion Function({
      required String entity,
      required String entityId,
      required String fieldsJson,
      Value<int> rowid,
    });
typedef $$MaterializedRecordsTableUpdateCompanionBuilder =
    MaterializedRecordsCompanion Function({
      Value<String> entity,
      Value<String> entityId,
      Value<String> fieldsJson,
      Value<int> rowid,
    });

class $$MaterializedRecordsTableFilterComposer
    extends Composer<_$AppDatabase, $MaterializedRecordsTable> {
  $$MaterializedRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fieldsJson => $composableBuilder(
    column: $table.fieldsJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MaterializedRecordsTableOrderingComposer
    extends Composer<_$AppDatabase, $MaterializedRecordsTable> {
  $$MaterializedRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fieldsJson => $composableBuilder(
    column: $table.fieldsJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MaterializedRecordsTableAnnotationComposer
    extends Composer<_$AppDatabase, $MaterializedRecordsTable> {
  $$MaterializedRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get entity =>
      $composableBuilder(column: $table.entity, builder: (column) => column);

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get fieldsJson => $composableBuilder(
    column: $table.fieldsJson,
    builder: (column) => column,
  );
}

class $$MaterializedRecordsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MaterializedRecordsTable,
          MaterializedRecord,
          $$MaterializedRecordsTableFilterComposer,
          $$MaterializedRecordsTableOrderingComposer,
          $$MaterializedRecordsTableAnnotationComposer,
          $$MaterializedRecordsTableCreateCompanionBuilder,
          $$MaterializedRecordsTableUpdateCompanionBuilder,
          (
            MaterializedRecord,
            BaseReferences<
              _$AppDatabase,
              $MaterializedRecordsTable,
              MaterializedRecord
            >,
          ),
          MaterializedRecord,
          PrefetchHooks Function()
        > {
  $$MaterializedRecordsTableTableManager(
    _$AppDatabase db,
    $MaterializedRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MaterializedRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MaterializedRecordsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$MaterializedRecordsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> entity = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> fieldsJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MaterializedRecordsCompanion(
                entity: entity,
                entityId: entityId,
                fieldsJson: fieldsJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String entity,
                required String entityId,
                required String fieldsJson,
                Value<int> rowid = const Value.absent(),
              }) => MaterializedRecordsCompanion.insert(
                entity: entity,
                entityId: entityId,
                fieldsJson: fieldsJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MaterializedRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MaterializedRecordsTable,
      MaterializedRecord,
      $$MaterializedRecordsTableFilterComposer,
      $$MaterializedRecordsTableOrderingComposer,
      $$MaterializedRecordsTableAnnotationComposer,
      $$MaterializedRecordsTableCreateCompanionBuilder,
      $$MaterializedRecordsTableUpdateCompanionBuilder,
      (
        MaterializedRecord,
        BaseReferences<
          _$AppDatabase,
          $MaterializedRecordsTable,
          MaterializedRecord
        >,
      ),
      MaterializedRecord,
      PrefetchHooks Function()
    >;
typedef $$ImportedSegmentsTableCreateCompanionBuilder =
    ImportedSegmentsCompanion Function({
      required String path,
      required String digest,
      Value<int> rowid,
    });
typedef $$ImportedSegmentsTableUpdateCompanionBuilder =
    ImportedSegmentsCompanion Function({
      Value<String> path,
      Value<String> digest,
      Value<int> rowid,
    });

class $$ImportedSegmentsTableFilterComposer
    extends Composer<_$AppDatabase, $ImportedSegmentsTable> {
  $$ImportedSegmentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get digest => $composableBuilder(
    column: $table.digest,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ImportedSegmentsTableOrderingComposer
    extends Composer<_$AppDatabase, $ImportedSegmentsTable> {
  $$ImportedSegmentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get digest => $composableBuilder(
    column: $table.digest,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ImportedSegmentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ImportedSegmentsTable> {
  $$ImportedSegmentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => column);

  GeneratedColumn<String> get digest =>
      $composableBuilder(column: $table.digest, builder: (column) => column);
}

class $$ImportedSegmentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ImportedSegmentsTable,
          ImportedSegment,
          $$ImportedSegmentsTableFilterComposer,
          $$ImportedSegmentsTableOrderingComposer,
          $$ImportedSegmentsTableAnnotationComposer,
          $$ImportedSegmentsTableCreateCompanionBuilder,
          $$ImportedSegmentsTableUpdateCompanionBuilder,
          (
            ImportedSegment,
            BaseReferences<
              _$AppDatabase,
              $ImportedSegmentsTable,
              ImportedSegment
            >,
          ),
          ImportedSegment,
          PrefetchHooks Function()
        > {
  $$ImportedSegmentsTableTableManager(
    _$AppDatabase db,
    $ImportedSegmentsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ImportedSegmentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ImportedSegmentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ImportedSegmentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> path = const Value.absent(),
                Value<String> digest = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ImportedSegmentsCompanion(
                path: path,
                digest: digest,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String path,
                required String digest,
                Value<int> rowid = const Value.absent(),
              }) => ImportedSegmentsCompanion.insert(
                path: path,
                digest: digest,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ImportedSegmentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ImportedSegmentsTable,
      ImportedSegment,
      $$ImportedSegmentsTableFilterComposer,
      $$ImportedSegmentsTableOrderingComposer,
      $$ImportedSegmentsTableAnnotationComposer,
      $$ImportedSegmentsTableCreateCompanionBuilder,
      $$ImportedSegmentsTableUpdateCompanionBuilder,
      (
        ImportedSegment,
        BaseReferences<_$AppDatabase, $ImportedSegmentsTable, ImportedSegment>,
      ),
      ImportedSegment,
      PrefetchHooks Function()
    >;
typedef $$LocalPreferencesTableCreateCompanionBuilder =
    LocalPreferencesCompanion Function({
      required String key,
      required String value,
      Value<int> rowid,
    });
typedef $$LocalPreferencesTableUpdateCompanionBuilder =
    LocalPreferencesCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> rowid,
    });

class $$LocalPreferencesTableFilterComposer
    extends Composer<_$AppDatabase, $LocalPreferencesTable> {
  $$LocalPreferencesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalPreferencesTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalPreferencesTable> {
  $$LocalPreferencesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalPreferencesTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalPreferencesTable> {
  $$LocalPreferencesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$LocalPreferencesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalPreferencesTable,
          LocalPreference,
          $$LocalPreferencesTableFilterComposer,
          $$LocalPreferencesTableOrderingComposer,
          $$LocalPreferencesTableAnnotationComposer,
          $$LocalPreferencesTableCreateCompanionBuilder,
          $$LocalPreferencesTableUpdateCompanionBuilder,
          (
            LocalPreference,
            BaseReferences<
              _$AppDatabase,
              $LocalPreferencesTable,
              LocalPreference
            >,
          ),
          LocalPreference,
          PrefetchHooks Function()
        > {
  $$LocalPreferencesTableTableManager(
    _$AppDatabase db,
    $LocalPreferencesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalPreferencesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalPreferencesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalPreferencesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPreferencesCompanion(
                key: key,
                value: value,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                Value<int> rowid = const Value.absent(),
              }) => LocalPreferencesCompanion.insert(
                key: key,
                value: value,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalPreferencesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalPreferencesTable,
      LocalPreference,
      $$LocalPreferencesTableFilterComposer,
      $$LocalPreferencesTableOrderingComposer,
      $$LocalPreferencesTableAnnotationComposer,
      $$LocalPreferencesTableCreateCompanionBuilder,
      $$LocalPreferencesTableUpdateCompanionBuilder,
      (
        LocalPreference,
        BaseReferences<_$AppDatabase, $LocalPreferencesTable, LocalPreference>,
      ),
      LocalPreference,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$JournalOperationsTableTableManager get journalOperations =>
      $$JournalOperationsTableTableManager(_db, _db.journalOperations);
  $$JournalCollisionsTableTableManager get journalCollisions =>
      $$JournalCollisionsTableTableManager(_db, _db.journalCollisions);
  $$RegisterRowsTableTableManager get registerRows =>
      $$RegisterRowsTableTableManager(_db, _db.registerRows);
  $$MaterializedRecordsTableTableManager get materializedRecords =>
      $$MaterializedRecordsTableTableManager(_db, _db.materializedRecords);
  $$ImportedSegmentsTableTableManager get importedSegments =>
      $$ImportedSegmentsTableTableManager(_db, _db.importedSegments);
  $$LocalPreferencesTableTableManager get localPreferences =>
      $$LocalPreferencesTableTableManager(_db, _db.localPreferences);
}
