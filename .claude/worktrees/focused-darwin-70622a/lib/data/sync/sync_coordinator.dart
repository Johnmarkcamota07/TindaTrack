import 'dart:async';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'sync_engine.dart';

/// Watches connectivity and triggers a sync whenever the device comes back
/// online. Also exposes the last sync outcome for a status badge in the UI.
class SyncCoordinator {
  SyncCoordinator({required this.engine, Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  final SyncEngine engine;
  final Connectivity _connectivity;
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _retryTimer;
  int _consecutiveFailures = 0;

  SyncResult? lastResult;

  /// Starts listening. Idempotent.
  void start() {
    _subscription ??= _connectivity.onConnectivityChanged.listen(
      _onConnectivityChanged,
    );
    // Also sync on start in case the app opened while online with a backlog.
    unawaited(syncNow());
  }

  void stop() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  Future<void> _onConnectivityChanged(
    List<ConnectivityResult> results,
  ) async {
    final online = results.any((r) => r != ConnectivityResult.none);
    if (online) await syncNow();
  }

  /// Runs one sync pass and schedules a backoff retry on failure, so a
  /// device that went online briefly (e.g. synced nothing because the
  /// endpoint was down) still drains its queue later.
  Future<SyncResult> syncNow() async {
    final result = await engine.syncNow();
    lastResult = result;
    _retryTimer?.cancel();
    _retryTimer = null;

    if (result.hasFailures) {
      _consecutiveFailures = min(_consecutiveFailures + 1, 6);
      _retryTimer = Timer(backoffDelay(_consecutiveFailures), () {
        unawaited(syncNow());
      });
    } else {
      _consecutiveFailures = 0;
    }
    return result;
  }
}
