import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projexia/api_service.dart';
import 'package:projexia/local_database.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalDatabase database;
  late _TaskApiService api;
  late MockClient client;
  late Map<String, dynamic> remoteTask;
  late List<Map<String, dynamic>> remoteTasks;
  late List<http.Request> requests;
  var reachable = false;
  var returnEmptyTaskOnUpdate = false;
  var failTaskSnapshot = false;
  Completer<void>? taskSnapshotStarted;
  Completer<void>? taskSnapshotGate;

  setUpAll(() {
    sqfliteFfiInit();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    database = LocalDatabase.forTesting(factory: databaseFactoryFfi);
    await database.database;
    remoteTask = {
      'id': 42,
      'project_id': 7,
      'assigned_to': null,
      'task_title': 'Sync task',
      'description': 'Verify task status sync',
      'priority': 'medium',
      'status': 'todo',
      'due_date': null,
    };
    remoteTasks = [remoteTask];
    requests = [];
    reachable = false;
    returnEmptyTaskOnUpdate = false;
    failTaskSnapshot = false;
    taskSnapshotStarted = null;
    taskSnapshotGate = null;
    client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/dashboard')) {
        if (!reachable) throw const SocketException('API offline');
        return _jsonResponse({'data': <String, dynamic>{}});
      }
      if (request.url.path.endsWith('/tasks') && request.method == 'GET') {
        final started = taskSnapshotStarted;
        if (started != null && !started.isCompleted) started.complete();
        await taskSnapshotGate?.future;
        if (failTaskSnapshot) {
          return _jsonResponse({
            'success': false,
            'message': 'Task snapshot failed.',
          }, statusCode: 503);
        }
        return _jsonResponse({'data': remoteTasks});
      }
      if (request.url.path.endsWith('/tasks') && request.method == 'POST') {
        final fields = jsonDecode(request.body) as Map<String, dynamic>;
        final created = {'id': 99, ...fields};
        remoteTasks.add(created);
        return _jsonResponse({'data': created});
      }
      if (request.url.path.endsWith('/tasks/42') && request.method == 'GET') {
        return _jsonResponse({'data': remoteTask});
      }
      if (request.url.path.endsWith('/tasks/42') && request.method == 'PATCH') {
        final fields = jsonDecode(request.body) as Map<String, dynamic>;
        if (returnEmptyTaskOnUpdate) {
          return _jsonResponse({'data': <String, dynamic>{}});
        }
        remoteTask = {...remoteTask, ...fields};
        remoteTasks[0] = remoteTask;
        return _jsonResponse({'data': remoteTask});
      }
      if (request.method == 'GET' &&
          [
            '/groups',
            '/projects',
            '/calendar',
            '/files',
            '/discussions',
            '/notifications',
          ].any(request.url.path.endsWith)) {
        return _jsonResponse({'data': <dynamic>[]});
      }
      if (request.method == 'GET' && (request.url.path.endsWith('/reports'))) {
        return _jsonResponse({'data': <String, dynamic>{}});
      }
      return _jsonResponse({
        'success': false,
        'message': 'Unexpected test request.',
      }, statusCode: 404);
    });
    api = _TaskApiService(client: client, database: database);
  });

  tearDown(() async {
    api.syncService.dispose();
    client.close();
    await database.close();
  });

  tearDownAll(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'offline task status changes sync once using the task record response',
    () async {
      final loaded = await api.getTask(42);
      expect((loaded['task'] as Map)['status'], 'todo');

      await api.updateTask(42, {'status': 'in_progress'});
      await api.updateTask(42, {'status': 'in_progress'});
      expect(await database.pendingCount(), 1);
      expect(
        (await database.readRecord('tasks', 42))?['status'],
        'in_progress',
      );

      await api.syncService.checkAndSync();
      expect(await database.pendingCount(), 1);
      expect(requests.where((request) => request.method == 'PATCH'), isEmpty);

      reachable = true;
      await api.syncService.checkAndSync();
      expect(remoteTask['status'], 'in_progress');
      expect(await database.pendingCount(), 0);
      expect(
        (await database.readRecord('tasks', 42))?['sync_status'],
        'synced',
      );
      expect(api.syncService.lastSuccessfulSync, isNotNull);

      await api.updateTask(42, {'status': 'completed'});
      await api.syncService.checkAndSync();
      expect(remoteTask['status'], 'completed');
      expect(await database.pendingCount(), 0);
      expect(
        requests
            .where((request) => request.method == 'PATCH')
            .map((request) => jsonDecode(request.body)['status'])
            .toList(),
        ['in_progress', 'completed'],
      );
      expect(
        requests
            .where((request) => request.method == 'PATCH')
            .every((request) => request.url.path.endsWith('/tasks/42')),
        isTrue,
      );
      expect((await database.readRecord('tasks', 42))?['status'], 'completed');
    },
  );

  test('empty successful update response keeps the task queued', () async {
    await database.cacheRemoteRecords('tasks', [remoteTask]);
    await api.updateTask(42, {'status': 'in_progress'});
    reachable = true;
    returnEmptyTaskOnUpdate = true;

    await api.syncService.checkAndSync();

    expect(await database.pendingCount(), 1);
    expect((await database.readRecord('tasks', 42))?['sync_status'], 'pending');
    expect(
      api.syncService.lastError,
      contains('The API returned no task record'),
    );
  });

  test(
    'phone-created task uploads and is cached once under its server ID',
    () async {
      final created = await api.createTask({
        'project_id': 7,
        'task_title': 'Created on phone',
        'description': 'Available in the browser after sync',
        'priority': 'medium',
        'status': 'todo',
        'due_date': null,
      });
      final localId = created['id'] as int;
      expect(localId, lessThan(0));
      expect(await database.pendingCount(), 1);

      reachable = true;
      await api.syncService.checkAndSync();

      final cached = await database.readRecords('tasks');
      final matchingRecords = cached
          .where((task) => task['task_title'] == 'Created on phone')
          .toList();
      expect(matchingRecords, hasLength(1));
      expect(matchingRecords.single['id'], 99);
      expect(matchingRecords.single['sync_status'], 'synced');
      expect(
        remoteTasks.where((task) => task['task_title'] == 'Created on phone'),
        hasLength(1),
      );
      expect(await database.pendingCount(), 0);
    },
  );

  test(
    'a change queued during sync is uploaded before sync completes',
    () async {
      reachable = true;
      await database.cacheRemoteRecords('tasks', [remoteTask]);
      final snapshotGate = Completer<void>();
      final snapshotStarted = Completer<void>();
      taskSnapshotGate = snapshotGate;
      taskSnapshotStarted = snapshotStarted;

      final firstSync = api.syncService.checkAndSync();
      await snapshotStarted.future;
      taskSnapshotGate = null;
      taskSnapshotStarted = null;
      await api.updateTask(42, {'status': 'in_progress'});
      snapshotGate.complete();
      await firstSync;

      expect(remoteTask['status'], 'in_progress');
      expect(await database.pendingCount(), 0);
      expect(
        requests.where((request) => request.method == 'PATCH'),
        hasLength(1),
      );
    },
  );

  test(
    'remote task snapshots update SQLite and notify listening screens',
    () async {
      reachable = true;
      await database.cacheRemoteRecords('tasks', [remoteTask]);
      var notifications = 0;
      api.dataRevision.addListener(() => notifications++);
      remoteTask = {...remoteTask, 'task_title': 'Edited in the browser'};
      remoteTasks = [
        remoteTask,
        {
          'id': 43,
          'project_id': 7,
          'assigned_to': null,
          'task_title': 'Created in the browser',
          'description': '',
          'priority': 'low',
          'status': 'todo',
          'due_date': null,
        },
      ];

      expect(await api.pullRemoteSnapshots(), isTrue);
      expect(
        (await database.readRecord('tasks', 42))?['task_title'],
        'Edited in the browser',
      );
      expect(
        (await database.readRecord('tasks', 43))?['task_title'],
        'Created in the browser',
      );
      expect(notifications, 1);
      expect(await api.pullRemoteSnapshots(), isFalse);
      expect(notifications, 1);

      await database.saveLocalRecord('tasks', {
        'id': 42,
        'status': 'in_progress',
      }, operation: 'update');
      remoteTask = {...remoteTask, 'status': 'completed'};
      remoteTasks[0] = remoteTask;
      await api.pullRemoteSnapshots();

      expect(
        (await database.readRecord('tasks', 42))?['status'],
        'in_progress',
      );
      expect(
        (await database.readRecord('tasks', 42))?['sync_status'],
        'conflict',
      );
      expect(await database.conflictCount(), 1);
    },
  );

  test(
    'incomplete remote downloads do not advance last successful sync',
    () async {
      reachable = true;
      failTaskSnapshot = true;

      await api.syncService.checkAndSync();

      expect(api.syncService.lastSuccessfulSync, isNull);
      expect(
        api.syncService.lastError,
        contains('tasks: Task snapshot failed.'),
      );
    },
  );
}

class _TaskApiService extends ApiService {
  _TaskApiService({required super.client, required super.database});

  @override
  Future<String?> getToken() async => 'test-token';
}

http.Response _jsonResponse(
  Map<String, dynamic> body, {
  int statusCode = 200,
}) => http.Response(
  jsonEncode({'success': statusCode < 400, 'message': 'OK', ...body}),
  statusCode,
  headers: const {'content-type': 'application/json'},
);
