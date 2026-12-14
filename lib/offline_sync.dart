import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'api_service.dart';
import 'local_database.dart';

class OfflineSyncService extends ChangeNotifier {
  OfflineSyncService(this.api, this.database);

  final ApiService api;
  final LocalDatabase database;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Timer? _retryTimer;
  bool _started = false;
  bool _running = false;
  bool _syncRequested = false;
  bool _syncRequestedForce = false;
  bool _syncRequestedRefresh = false;
  Completer<void>? _syncCompleter;
  bool _online = false;
  bool _syncing = false;
  int _pending = 0;
  int _conflicts = 0;
  DateTime? _lastSuccessfulSync;
  String? _lastError;

  bool get online => _online;
  bool get syncing => _syncing;
  int get pendingCount => _pending;
  int get conflictCount => _conflicts;
  DateTime? get lastSuccessfulSync => _lastSuccessfulSync;
  String? get lastError => _lastError;

  Future<void> start() async {
    if (_started || !LocalDatabase.isSupported) return;
    _started = true;
    await refreshCounters();
    _lastSuccessfulSync = await database.getLastSuccessfulSync();
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen(
      _onConnectivityChanged,
      onError: (Object error) {
        _lastError = 'Network status could not be monitored: $error';
        notifyListeners();
      },
    );
    _retryTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => checkAndSync(),
    );
    await checkAndSync();
  }

  Future<void> disposeService() async {
    await stop();
    dispose();
  }

  Future<void> stop() async {
    await _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _started = false;
    _online = false;
    _syncing = false;
    notifyListeners();
  }

  Future<void> retry() => checkAndSync(force: true);

  Future<List<Map<String, dynamic>>> conflicts() => database.readConflicts();

  Future<void> resolveConflict(
    String entity,
    int recordId, {
    required bool keepLocal,
  }) async {
    await database.resolveConflict(entity, recordId, keepLocal: keepLocal);
    await refreshCounters();
    if (keepLocal) await requestSync();
  }

  Future<void> requestSync() async {
    if (!LocalDatabase.isSupported) return;
    try {
      if (_started) {
        await checkAndSync();
      } else {
        await start();
      }
    } catch (error) {
      reportApiFailure(error.toString());
    }
  }

  Future<void> refreshCounters() async {
    if (!LocalDatabase.isSupported) return;
    _pending = await database.pendingCount();
    _conflicts = await database.conflictCount();
    notifyListeners();
  }

  void reportApiFailure(String message) {
    reportApiError(message, reachable: false);
  }

  void reportApiError(String message, {required bool reachable}) {
    _online = reachable;
    _lastError = message;
    notifyListeners();
  }

  Future<void> _onConnectivityChanged(List<ConnectivityResult> results) async {
    if (results.every((result) => result == ConnectivityResult.none)) {
      _online = false;
      notifyListeners();
      return;
    }
    await checkAndSync();
  }

  Future<void> checkAndSync({bool force = false, bool refresh = true}) async {
    if (!LocalDatabase.isSupported) return;
    if (_running) {
      _syncRequested = true;
      _syncRequestedForce = _syncRequestedForce || force;
      _syncRequestedRefresh = _syncRequestedRefresh || refresh;
      await _syncCompleter!.future;
      return;
    }

    _running = true;
    _syncCompleter = Completer<void>();
    var nextForce = force;
    var nextRefresh = refresh;
    try {
      do {
        _syncRequested = false;
        _syncRequestedForce = false;
        _syncRequestedRefresh = false;
        await _checkAndSyncOnce(force: nextForce, refresh: nextRefresh);
        nextForce = _syncRequestedForce;
        nextRefresh = _syncRequestedRefresh;
      } while (_syncRequested);
    } finally {
      _running = false;
      final completer = _syncCompleter;
      _syncCompleter = null;
      completer?.complete();
    }
  }

  Future<void> _checkAndSyncOnce({
    required bool force,
    required bool refresh,
  }) async {
    var operationsChanged = false;
    var remoteRecordsChanged = false;
    try {
      _online = await api.checkApiReachability();
      if (!_online) {
        if (force) _lastError = 'The Projexia API is unreachable.';
        await refreshCounters();
        return;
      }
      _syncing = true;
      _lastError = null;
      notifyListeners();
      final operations = await database.pendingOperations();
      for (final operation in operations) {
        if ((await database.readRecord(
              operation['entity'] as String,
              operation['record_id'] as int,
            ))?['sync_status'] ==
            'conflict') {
          continue;
        }
        try {
          final remote = await api.performQueuedOperation(operation);
          await database.completeOperation(operation, remoteRecord: remote);
          operationsChanged = true;
        } catch (error) {
          await database.markSyncFailure(operation['id'] as int, error);
          _lastError = error.toString();
        }
      }
      if (refresh) {
        remoteRecordsChanged = await api.pullRemoteSnapshots();
      }
      if (refresh &&
          await database.pendingCount() == 0 &&
          await database.conflictCount() == 0) {
        final stamp = DateTime.now();
        await database.setLastSuccessfulSync(stamp);
        _lastSuccessfulSync = stamp;
      }
    } catch (error) {
      _lastError = error.toString();
    } finally {
      _syncing = false;
      if (operationsChanged && (!refresh || !remoteRecordsChanged)) {
        api.notifyDataChanged();
      }
      await refreshCounters();
    }
  }

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }
}
