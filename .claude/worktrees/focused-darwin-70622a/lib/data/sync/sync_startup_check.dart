import 'package:sqflite/sqflite.dart';

import 'sync_outbox.dart';
import 'sync_coordinator.dart';

/// Result of the startup sync check.
class SyncStartupStatus {
  const SyncStartupStatus({
    required this.needed,
    required this.pendingCount,
    this.reason,
  });

  /// Whether an update modal should be shown.
  final bool needed;

  /// Number of pending outbox entries.
  final int pendingCount;

  /// Human-readable reason why the modal should show (e.g., "3 changes waiting to sync" or "Server returned 500").
  final String? reason;
}

/// Checks whether a sync update is needed on app startup.
///
/// Reads the outbox for pending entries and the coordinator for the last sync
/// result. A modal is needed if there are pending changes OR the last sync
/// attempt had failures.
class SyncStartupCheck {
  SyncStartupCheck({required this.outbox, this.coordinator});

  final SyncOutbox outbox;
  final SyncCoordinator? coordinator;

  /// Evaluates whether a sync update modal is needed.
  ///
  /// Returns [SyncStartupStatus] with [needed] set to true if:
  /// - There are pending outbox entries, OR
  /// - The last sync result (from [SyncCoordinator.lastResult]) has failures.
  ///
  /// If the sync_outbox table doesn't exist (e.g., on older schema versions),
  /// returns `needed: false` instead of throwing.
  Future<SyncStartupStatus> evaluate() async {
    int pendingCount = 0;
    try {
      pendingCount = await outbox.pendingCount();
    } on DatabaseException catch (e) {
      // Table missing (e.g., fresh install on schema < 13) — treat as no pending.
      if (e.toString().contains('no such table')) {
        pendingCount = 0;
      } else {
        rethrow;
      }
    }

    final lastResult = coordinator?.lastResult;
    final hasFailures = lastResult?.hasFailures ?? false;

    final needed = pendingCount > 0 || hasFailures;

    String? reason;
    if (pendingCount > 0) {
      reason = '$pendingCount change${pendingCount == 1 ? '' : 's'} waiting to sync';
    }
    if (hasFailures && lastResult?.error != null) {
      final errorReason = lastResult!.error!;
      if (reason != null) {
        reason = '$reason; $errorReason';
      } else {
        reason = errorReason;
      }
    }

    return SyncStartupStatus(
      needed: needed,
      pendingCount: pendingCount,
      reason: reason,
    );
  }
}