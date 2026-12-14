import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class LocalDatabase {
  LocalDatabase._({
    this.factoryOverride,
    this.databaseName = 'projexia_local.db',
  });

  static final LocalDatabase instance = LocalDatabase._();
  @visibleForTesting
  factory LocalDatabase.forTesting({
    required DatabaseFactory factory,
    String databaseName = ':memory:',
  }) => LocalDatabase._(factoryOverride: factory, databaseName: databaseName);

  final DatabaseFactory? factoryOverride;
  final String databaseName;
  static const tables = <String>[
    'user_profile',
    'groups',
    'group_members',
    'projects',
    'tasks',
    'calendar_events',
    'files',
    'discussions',
    'notifications',
    'reports',
  ];

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Database? _database;

  Future<Database> get database async {
    if (!isSupported) {
      throw UnsupportedError(
        'Offline SQLite storage is currently supported on Android and iOS.',
      );
    }
    final dbFactory = factoryOverride ?? databaseFactory;
    final path = databaseName == ':memory:'
        ? databaseName
        : p.join(await dbFactory.getDatabasesPath(), databaseName);
    return _database ??= await dbFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          for (final table in tables.where(
            (table) => table != 'user_profile',
          )) {
            await db.execute('''
            CREATE TABLE $table (
              id INTEGER NOT NULL PRIMARY KEY,
              remote_id INTEGER,
              data TEXT NOT NULL,
              base_data TEXT,
              updated_at TEXT NOT NULL,
              sync_status TEXT NOT NULL DEFAULT 'synced',
              content BLOB
            )
          ''');
          }
          await db.execute('''
          CREATE TABLE user_profile (
            id INTEGER NOT NULL PRIMARY KEY CHECK (id = 1),
            data TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');
          await db.execute('''
          CREATE TABLE sync_queue (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            entity TEXT NOT NULL,
            record_id INTEGER NOT NULL,
            operation TEXT NOT NULL,
            payload TEXT NOT NULL,
            attempts INTEGER NOT NULL DEFAULT 0,
            last_error TEXT,
            created_at TEXT NOT NULL,
            UNIQUE(entity, record_id)
          )
        ''');
          await db.execute('''
          CREATE TABLE sync_conflicts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            entity TEXT NOT NULL,
            record_id INTEGER NOT NULL,
            remote_data TEXT NOT NULL,
            local_data TEXT NOT NULL,
            created_at TEXT NOT NULL,
            UNIQUE(entity, record_id)
          )
        ''');
          await db.execute('''
          CREATE TABLE metadata (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        },
      ),
    );
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }

  Future<List<Map<String, dynamic>>> readRecords(String entity) async {
    _checkEntity(entity);
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT * FROM $entity WHERE id NOT IN '
      '(SELECT record_id FROM sync_queue WHERE entity = ? '
      "AND operation IN ('delete', 'member_remove')) ORDER BY id",
      [entity],
    );
    return rows.map((row) {
      final result = Map<String, dynamic>.from(
        jsonDecode(row['data']! as String) as Map,
      );
      result['id'] = row['id'];
      if (row['remote_id'] != null) result['remote_id'] = row['remote_id'];
      result['sync_status'] = row['sync_status'];
      if (entity == 'files') {
        result['offline_available'] =
            (row['content'] as List<int>?)?.isNotEmpty ?? false;
      }
      return result;
    }).toList();
  }

  Future<Map<String, dynamic>?> readRecord(String entity, int id) async {
    _checkEntity(entity);
    final db = await database;
    final rows = await db.query(entity, where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final row = rows.first;
    final result = Map<String, dynamic>.from(
      jsonDecode(row['data']! as String) as Map,
    );
    result['id'] = row['id'];
    if (row['remote_id'] != null) result['remote_id'] = row['remote_id'];
    result['sync_status'] = row['sync_status'];
    return result;
  }

  Future<bool> cacheRemoteRecords(String entity, List<dynamic> records) async {
    _checkEntity(entity);
    final db = await database;
    var changed = false;
    await db.transaction((txn) async {
      for (final raw in records) {
        if (raw is! Map) continue;
        final record = Map<String, dynamic>.from(raw);
        final id = int.tryParse('${record['id']}');
        if (id == null) continue;
        record.remove('remote_id');
        record.remove('sync_status');
        record.remove('offline_available');
        final rows = await txn.query(
          entity,
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isNotEmpty &&
            (rows.first['sync_status'] == 'pending' ||
                rows.first['sync_status'] == 'conflict')) {
          final base = _decodeMap(rows.first['base_data'] as String?);
          if (rows.first['sync_status'] != 'conflict' &&
              !_mapsEqual(entity, base, record)) {
            await _setConflict(
              txn,
              entity,
              id,
              record,
              _decodeMap(rows.first['data'] as String),
            );
            changed = true;
          }
          continue;
        }
        if (rows.isNotEmpty &&
            _recordsEqual(_decodeMap(rows.first['data'] as String), record)) {
          continue;
        }
        await txn.insert(entity, {
          'id': id,
          'remote_id': id,
          'data': jsonEncode(record),
          'base_data': jsonEncode(record),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'sync_status': 'synced',
          'content': entity == 'files' && rows.isNotEmpty
              ? rows.first['content']
              : null,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        changed = true;
      }
    });
    return changed;
  }

  Future<int> saveLocalRecord(
    String entity,
    Map<String, dynamic> input, {
    required String operation,
  }) async {
    _checkEntity(entity);
    final db = await database;
    return db.transaction((txn) async {
      var record = Map<String, dynamic>.from(input);
      var id = int.tryParse('${record['id']}');
      id ??= -DateTime.now().microsecondsSinceEpoch;
      if (const {'create', 'member_add'}.contains(operation)) {
        record.putIfAbsent(
          'created_at',
          () => DateTime.now().toUtc().toIso8601String(),
        );
      }
      record['id'] = id;
      final existing = await txn.query(
        entity,
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      final old = existing.isEmpty ? null : existing.first;
      if (old != null) {
        record = <String, dynamic>{
          ..._decodeMap(old['data'] as String),
          ...record,
        };
      }
      final storedOperation =
          old?['sync_status'] == 'pending' &&
              await _operationFor(txn, entity, id) == 'create'
          ? 'create'
          : operation;
      final remoteId = old?['remote_id'] as int? ?? (id > 0 ? id : null);
      await txn.insert(entity, {
        'id': id,
        'remote_id': remoteId,
        'data': jsonEncode(record),
        'base_data': old?['base_data'],
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'sync_status': 'pending',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.insert('sync_queue', {
        'entity': entity,
        'record_id': id,
        'operation': storedOperation,
        'payload': jsonEncode(record),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return id;
    });
  }

  Future<void> deleteLocalRecord(
    String entity,
    int id, {
    String operation = 'delete',
    Map<String, dynamic> extra = const {},
  }) async {
    _checkEntity(entity);
    final db = await database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        entity,
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (existing.isEmpty) {
        await txn.insert(entity, {
          'id': id,
          'remote_id': id > 0 ? id : null,
          'data': jsonEncode({'id': id}),
          'base_data': jsonEncode({'id': id}),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'sync_status': 'pending',
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (id < 0 &&
          const {
            'create',
            'member_add',
          }.contains(await _operationFor(txn, entity, id))) {
        await txn.delete(
          'sync_queue',
          where: 'entity = ? AND record_id = ?',
          whereArgs: [entity, id],
        );
        await txn.delete(entity, where: 'id = ?', whereArgs: [id]);
        return;
      }
      final record = existing.isEmpty
          ? <String, dynamic>{'id': id}
          : _decodeMap(existing.first['data'] as String);
      record.addAll(extra);
      await txn.insert('sync_queue', {
        'entity': entity,
        'record_id': id,
        'operation': operation,
        'payload': jsonEncode(record),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.update(
        entity,
        {
          'sync_status': 'pending',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<void> storeFileContent(int id, List<int> bytes) async {
    final db = await database;
    await db.update(
      'files',
      {'content': bytes},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateQueuedPayload(
    String entity,
    int id,
    Map<String, dynamic> payload,
  ) async {
    final db = await database;
    await db.update(
      'sync_queue',
      {'payload': jsonEncode(payload)},
      where: 'entity = ? AND record_id = ?',
      whereArgs: [entity, id],
    );
  }

  Future<List<int>?> readFileContent(int id) async {
    final db = await database;
    final rows = await db.query(
      'files',
      columns: ['content'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['content'] as List<int>?;
  }

  Future<List<Map<String, dynamic>>> pendingOperations() async {
    final db = await database;
    final rows = await db.query('sync_queue', orderBy: 'id');
    return rows.map((row) {
      final result = Map<String, dynamic>.from(row);
      result['payload'] = _decodeMap(row['payload'] as String);
      return result;
    }).toList();
  }

  Future<void> markSyncFailure(int queueId, Object error) async {
    final db = await database;
    await db.rawUpdate(
      'UPDATE sync_queue SET attempts = attempts + 1, last_error = ? WHERE id = ?',
      [error.toString(), queueId],
    );
  }

  Future<void> completeOperation(
    Map<String, dynamic> operation, {
    Map<String, dynamic>? remoteRecord,
  }) async {
    final db = await database;
    final entity = operation['entity']! as String;
    final id = operation['record_id']! as int;
    final action = operation['operation']! as String;
    await db.transaction((txn) async {
      if (action == 'delete' || action == 'member_remove') {
        await txn.delete(entity, where: 'id = ?', whereArgs: [id]);
        await txn.delete(
          'sync_conflicts',
          where: 'entity = ? AND record_id = ?',
          whereArgs: [entity, id],
        );
      } else {
        final payload = Map<String, dynamic>.from(
          operation['payload'] as Map<String, dynamic>,
        );
        final incoming = <String, dynamic>{...payload, ...?remoteRecord};
        final responseId = int.tryParse('${remoteRecord?['id']}');
        final payloadRemoteId = int.tryParse('${payload['remote_id']}');
        final remoteId = responseId != null && responseId > 0
            ? responseId
            : payloadRemoteId != null && payloadRemoteId > 0
            ? payloadRemoteId
            : id > 0
            ? id
            : null;
        final record = Map<String, dynamic>.from(incoming)
          ..remove('remote_id')
          ..remove('sync_status')
          ..remove('offline_available')
          ..remove('bytes_base64');
        final newId = remoteId ?? id;
        record['id'] = newId;
        final previous = await txn.query(
          entity,
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final preservedContent = previous.isEmpty
            ? null
            : previous.first['content'];
        if (newId != id) {
          await txn.delete(entity, where: 'id = ?', whereArgs: [id]);
          await _remapReferences(txn, entity, id, newId);
        }
        await txn.insert(entity, {
          'id': newId,
          'remote_id': newId > 0 ? newId : null,
          'data': jsonEncode(record),
          'base_data': jsonEncode(record),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'sync_status': 'synced',
          'content': preservedContent,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await txn.delete(
          'sync_conflicts',
          where: 'entity = ? AND record_id = ?',
          whereArgs: [entity, id],
        );
      }
      await txn.delete(
        'sync_queue',
        where: 'id = ?',
        whereArgs: [operation['id']],
      );
    });
  }

  Future<void> setLastSuccessfulSync(DateTime dateTime) async {
    final db = await database;
    await db.insert('metadata', {
      'key': 'last_successful_sync',
      'value': dateTime.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<DateTime?> getLastSuccessfulSync() async {
    final db = await database;
    final rows = await db.query(
      'metadata',
      where: 'key = ?',
      whereArgs: ['last_successful_sync'],
      limit: 1,
    );
    return rows.isEmpty
        ? null
        : DateTime.tryParse(rows.first['value']! as String)?.toLocal();
  }

  Future<int> pendingCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM sync_queue',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<int> conflictCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM sync_conflicts',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<List<Map<String, dynamic>>> readConflicts() async {
    final db = await database;
    final rows = await db.query('sync_conflicts', orderBy: 'id');
    return rows.map((row) {
      final result = Map<String, dynamic>.from(row);
      result['remote_data'] = _decodeMap(row['remote_data'] as String);
      result['local_data'] = _decodeMap(row['local_data'] as String);
      return result;
    }).toList();
  }

  Future<void> resolveConflict(
    String entity,
    int id, {
    required bool keepLocal,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final conflicts = await txn.query(
        'sync_conflicts',
        where: 'entity = ? AND record_id = ?',
        whereArgs: [entity, id],
        limit: 1,
      );
      if (conflicts.isEmpty) return;
      final remote = _decodeMap(conflicts.first['remote_data'] as String);
      if (keepLocal) {
        final rows = await txn.query(
          entity,
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final local = _decodeMap(rows.first['data'] as String);
          await txn.update(
            entity,
            {
              'base_data': jsonEncode(remote),
              'sync_status': 'pending',
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [id],
          );
          await txn.update(
            'sync_queue',
            {'payload': jsonEncode(local), 'last_error': null},
            where: 'entity = ? AND record_id = ?',
            whereArgs: [entity, id],
          );
        }
      } else {
        await txn.update(
          entity,
          {
            'data': jsonEncode(remote),
            'base_data': jsonEncode(remote),
            'sync_status': 'synced',
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        await txn.delete(
          'sync_queue',
          where: 'entity = ? AND record_id = ?',
          whereArgs: [entity, id],
        );
      }
      await txn.delete(
        'sync_conflicts',
        where: 'entity = ? AND record_id = ?',
        whereArgs: [entity, id],
      );
    });
  }

  Future<Map<String, dynamic>?> readProfile() async {
    final db = await database;
    final rows = await db.query('user_profile', where: 'id = 1', limit: 1);
    if (rows.isEmpty) return null;
    return _decodeMap(rows.first['data'] as String);
  }

  Future<void> saveProfile(Map<String, dynamic> profile) async {
    final db = await database;
    await db.insert('user_profile', {
      'id': 1,
      'data': jsonEncode(profile),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearAccountData() async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in tables) {
        await txn.delete(table);
      }
      await txn.delete('sync_queue');
      await txn.delete('sync_conflicts');
      await txn.delete('metadata');
    });
  }

  void _checkEntity(String entity) {
    if (!tables.contains(entity) || entity == 'user_profile') {
      throw ArgumentError.value(entity, 'entity', 'Unsupported local entity');
    }
  }

  Future<String?> _operationFor(Transaction txn, String entity, int id) async {
    final rows = await txn.query(
      'sync_queue',
      columns: ['operation'],
      where: 'entity = ? AND record_id = ?',
      whereArgs: [entity, id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['operation'] as String?;
  }

  Future<void> _setConflict(
    Transaction txn,
    String entity,
    int id,
    Map<String, dynamic> remote,
    Map<String, dynamic> local,
  ) async {
    await txn.update(
      entity,
      {'sync_status': 'conflict'},
      where: 'id = ?',
      whereArgs: [id],
    );
    await txn.insert('sync_conflicts', {
      'entity': entity,
      'record_id': id,
      'remote_data': jsonEncode(remote),
      'local_data': jsonEncode(local),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _remapReferences(
    Transaction txn,
    String entity,
    int oldId,
    int newId,
  ) async {
    final field = switch (entity) {
      'groups' => 'group_id',
      'projects' => 'project_id',
      _ => null,
    };
    if (field == null) return;
    for (final table in tables.where((table) => table != 'user_profile')) {
      final rows = await txn.query(table);
      for (final row in rows) {
        final data = _decodeMap(row['data'] as String);
        if (int.tryParse('${data[field]}') != oldId) continue;
        data[field] = newId;
        await txn.update(
          table,
          {'data': jsonEncode(data)},
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    }
    final queued = await txn.query('sync_queue');
    final queueField = entity == 'groups' ? 'group_id' : 'project_id';
    for (final row in queued) {
      final payload = _decodeMap(row['payload'] as String);
      if (int.tryParse('${payload[queueField]}') != oldId) continue;
      payload[queueField] = newId;
      await txn.update(
        'sync_queue',
        {'payload': jsonEncode(payload)},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  Map<String, dynamic> _decodeMap(String? value) {
    if (value == null || value.isEmpty) return {};
    final decoded = jsonDecode(value);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
  }

  bool _mapsEqual(
    String entity,
    Map<String, dynamic> first,
    Map<String, dynamic> second,
  ) {
    final fields = switch (entity) {
      'groups' => const ['group_name', 'description'],
      'projects' => const [
        'group_id',
        'project_name',
        'description',
        'start_date',
        'due_date',
        'status',
      ],
      'tasks' => const [
        'project_id',
        'assigned_to',
        'task_title',
        'description',
        'priority',
        'status',
        'due_date',
      ],
      _ => null,
    };
    if (fields != null) {
      return fields.every((field) {
        final firstValue = first[field];
        final secondValue = second[field];
        if (const {'start_date', 'due_date'}.contains(field)) {
          return '${firstValue ?? ''}'.split('T').first ==
              '${secondValue ?? ''}'.split('T').first;
        }
        return '${firstValue ?? ''}' == '${secondValue ?? ''}';
      });
    }
    return _canonicalJson(first) == _canonicalJson(second);
  }

  bool _recordsEqual(Map<String, dynamic> first, Map<String, dynamic> second) =>
      _canonicalJson(first, includeUpdatedAt: true) ==
      _canonicalJson(second, includeUpdatedAt: true);

  String _canonicalJson(
    Map<String, dynamic> map, {
    bool includeUpdatedAt = false,
  }) {
    dynamic canonical(dynamic value) {
      if (value is Map) {
        final keys = value.keys.map((key) => key.toString()).toList()..sort();
        return {for (final key in keys) key: canonical(value[key])};
      }
      if (value is List) return value.map(canonical).toList();
      return value;
    }

    final normalized = Map<String, dynamic>.from(map)
      ..remove('id')
      ..remove('remote_id')
      ..remove('sync_status')
      ..remove('offline_available');
    if (!includeUpdatedAt) normalized.remove('updated_at');
    return jsonEncode(canonical(normalized));
  }
}
