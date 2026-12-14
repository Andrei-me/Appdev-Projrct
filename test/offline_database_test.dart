import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projexia/local_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late LocalDatabase database;

  setUpAll(() {
    sqfliteFfiInit();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  setUp(() async {
    database = LocalDatabase.forTesting(factory: databaseFactoryFfi);
    await database.database;
  });

  tearDown(() async {
    await database.close();
  });

  tearDownAll(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'remaps dependent offline records after a group is created remotely',
    () async {
      final temporaryGroupId = await database.saveLocalRecord('groups', {
        'group_name': 'Offline group',
      }, operation: 'create');
      final temporaryProjectId = await database.saveLocalRecord('projects', {
        'group_id': temporaryGroupId,
        'project_name': 'Offline project',
      }, operation: 'create');

      final groupOperation = (await database.pendingOperations()).first;
      await database.completeOperation(
        groupOperation,
        remoteRecord: {'id': 42, 'group_name': 'Offline group'},
      );

      final project = await database.readRecord('projects', temporaryProjectId);
      expect(project?['group_id'], 42);
      final projectOperation = (await database.pendingOperations()).single;
      expect((projectOperation['payload'] as Map)['group_id'], 42);

      await database.completeOperation(
        projectOperation,
        remoteRecord: {'id': 81, 'project_name': 'Offline project'},
      );
      expect(await database.readRecord('projects', 81), isNotNull);
      expect(await database.pendingCount(), 0);
    },
  );

  test(
    'preserves local edits and records remote conflicts for resolution',
    () async {
      await database.cacheRemoteRecords('projects', [
        {
          'id': 9,
          'group_id': 2,
          'project_name': 'Original',
          'status': 'pending',
        },
      ]);
      await database.saveLocalRecord('projects', {
        'id': 9,
        'project_name': 'Local edit',
      }, operation: 'update');
      await database.cacheRemoteRecords('projects', [
        {
          'id': 9,
          'group_id': 2,
          'project_name': 'Server edit',
          'status': 'pending',
        },
      ]);

      expect(
        (await database.readRecord('projects', 9))?['project_name'],
        'Local edit',
      );
      expect(await database.conflictCount(), 1);
      await database.resolveConflict('projects', 9, keepLocal: false);
      expect(
        (await database.readRecord('projects', 9))?['project_name'],
        'Server edit',
      );
      expect(await database.pendingCount(), 0);
    },
  );

  test(
    'cancels a queued create when its temporary record is deleted',
    () async {
      final id = await database.saveLocalRecord('tasks', {
        'project_id': 3,
        'task_title': 'Temporary task',
      }, operation: 'create');

      await database.deleteLocalRecord('tasks', id);

      expect(await database.readRecord('tasks', id), isNull);
      expect(await database.pendingCount(), 0);
    },
  );

  test(
    'keeps edits to a not-yet-synced record in its create operation',
    () async {
      final id = await database.saveLocalRecord('tasks', {
        'project_id': 3,
        'task_title': 'Draft',
      }, operation: 'create');

      await database.saveLocalRecord('tasks', {
        'id': id,
        'task_title': 'Updated draft',
      }, operation: 'update');

      final operation = (await database.pendingOperations()).single;
      expect(operation['operation'], 'create');
      expect((operation['payload'] as Map)['task_title'], 'Updated draft');
    },
  );
}
