import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'sync_outbox.dart';

/// Result of one sync run.
class SyncResult {
  const SyncResult({
    required this.pushed,
    required this.failed,
    this.error,
  });

  final int pushed;
  final int failed;
  final String? error;

  bool get hasFailures => failed > 0 || error != null;
}

/// Contract for the server side. The Supabase/REST implementation is
/// [HttpSyncTransport]; tests supply a fake.
abstract class SyncTransport {
  /// Pushes a batch of outbox entries; returns the ids it accepted.
  Future<Set<int>> pushBatch(List<OutboxEntry> entries);
}

/// Talks to a REST endpoint (Supabase edge function or plain API) using the
/// device UUID as attribution. Endpoint shape: POST /sync with a JSON body
/// of {device_uuid, changes: [{record_type, local_record_id, operation,
/// payload, created_at}]}; responds {accepted: [outbox_ids]}.
class HttpSyncTransport implements SyncTransport {
  HttpSyncTransport({required this.endpointUrl, http.Client? client})
    : _client = client ?? http.Client();

  final String endpointUrl;
  final http.Client _client;
  static const _timeout = Duration(seconds: 30);

  @override
  Future<Set<int>> pushBatch(List<OutboxEntry> entries) async {
    final response = await _client
        .post(
          Uri.parse(endpointUrl),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'device_uuid': entries.first.deviceUuid,
            'changes': [
              for (final e in entries)
                {
                  'outbox_id': e.id,
                  'record_type': e.recordType,
                  'local_record_id': e.localRecordId,
                  'operation': e.operation,
                  'payload': e.payload,
                  'created_at': e.createdAt,
                },
            ],
          }),
        )
        .timeout(_timeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SyncTransportException(
        'Server returned ${response.statusCode}',
        response.statusCode,
      );
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return {
      for (final id in (body['accepted'] as List? ?? [])) id as int,
    };
  }
}

class SyncTransportException implements Exception {
  SyncTransportException(this.message, this.statusCode);

  final String message;
  final int statusCode;

  @override
  String toString() => 'SyncTransportException($statusCode): $message';
}

/// Drains the outbox when the device is online. Push-only for now; pull
/// (server -> device) attaches here once the backend exists.
class SyncEngine {
  SyncEngine({required this.outbox, required this.transport});

  final SyncOutbox outbox;
  final SyncTransport transport;
  bool _running = false;

  /// Entries with this many attempts stay pending but are skipped until the
  /// attempt counter decays (next app start), preventing a poison record
  /// from blocking the queue.
  static const int maxAttemptsPerRun = 5;

  /// Pushes all pending outbox entries. Safe to call concurrently and on a
  /// schedule — overlapping calls are no-ops while one is in flight.
  Future<SyncResult> syncNow() async {
    if (_running) return const SyncResult(pushed: 0, failed: 0);
    _running = true;
    try {
      var pushed = 0;
      var failed = 0;
      String? lastError;

      while (true) {
        final batch = await _nextRetryableBatch();
        if (batch.isEmpty) break;

        try {
          final accepted = await transport.pushBatch(batch);
          final acceptedIds = accepted
              .where((id) => batch.any((e) => e.id == id))
              .toList();
          final rejectedIds = [
            for (final e in batch)
              if (!accepted.contains(e.id)) e.id,
          ];
          await outbox.markSynced(acceptedIds);
          pushed += acceptedIds.length;
          // Entries the server saw but did not accept are retried later
          // rather than marked failed — they may succeed once the server's
          // own conflict state settles.
          if (rejectedIds.isNotEmpty) {
            failed += rejectedIds.length;
            lastError = 'Server did not accept $rejectedIds';
          }
          if (batch.length < 100) break;
        } catch (error) {
          final ids = batch.map((e) => e.id).toList();
          await outbox.markFailed(ids, error.toString());
          failed += ids.length;
          lastError = error.toString();
          break;
        }
      }

      return SyncResult(pushed: pushed, failed: failed, error: lastError);
    } finally {
      _running = false;
    }
  }

  Future<List<OutboxEntry>> _nextRetryableBatch() async {
    final pending = await outbox.pending();
    return pending
        .where((e) => e.attempts < maxAttemptsPerRun)
        .toList();
  }
}

/// Simple exponential backoff helper for scheduled retry loops.
Duration backoffDelay(int attempt) {
  final base = Duration(seconds: 30 * pow(2, min(attempt, 5)).toInt());
  return base > const Duration(hours: 16)
      ? const Duration(hours: 16)
      : base;
}