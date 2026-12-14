import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'local_database.dart';
import 'offline_auth_service.dart';
import 'offline_sync.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.errors = const {}});

  final String message;
  final int? statusCode;
  final Map<String, dynamic> errors;

  @override
  String toString() => message;
}

class ApiService {
  ApiService({http.Client? client, LocalDatabase? database})
    : _client = client ?? http.Client(),
      _offlineAuth = OfflineAuthService(),
      _database = database ?? LocalDatabase.instance;

  final http.Client _client;
  final OfflineAuthService _offlineAuth;
  final LocalDatabase _database;
  final ValueNotifier<bool> sessionExpired = ValueNotifier(false);
  final ValueNotifier<int> dataRevision = ValueNotifier(0);
  late final OfflineSyncService syncService = OfflineSyncService(
    this,
    _database,
  );

  void notifyDataChanged() => dataRevision.value++;

  Future<String?> getToken() => _offlineAuth.readToken();

  Future<Map<String, dynamic>> getCurrentProfile() async =>
      await _offlineAuth.readProfile() ?? {};

  Future<bool> hasOfflineSession() =>
      _offlineAuth.hasPreviouslyAuthenticatedSession();

  Future<void> clearSession() => _offlineAuth.clear();

  Future<Map<String, dynamic>> login({
    required String login,
    required String password,
  }) async {
    final result = await post('/auth/login', {
      'login': login,
      'password': password,
    }, authenticated: false);
    await _saveAuthResult(result);
    await syncService.start();
    if (sessionExpired.value) {
      throw ApiException('The API rejected the session returned by login.');
    }
    return result;
  }

  Future<Map<String, dynamic>> register({
    required String fullname,
    required String username,
    required String email,
    required String password,
  }) async {
    final result = await post('/auth/register', {
      'fullname': fullname,
      'username': username,
      'email': email,
      'password': password,
    }, authenticated: false);
    await _saveAuthResult(result);
    await syncService.start();
    if (sessionExpired.value) {
      throw ApiException(
        'The API rejected the session returned by registration.',
      );
    }
    return result;
  }

  Future<void> logout() async {
    await syncService.stop();
    try {
      await post('/auth/logout', const {}, authenticated: true);
    } on ApiException {
      // Logout is also local: the API cannot revoke a stateless token.
    } finally {
      await clearSession();
    }
  }

  Future<Map<String, dynamic>> getDashboard() async {
    Map<String, dynamic>? cached;
    if (LocalDatabase.isSupported) {
      cached = await _database.readRecord('reports', 0);
    }
    if (cached != null && await _preferLocalData()) {
      return {
        'success': true,
        'data': await _localDashboard() ?? cached['dashboard'],
      };
    }
    try {
      final response = await get('/dashboard');
      if (LocalDatabase.isSupported) {
        await _database.cacheRemoteRecords('reports', [
          {'id': 0, 'dashboard': response['data']},
        ]);
      }
      return response;
    } on ApiException catch (error) {
      syncService.reportApiError(
        error.message,
        reachable: error.statusCode != null,
      );
      if (!_canUseCachedResponse(error)) rethrow;
      if (LocalDatabase.isSupported) {
        final local = await _localDashboard();
        if (local != null) return {'success': true, 'data': local};
      }
      if (cached != null) {
        return {'success': true, 'data': cached['dashboard']};
      }
      rethrow;
    }
  }

  Future<List<dynamic>> getProjects() => _cachedList('projects', '/projects');

  Future<List<dynamic>> getTasks() => _cachedList('tasks', '/tasks');

  Future<List<dynamic>> getNotifications() =>
      _cachedList('notifications', '/notifications');

  Future<Map<String, dynamic>> get(String path) async {
    return _request('GET', path);
  }

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = true,
  }) => _request('POST', path, body: body, authenticated: authenticated);

  Future<Map<String, dynamic>> patch(
    String path, [
    Map<String, dynamic> body = const {},
  ]) => _request('PATCH', path, body: body);

  Future<Map<String, dynamic>> put(
    String path, [
    Map<String, dynamic> body = const {},
  ]) => _request('PUT', path, body: body);

  Future<Map<String, dynamic>> delete(String path) => _request('DELETE', path);

  Future<List<dynamic>> getGroups() => _cachedList('groups', '/groups');

  Future<Map<String, dynamic>> createGroup({
    required String name,
    String? description,
  }) => _saveLocal('groups', {
    'group_name': name,
    'description': description,
  }, operation: 'create');

  Future<Map<String, dynamic>> updateGroup(
    int id, {
    required String name,
    String? description,
  }) => _saveLocal('groups', {
    'id': id,
    'group_name': name,
    'description': description,
  }, operation: 'update');

  Future<Map<String, dynamic>> getGroup(int id) async {
    Map<String, dynamic>? cachedGroup;
    List<Map<String, dynamic>> cachedMembers = const [];
    if (LocalDatabase.isSupported) {
      cachedGroup = await _database.readRecord('groups', id);
      cachedMembers = (await _database.readRecords('group_members'))
          .where((member) => '${member['group_id']}' == '$id')
          .toList();
    }
    if (cachedGroup != null && await _preferLocalData()) {
      return {'group': cachedGroup, 'members': cachedMembers};
    }
    try {
      final data = _dataMap(await get('/groups/$id'));
      final group = _asMap(data['group']);
      if (LocalDatabase.isSupported && group.isNotEmpty) {
        await _database.cacheRemoteRecords('groups', [group]);
        final members = _asList(data['members']).map((raw) {
          final member = _asMap(raw)..['group_id'] = id;
          return member;
        }).toList();
        await _database.cacheRemoteRecords('group_members', members);
      }
      return data;
    } on ApiException catch (error) {
      syncService.reportApiError(
        error.message,
        reachable: error.statusCode != null,
      );
      if (!_canUseCachedResponse(error)) rethrow;
      if (cachedGroup == null) rethrow;
      return {'group': cachedGroup, 'members': cachedMembers};
    }
  }

  Future<List<dynamic>> getGroupMembers(int id) async =>
      (await getGroup(id))['members'] as List<dynamic>? ?? const [];

  Future<Map<String, dynamic>> addGroupMember(int id, String identifier) async {
    final member = await _saveLocal('group_members', {
      'group_id': id,
      'identifier': identifier,
      'username': identifier,
      'role': 'member',
    }, operation: 'member_add');
    return member;
  }

  Future<void> removeGroupMember(int groupId, int memberId) => _deleteLocal(
    'group_members',
    memberId,
    extra: {'group_id': groupId},
    operation: 'member_remove',
  );

  Future<Map<String, dynamic>> createProject({
    required int groupId,
    required String name,
    String? description,
    String? startDate,
    String? dueDate,
    String status = 'pending',
  }) => _saveLocal('projects', {
    'group_id': groupId,
    'project_name': name,
    'description': description,
    'start_date': startDate,
    'due_date': dueDate,
    'status': status,
  }, operation: 'create');

  Future<Map<String, dynamic>> getProject(int id) async {
    final cached = LocalDatabase.isSupported
        ? await _database.readRecord('projects', id)
        : null;
    if (cached != null && await _preferLocalData()) {
      return {
        'project': cached,
        'members': const <dynamic>[],
        'tasks': (await _database.readRecords('tasks'))
            .where((task) => '${task['project_id']}' == '$id')
            .toList(),
        'files': (await _database.readRecords('files'))
            .where((file) => '${file['project_id']}' == '$id')
            .toList(),
      };
    }
    try {
      final data = _dataMap(await get('/projects/$id'));
      final project = _asMap(data['project']);
      if (LocalDatabase.isSupported && project.isNotEmpty) {
        await _database.cacheRemoteRecords('projects', [project]);
        await _database.cacheRemoteRecords(
          'tasks',
          _asList(data['tasks']).map((item) {
            final task = _asMap(item)..['project_id'] = id;
            return task;
          }).toList(),
        );
        await _database.cacheRemoteRecords(
          'files',
          _asList(data['files']).map((item) {
            final file = _asMap(item)..['project_id'] = id;
            return file;
          }).toList(),
        );
      }
      return data;
    } on ApiException catch (error) {
      syncService.reportApiError(
        error.message,
        reachable: error.statusCode != null,
      );
      if (!_canUseCachedResponse(error)) rethrow;
      if (cached == null) rethrow;
      return {
        'project': cached,
        'members': const <dynamic>[],
        'tasks': (await _database.readRecords('tasks'))
            .where((task) => '${task['project_id']}' == '$id')
            .toList(),
        'files': (await _database.readRecords('files'))
            .where((file) => '${file['project_id']}' == '$id')
            .toList(),
      };
    }
  }

  Future<Map<String, dynamic>> updateProject(
    int id,
    Map<String, dynamic> fields,
  ) => _saveLocal('projects', {'id': id, ...fields}, operation: 'update');

  Future<void> deleteProject(int id) => _deleteLocal('projects', id);

  Future<Map<String, dynamic>> createTask(Map<String, dynamic> fields) =>
      _saveLocal('tasks', fields, operation: 'create');

  Future<Map<String, dynamic>> getTask(int id) async {
    final cached = LocalDatabase.isSupported
        ? await _database.readRecord('tasks', id)
        : null;
    if (cached != null && await _preferLocalData()) return {'task': cached};
    try {
      final data = _dataMap(await get('/tasks/$id'));
      final task = _taskRecordFromData(data, expectedId: id);
      if (LocalDatabase.isSupported && task.isNotEmpty) {
        await _database.cacheRemoteRecords('tasks', [task]);
      }
      return {'task': task};
    } on ApiException catch (error) {
      syncService.reportApiError(
        error.message,
        reachable: error.statusCode != null,
      );
      if (!_canUseCachedResponse(error)) rethrow;
      if (cached != null) return {'task': cached};
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateTask(
    int id,
    Map<String, dynamic> fields,
  ) => _saveLocal('tasks', {'id': id, ...fields}, operation: 'update');

  Future<void> deleteTask(int id) => _deleteLocal('tasks', id);

  Future<List<dynamic>> getCalendar() =>
      _cachedList('calendar_events', '/calendar');

  Future<List<dynamic>> getFiles({int? projectId}) async {
    final list = await _cachedList(
      'files',
      '/files${projectId == null ? '' : '?project_id=$projectId'}',
    );
    if (projectId == null) return list;
    return list
        .where((raw) => '${_asMap(raw)['project_id']}' == '$projectId')
        .toList();
  }

  Future<Map<String, dynamic>> uploadFile({
    required int projectId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (!LocalDatabase.isSupported) {
      return _uploadFileOnline(
        projectId: projectId,
        fileName: fileName,
        bytes: bytes,
      );
    }
    final id = await _database.saveLocalRecord('files', {
      'project_id': projectId,
      'file_name': fileName,
      'uploaded_at': DateTime.now().toIso8601String(),
      'offline_available': true,
    }, operation: 'create');
    final file =
        await _database.readRecord('files', id) ??
        {'id': id, 'project_id': projectId, 'file_name': fileName};
    await _database.storeFileContent(id, bytes);
    await _database.updateQueuedPayload('files', id, file);
    await syncService.requestSync();
    return file;
  }

  Future<Uint8List> downloadFile(int id) async {
    if (LocalDatabase.isSupported) {
      final cached = await _database.readFileContent(id);
      if (cached != null && cached.isNotEmpty) {
        return Uint8List.fromList(cached);
      }
      if (!syncService.online) {
        throw ApiException(
          'This file is not stored on this device. Reconnect and download it first to use it offline.',
        );
      }
    }
    final baseUrl = await ApiConfig.getBaseUrl();
    final uri = Uri.parse('$baseUrl/files/$id/download');
    try {
      final response = await _client
          .get(uri, headers: await _headers(true))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 401 || response.statusCode == 403) {
          await clearSession();
          sessionExpired.value = true;
        }
        _decodeResponse(response);
        throw ApiException(
          'File download failed.',
          statusCode: response.statusCode,
        );
      }
      if (LocalDatabase.isSupported) {
        await _database.storeFileContent(id, response.bodyBytes);
      }
      return response.bodyBytes;
    } catch (error) {
      if (error is ApiException) rethrow;
      throw ApiException(
        'Unable to download the file: $error. Check the API connection and the backend CORS allowlist for this browser origin.',
      );
    }
  }

  Future<void> deleteFile(int id) => _deleteLocal('files', id);

  Future<List<dynamic>> getDiscussions({int? projectId}) async {
    final list = await _cachedList(
      'discussions',
      '/discussions${projectId == null ? '' : '?project_id=$projectId'}',
    );
    if (projectId == null) return list;
    return list
        .where((raw) => '${_asMap(raw)['project_id']}' == '$projectId')
        .toList();
  }

  Future<void> postDiscussion({
    required int projectId,
    required String message,
  }) async {
    final profile = LocalDatabase.isSupported
        ? await _database.readProfile()
        : null;
    await _saveLocal('discussions', {
      'project_id': projectId,
      'message': message,
      'fullname': profile?['fullname'] ?? 'You',
      'created_at': DateTime.now().toIso8601String(),
    }, operation: 'create');
  }

  Future<void> markNotificationRead(int id) async {
    if (!LocalDatabase.isSupported) {
      await patch('/notifications/$id');
      return;
    }
    final item = await _database.readRecord('notifications', id);
    if (item == null) return;
    await _saveLocal('notifications', {
      ...item,
      'is_read': 1,
    }, operation: 'update');
  }

  Future<void> markAllNotificationsRead() async {
    if (!LocalDatabase.isSupported) {
      await patch('/notifications/read-all');
      return;
    }
    final notifications = await _database.readRecords('notifications');
    for (final item in notifications.where(
      (item) => '${item['is_read']}' != '1' && item['is_read'] != true,
    )) {
      final id = int.tryParse('${item['id']}');
      if (id == null) continue;
      await _saveLocal('notifications', {
        ...item,
        'is_read': 1,
      }, operation: 'update');
    }
  }

  Future<Map<String, dynamic>> getReports() async {
    Map<String, dynamic>? cached;
    if (LocalDatabase.isSupported) {
      cached = await _database.readRecord('reports', 1);
    }
    if (cached != null && await _preferLocalData()) {
      return {
        'success': true,
        'data': await _localReports() ?? cached['report'],
      };
    }
    try {
      final response = await get('/reports');
      if (LocalDatabase.isSupported) {
        await _database.cacheRemoteRecords('reports', [
          {'id': 1, 'report': response['data']},
        ]);
      }
      return response;
    } on ApiException catch (error) {
      syncService.reportApiError(
        error.message,
        reachable: error.statusCode != null,
      );
      if (!_canUseCachedResponse(error)) rethrow;
      if (LocalDatabase.isSupported) {
        final local = await _localReports();
        if (local != null) return {'success': true, 'data': local};
      }
      if (cached != null) return {'success': true, 'data': cached['report']};
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> _localDashboard() async {
    final projects = await _database.readRecords('projects');
    final tasks = await _database.readRecords('tasks');
    if (projects.isEmpty && tasks.isEmpty) return null;
    final completed = tasks
        .where((task) => task['status'] == 'completed')
        .length;
    final upcoming =
        <Map<String, dynamic>>[
          for (final task in tasks)
            if (_isUpcoming(task['due_date']))
              {
                'item_type': 'task',
                'title': task['task_title'] ?? 'Task deadline',
                'project_name': task['project_name'] ?? '',
                'due_date': task['due_date'],
              },
          for (final project in projects)
            if (_isUpcoming(project['due_date']))
              {
                'item_type': 'project',
                'title': project['project_name'] ?? 'Project deadline',
                'project_name': project['project_name'] ?? '',
                'due_date': project['due_date'],
              },
        ]..sort((first, second) {
          return '${first['due_date']}'.compareTo('${second['due_date']}');
        });
    return {
      'summary': {
        'projects': projects.length,
        'tasks': tasks.length,
        'completed': completed,
        'pending': tasks.length - completed,
      },
      'upcoming': upcoming,
    };
  }

  Future<Map<String, dynamic>?> _localReports() async {
    final projects = await _database.readRecords('projects');
    final tasks = await _database.readRecords('tasks');
    if (projects.isEmpty && tasks.isEmpty) return null;
    final projectReports = projects.map((project) {
      final projectTasks = tasks
          .where((task) => '${task['project_id']}' == '${project['id']}')
          .toList();
      final completed = projectTasks
          .where((task) => task['status'] == 'completed')
          .length;
      return {
        ...project,
        'task_count': projectTasks.length,
        'completed_count': completed,
      };
    }).toList();
    final completed = tasks
        .where((task) => task['status'] == 'completed')
        .length;
    final percent = tasks.isEmpty ? 0 : (completed * 100 ~/ tasks.length);
    return {
      'summary': {
        'projects': projects.length,
        'completed_projects': projects
            .where((project) => project['status'] == 'completed')
            .length,
        'tasks': tasks.length,
        'completed_tasks': completed,
        'completion_percent': percent,
      },
      'projects': projectReports,
    };
  }

  bool _isUpcoming(dynamic date) {
    final parsed = DateTime.tryParse('$date');
    return parsed != null && !parsed.isBefore(DateTime.now());
  }

  Future<bool> _preferLocalData() async =>
      !syncService.online ||
      (LocalDatabase.isSupported && await _database.pendingCount() > 0);

  bool _canUseCachedResponse(ApiException error) =>
      error.statusCode != 401 && error.statusCode != 403;

  Future<List<dynamic>> _cachedList(String entity, String path) async {
    final cached = LocalDatabase.isSupported
        ? await _database.readRecords(entity)
        : <Map<String, dynamic>>[];
    if (cached.isNotEmpty && await _preferLocalData()) return cached;
    try {
      final remote = _dataList(await get(path));
      if (LocalDatabase.isSupported) {
        await _database.cacheRemoteRecords(entity, remote);
        await syncService.refreshCounters();
        return await _database.readRecords(entity);
      }
      return remote;
    } on ApiException catch (error) {
      syncService.reportApiError(
        error.message,
        reachable: error.statusCode != null,
      );
      if (!_canUseCachedResponse(error)) rethrow;
      if (cached.isNotEmpty) return cached;
      if (entity == 'calendar_events' && LocalDatabase.isSupported) {
        return _offlineCalendar();
      }
      rethrow;
    }
  }

  Future<List<dynamic>> _offlineCalendar() async {
    final tasks = await _database.readRecords('tasks');
    final projects = await _database.readRecords('projects');
    return [
      for (final task in tasks)
        if ('${task['due_date'] ?? ''}'.isNotEmpty)
          {
            'id': task['id'],
            'title': task['task_title'] ?? 'Task deadline',
            'event_type': 'task',
            'event_date': task['due_date'],
            'project_id': task['project_id'],
            'sync_status': task['sync_status'],
          },
      for (final project in projects)
        if ('${project['due_date'] ?? ''}'.isNotEmpty)
          {
            'id': project['id'],
            'title': project['project_name'] ?? 'Project deadline',
            'event_type': 'project',
            'event_date': project['due_date'],
            'project_id': project['id'],
            'sync_status': project['sync_status'],
          },
    ];
  }

  Future<Map<String, dynamic>> _saveLocal(
    String entity,
    Map<String, dynamic> record, {
    required String operation,
  }) async {
    if (!LocalDatabase.isSupported) {
      return _saveRemoteWithoutLocal(entity, record, operation);
    }
    final id = await _database.saveLocalRecord(
      entity,
      record,
      operation: operation,
    );
    final saved =
        await _database.readRecord(entity, id) ?? {'id': id, ...record};
    unawaited(syncService.requestSync());
    return saved;
  }

  Future<void> _deleteLocal(
    String entity,
    int id, {
    Map<String, dynamic> extra = const {},
    String operation = 'delete',
  }) async {
    if (!LocalDatabase.isSupported) {
      await _deleteRemoteWithoutLocal(entity, id, extra, operation);
      return;
    }
    await _database.deleteLocalRecord(
      entity,
      id,
      operation: operation,
      extra: extra,
    );
    unawaited(syncService.requestSync());
  }

  Future<Map<String, dynamic>> _saveRemoteWithoutLocal(
    String entity,
    Map<String, dynamic> record,
    String operation,
  ) async {
    final id = int.tryParse('${record['id']}');
    final response = switch ((entity, operation)) {
      ('groups', 'create') => await post('/groups', record),
      ('groups', 'update') => await patch('/groups/$id', record),
      ('projects', 'create') => await post('/projects', record),
      ('projects', 'update') => await patch('/projects/$id', record),
      ('tasks', 'create') => await post('/tasks', record),
      ('tasks', 'update') => await patch('/tasks/$id', record),
      ('discussions', 'create') => await post('/discussions', record),
      ('group_members', 'member_add') => await post(
        '/groups/${record['group_id']}/members',
        {'identifier': record['identifier']},
      ),
      _ => throw ApiException('This operation is not supported by the API.'),
    };
    final data = _dataMap(response);
    if (entity != 'tasks') return data;
    final task = _taskRecordFromData(
      data,
      expectedId: operation == 'update' ? id : null,
    );
    if (operation == 'create' && int.tryParse('${task['id']}') == null) {
      throw ApiException('The API did not return the created task record.');
    }
    return task;
  }

  Future<void> _deleteRemoteWithoutLocal(
    String entity,
    int id,
    Map<String, dynamic> extra,
    String operation,
  ) async {
    if (entity == 'group_members') {
      await delete('/groups/${extra['group_id']}/members/$id');
    } else {
      final path = switch (entity) {
        'projects' => '/projects/$id',
        'tasks' => '/tasks/$id',
        'files' => '/files/$id',
        _ => throw ApiException('This deletion is not supported by the API.'),
      };
      await delete(path);
    }
  }

  Future<Map<String, dynamic>> _uploadFileOnline({
    required int projectId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final baseUrl = await ApiConfig.getBaseUrl();
    final uri = Uri.parse('$baseUrl/files');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(await _headers(true))
      ..fields['project_id'] = '$projectId'
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );
    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 4));
      final response = await http.Response.fromStream(streamed);
      try {
        return _decodeResponse(response);
      } on ApiException {
        if (response.statusCode == 401 || response.statusCode == 403) {
          await clearSession();
          sessionExpired.value = true;
        }
        rethrow;
      }
    } catch (error) {
      if (error is ApiException) rethrow;
      throw ApiException(
        'Unable to upload the file: $error. Check the API connection and the backend CORS allowlist for this browser origin.',
      );
    }
  }

  Future<bool> checkApiReachability() async {
    try {
      await _request('GET', '/dashboard');
      return true;
    } on ApiException catch (error) {
      return error.statusCode != null;
    }
  }

  Future<Map<String, dynamic>?> performQueuedOperation(
    Map<String, dynamic> operation,
  ) async {
    final entity = operation['entity']! as String;
    final action = operation['operation']! as String;
    final id = operation['record_id']! as int;
    final payload = Map<String, dynamic>.from(
      operation['payload'] as Map<String, dynamic>,
    );
    if ((action == 'create' ||
            (entity == 'group_members' && action == 'member_add')) &&
        (operation['attempts'] as int? ?? 0) > 0) {
      final duplicate = await _findPreviouslyCreated(entity, payload);
      if (duplicate != null) return duplicate;
    }
    final local = await _database.readRecord(entity, id);
    final remoteId =
        int.tryParse('${local?['remote_id']}') ?? (id > 0 ? id : null);
    final queuedFileBytes = entity == 'files' && action == 'create'
        ? await _database.readFileContent(id)
        : null;
    if (remoteId != null &&
        const {'groups', 'projects', 'tasks'}.contains(entity) &&
        const {'update', 'delete'}.contains(action)) {
      await _preflightConflict(entity, remoteId);
      if ((await _database.readRecord(entity, id))?['sync_status'] ==
          'conflict') {
        throw ApiException(
          'A remote edit conflicts with your local $entity change. Resolve the conflict before syncing.',
        );
      }
    }
    if (entity == 'tasks' && action == 'update' && remoteId == null) {
      throw ApiException('The task update has no valid server task ID.');
    }
    final response = switch ((entity, action)) {
      ('groups', 'create') => await post('/groups', {
        'group_name': payload['group_name'],
        'description': payload['description'],
      }),
      ('groups', 'update') => await patch('/groups/$remoteId', {
        'group_name': payload['group_name'],
        'description': payload['description'],
      }),
      ('projects', 'create') => await post('/projects', {
        for (final key in const [
          'group_id',
          'project_name',
          'description',
          'start_date',
          'due_date',
          'status',
        ])
          if (payload.containsKey(key)) key: payload[key],
      }),
      ('projects', 'update') => await patch('/projects/$remoteId', {
        for (final key in const [
          'group_id',
          'project_name',
          'description',
          'start_date',
          'due_date',
          'status',
        ])
          if (payload.containsKey(key)) key: payload[key],
      }),
      ('tasks', 'create') => await post('/tasks', {
        for (final key in const [
          'project_id',
          'assigned_to',
          'task_title',
          'description',
          'priority',
          'status',
          'due_date',
        ])
          if (payload.containsKey(key)) key: payload[key],
      }),
      ('tasks', 'update') => await patch('/tasks/$remoteId', {
        for (final key in const [
          'project_id',
          'assigned_to',
          'task_title',
          'description',
          'priority',
          'status',
          'due_date',
        ])
          if (payload.containsKey(key)) key: payload[key],
      }),
      ('group_members', 'member_add') => await post(
        '/groups/${payload['group_id']}/members',
        {'identifier': payload['identifier']},
      ),
      ('group_members', 'member_remove') => await delete(
        '/groups/${payload['group_id']}/members/$remoteId',
      ),
      ('discussions', 'create') => await post('/discussions', {
        'project_id': payload['project_id'],
        'message': payload['message'],
      }),
      ('notifications', 'update') => await patch('/notifications/$remoteId'),
      ('files', 'create') => await _uploadFileOnline(
        projectId: int.parse('${payload['project_id']}'),
        fileName: '${payload['file_name']}',
        bytes: Uint8List.fromList(
          queuedFileBytes ??
              (throw ApiException(
                'The queued upload has no local file content and cannot be synced.',
              )),
        ),
      ),
      (_, 'delete') => await delete(switch (entity) {
        'projects' => '/projects/$remoteId',
        'tasks' => '/tasks/$remoteId',
        'files' => '/files/$remoteId',
        _ => throw ApiException('The API does not support deleting $entity.'),
      }),
      _ => throw ApiException('The API does not support $action for $entity.'),
    };
    final data = response['data'];
    if (entity == 'tasks' && action != 'delete') {
      if (data is! Map) {
        throw ApiException(
          'The API returned no task record after the task update. The change remains queued for retry.',
        );
      }
      final result = _taskRecordFromData(
        Map<String, dynamic>.from(data),
        expectedId: action == 'update' ? remoteId : null,
      );
      if ((action == 'create' ||
              (entity == 'group_members' && action == 'member_add')) &&
          int.tryParse('${result['id']}') == null) {
        throw ApiException(
          'The API did not return the new task ID. This change remains queued so it is not falsely marked as synchronized.',
        );
      }
      return result;
    }
    if (data is Map) {
      final result = Map<String, dynamic>.from(data);
      if ((action == 'create' ||
              (entity == 'group_members' && action == 'member_add')) &&
          int.tryParse('${result['id']}') == null) {
        throw ApiException(
          'The API did not return the new $entity ID. This change remains queued so it is not falsely marked as synchronized.',
        );
      }
      return result;
    }
    if (action == 'create' ||
        (entity == 'group_members' && action == 'member_add')) {
      throw ApiException(
        'The API did not return the new $entity record. This change remains queued for safe retry.',
      );
    }
    if (action == 'delete') return null;
    return null;
  }

  Future<Map<String, dynamic>?> _findPreviouslyCreated(
    String entity,
    Map<String, dynamic> payload,
  ) async {
    final path = switch (entity) {
      'groups' => '/groups',
      'projects' => '/projects',
      'tasks' => '/tasks',
      'discussions' => '/discussions',
      'files' => '/files',
      'group_members' => '/groups/${payload['group_id']}/members',
      _ => null,
    };
    if (path == null) return null;
    final candidates = _dataList(await get(path)).map(_asMap).where((record) {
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
          'task_title',
          'description',
          'priority',
          'status',
          'due_date',
        ],
        'discussions' => const ['project_id', 'message'],
        'files' => const ['project_id', 'file_name'],
        'group_members' => const ['group_id'],
        _ => const <String>[],
      };
      final fieldsMatch = fields.every((field) {
        if (field == 'group_id' && entity == 'group_members') return true;
        if (field == 'start_date' || field == 'due_date') {
          return '${record[field] ?? ''}'.split('T').first ==
              '${payload[field] ?? ''}'.split('T').first;
        }
        return '${record[field] ?? ''}' == '${payload[field] ?? ''}';
      });
      final memberMatch =
          entity != 'group_members' ||
          '${record['username'] ?? record['email'] ?? ''}'.toLowerCase() ==
              '${payload['identifier'] ?? ''}'.toLowerCase();
      final localTime = DateTime.tryParse(
        '${payload['created_at'] ?? payload['uploaded_at'] ?? ''}',
      );
      final remoteTime = DateTime.tryParse(
        '${record['created_at'] ?? record['uploaded_at'] ?? record['joined_at'] ?? ''}',
      );
      final recent =
          localTime != null &&
          remoteTime != null &&
          remoteTime.difference(localTime).inMinutes.abs() <= 10;
      return fieldsMatch && memberMatch && recent;
    }).toList();
    return candidates.length == 1 ? candidates.single : null;
  }

  Future<void> _preflightConflict(String entity, int id) async {
    final path = switch (entity) {
      'groups' => '/groups/$id',
      'projects' => '/projects/$id',
      'tasks' => '/tasks/$id',
      _ => throw ApiException('Conflict checking is unavailable for $entity.'),
    };
    final data = _dataMap(await get(path));
    final record = entity == 'tasks'
        ? _taskRecordFromData(data, expectedId: id)
        : _asMap(data[entity == 'groups' ? 'group' : 'project']);
    if (record.isEmpty) {
      throw ApiException(
        'The API returned no $entity record for conflict checking.',
      );
    }
    await _database.cacheRemoteRecords(entity, [record]);
  }

  Future<bool> pullRemoteSnapshots() async {
    final snapshots = <(String, String)>[
      ('groups', '/groups'),
      ('projects', '/projects'),
      ('tasks', '/tasks'),
      ('calendar_events', '/calendar'),
      ('files', '/files'),
      ('discussions', '/discussions'),
      ('notifications', '/notifications'),
    ];
    final failures = <String>[];
    var changed = false;
    for (final (entity, path) in snapshots) {
      try {
        final records = _dataList(await get(path));
        changed =
            await _database.cacheRemoteRecords(entity, records) || changed;
        if (entity == 'groups') {
          for (final group in records) {
            final groupId = int.tryParse('${_asMap(group)['id']}');
            if (groupId == null) continue;
            final members = _dataList(await get('/groups/$groupId/members'))
                .map((raw) => _asMap(raw)..['group_id'] = groupId)
                .toList();
            changed =
                await _database.cacheRemoteRecords('group_members', members) ||
                changed;
          }
        }
      } on ApiException catch (error) {
        failures.add('$entity: ${error.message}');
      }
    }
    try {
      final dashboard = await get('/dashboard');
      changed =
          await _database.cacheRemoteRecords('reports', [
            {'id': 0, 'dashboard': dashboard['data']},
          ]) ||
          changed;
      final reports = await get('/reports');
      changed =
          await _database.cacheRemoteRecords('reports', [
            {'id': 1, 'report': reports['data']},
          ]) ||
          changed;
    } on ApiException catch (error) {
      failures.add('reports/dashboard: ${error.message}');
    }
    if (changed) notifyDataChanged();
    if (failures.isNotEmpty) {
      throw ApiException(
        'Some workspace data could not sync: ${failures.join('; ')}',
      );
    }
    return changed;
  }

  List<dynamic> _dataList(Map<String, dynamic> response) {
    final value = response['data'];
    if (value is List) return value;
    throw ApiException('The API returned an unexpected list response.');
  }

  List<dynamic> _asList(dynamic value) => value is List ? value : const [];

  Map<String, dynamic> _dataMap(Map<String, dynamic> response) {
    final value = response['data'];
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    throw ApiException('The API returned an unexpected object response.');
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) async {
    final baseUrl = await ApiConfig.getBaseUrl();
    final uri = Uri.parse('$baseUrl$path');
    final headers = await _headers(authenticated);
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 4));
      final response = await http.Response.fromStream(streamed);
      try {
        return _decodeResponse(response);
      } on ApiException {
        if (authenticated &&
            (response.statusCode == 401 || response.statusCode == 403)) {
          await clearSession();
          sessionExpired.value = true;
        }
        rethrow;
      }
    } catch (error) {
      if (error is ApiException) rethrow;
      throw ApiException(
        'Unable to connect to the API: $error. Check the server URL, network, and backend CORS allowlist for this browser origin.',
      );
    }
  }

  Future<Map<String, String>> _headers(bool authenticated) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (authenticated) {
      final token = await getToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException(
        'The server returned an invalid response (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    if (body['success'] != true) {
      final errors = body['errors'];
      throw ApiException(
        (body['message'] as String?) ?? 'The request failed.',
        statusCode: response.statusCode,
        errors: errors is Map<String, dynamic>
            ? errors
            : errors is Map
            ? Map<String, dynamic>.from(errors)
            : const {},
      );
    }
    return body;
  }

  Future<void> _saveAuthResult(Map<String, dynamic> result) async {
    final data = result['data'] as Map<String, dynamic>?;
    final token = data?['token'] as Map<String, dynamic>?;
    final accessToken = token?['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw ApiException('The login response did not contain an access token.');
    }
    final profile = _asMap(data?['user'] ?? data?['profile'])
      ..remove('password')
      ..remove('password_hash');
    await _offlineAuth.saveSuccessfulSession(accessToken, profile: profile);
    sessionExpired.value = false;
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return Map<String, dynamic>.from(value);
    if (value is Map) return Map<String, dynamic>.from(value);
    return {};
  }

  Map<String, dynamic> _taskRecordFromData(
    Map<String, dynamic> data, {
    int? expectedId,
  }) {
    final wrappedTask = _asMap(data['task']);
    final task = wrappedTask.isNotEmpty ? wrappedTask : data;
    final taskId = int.tryParse('${task['id']}');
    if (task.isEmpty || (expectedId != null && taskId != expectedId)) {
      throw ApiException(
        expectedId == null
            ? 'The API returned no task record.'
            : 'The API returned no task record for task ID $expectedId.',
      );
    }
    return task;
  }
}
