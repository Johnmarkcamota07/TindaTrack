import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';
import 'device_identity.dart';

/// Records pending server pushes. Local writes are queued here the moment
/// they happen; the sync engine drains the queue when the device is online.
class SyncOutbox {
  SyncOutbox(this._dbHelper, this._identity);

  final DatabaseHelper _dbHelper;
  final DeviceIdentity _identity;

  /// Queues an upsert of a local record. The payload must be JSON-encodable.
  /// Re-queuing the same (recordType, localId, operation) overwrites the
  /// pending payload so the queue never grows for repeated edits.
  Future<void> enqueueUpsert({
    required String recordType,
    required String localRecordId,
    required Map<String, dynamic> payload,
  }) async {
    await _enqueue(
      recordType: recordType,
      localRecordId: localRecordId,
      operation: 'upsert',
      payload: payload,
    );
  }

  Future<void> enqueueDelete({
    required String recordType,
    required String localRecordId,
  }) async {
    await _enqueue(
      recordType: recordType,
      localRecordId: localRecordId,
      operation: 'delete',
      payload: {'id': localRecordId},
    );
  }

  Future<void> _enqueue({
    required String recordType,
    required String localRecordId,
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    final db = await _dbHelper.database;
    await db.insert(
      'sync_outbox',
      {
        'record_type': recordType,
        'local_record_id': localRecordId,
        'operation': operation,
        'payload_json': jsonEncode(payload),
        'device_uuid': _identity.uuid,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Returns pending entries in creation order, oldest first, so the server
  /// receives changes in the order they happened.
  Future<List<OutboxEntry>> pending({int batchSize = 100}) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'sync_outbox',
      where: 'synced_at IS NULL',
      orderBy: 'created_at ASC, id ASC',
      limit: batchSize,
    );
    return rows.map(OutboxEntry.fromRow).toList();
  }

  Future<int> pendingCount() async {
    final db = await _dbHelper.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM sync_outbox WHERE synced_at IS NULL',
    );
    return (result.single['n'] as num).toInt();
  }

  /// Marks entries as delivered. Idempotent: already-synced entries stay so.
  Future<void> markSynced(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await _dbHelper.database;
    await db.update(
      'sync_outbox',
      {'synced_at': DateTime.now().toIso8601String(), 'last_error': null},
      where: 'id IN (${List.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
    );
  }

  /// Records a delivery failure and bumps the attempt counter. The engine
  /// uses [attempts] to back off and to park entries that keep failing.
  Future<void> markFailed(List<int> ids, String error) async {
    if (ids.isEmpty) return;
    final db = await _dbHelper.database;
    await db.execute(
      'UPDATE sync_outbox SET attempts = attempts + 1, last_error = ? '
      'WHERE synced_at IS NULL AND id IN (${List.filled(ids.length, '?').join(',')})',
      [error, ...ids],
    );
  }

  /// Removes synced entries older than [days], keeping the local DB small.
  Future<void> pruneSynced({int olderThanDays = 30}) async {
    final db = await _dbHelper.database;
    final cutoff = DateTime.now()
        .subtract(Duration(days: olderThanDays))
        .toIso8601String();
    await db.delete(
      'sync_outbox',
      where: 'synced_at IS NOT NULL AND synced_at < ?',
      whereArgs: [cutoff],
    );
  }
}

class OutboxEntry {
  OutboxEntry.fromRow(Map<String, Object?> row)
    : id = row['id'] as int,
      recordType = row['record_type'] as String,
      localRecordId = row['local_record_id'] as String,
      operation = row['operation'] as String,
      payload = jsonDecode(row['payload_json'] as String) as Map<String, dynamic>,
      deviceUuid = row['device_uuid'] as String,
      createdAt = row['created_at'] as String,
      attempts = (row['attempts'] as num).toInt();

  final int id;
  final String recordType;
  final String localRecordId;
  final String operation;
  final Map<String, dynamic> payload;
  final String deviceUuid;
  final String createdAt;
  final int attempts;
}
