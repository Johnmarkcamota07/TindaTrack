import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tindatrack/data/database/database_helper.dart';
import 'package:tindatrack/data/sync/device_identity.dart';
import 'package:tindatrack/data/sync/sync_coordinator.dart';
import 'package:tindatrack/data/sync/sync_engine.dart';
import 'package:tindatrack/data/sync/sync_outbox.dart';
import 'package:tindatrack/data/sync/sync_startup_check.dart';
import '../../support/test_store.dart';

void useFfiDatabase() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
}

class FakeSyncTransport implements SyncTransport {
  FakeSyncTransport({this.shouldThrow = false, this.acceptedIds = const <int>{}});
  final bool shouldThrow;
  final Set<int> acceptedIds;

  @override
  Future<Set<int>> pushBatch(List<OutboxEntry> entries) async {
    if (shouldThrow) throw Exception('Server returned 500');
    return acceptedIds;
  }
}

class FakeSyncEngine extends SyncEngine {
  FakeSyncEngine({required super.outbox, required super.transport});

  SyncResult? _lastResult;

  @override
  Future<SyncResult> syncNow() async {
    return _lastResult ?? const SyncResult(pushed: 0, failed: 0, error: null);
  }

  void setLastResult(SyncResult result) {
    _lastResult = result;
  }
}

class FakeSyncCoordinator extends SyncCoordinator {
  FakeSyncCoordinator({required super.engine});

  SyncResult? _lastResult;

  @override
  SyncResult? get lastResult => _lastResult;

  void setLastResult(SyncResult result) {
    _lastResult = result;
  }
}

void main() {
  useFfiDatabase();

  late TestStore store;
  late SyncOutbox outbox;
  late DeviceIdentity identity;
  late FakeSyncTransport transport;
  late FakeSyncEngine engine;
  late FakeSyncCoordinator coordinator;
  late SyncStartupCheck check;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    final dir = Directory.systemTemp.createTempSync('tindatrack_test_');
    final path = p.join(dir.path, 'tindatrack.db');
    final helper = DatabaseHelper.atPath(path);

    store = TestStore.create();

    final prefs = await SharedPreferences.getInstance();
    identity = DeviceIdentity(prefs);
    outbox = SyncOutbox(helper, identity);
    transport = FakeSyncTransport();
    engine = FakeSyncEngine(outbox: outbox, transport: transport);
    coordinator = FakeSyncCoordinator(engine: engine);
    check = SyncStartupCheck(outbox: outbox, coordinator: coordinator);
  });

  tearDown(() async {
    await store.dispose();
  });

  test('no pending entries and no failures -> needed is false', () async {
    final status = await check.evaluate();
    expect(status.needed, isFalse);
    expect(status.pendingCount, 0);
    expect(status.reason, isNull);
  });

  test('pending outbox entries -> needed is true with count and reason', () async {
    await outbox.enqueueUpsert(
      recordType: 'product',
      localRecordId: '1',
      payload: {'name': 'X'},
    );
    final status = await check.evaluate();
    expect(status.needed, isTrue);
    expect(status.pendingCount, 1);
    expect(status.reason, isNotNull);
    expect(status.reason, contains('1 change'));
  });

  test('multiple pending outbox entries -> needed is true with correct count', () async {
    await outbox.enqueueUpsert(
      recordType: 'product',
      localRecordId: '1',
      payload: {'name': 'X'},
    );
    await outbox.enqueueUpsert(
      recordType: 'product',
      localRecordId: '2',
      payload: {'name': 'Y'},
    );
    await outbox.enqueueDelete(
      recordType: 'customer',
      localRecordId: '3',
    );
    final status = await check.evaluate();
    expect(status.needed, isTrue);
    expect(status.pendingCount, 3);
    expect(status.reason, contains('3 changes'));
  });

  test('no pending entries but last sync failed -> needed is true with error reason', () async {
    coordinator.setLastResult(const SyncResult(
      pushed: 0,
      failed: 3,
      error: 'Server returned 500',
    ));
    final status = await check.evaluate();
    expect(status.needed, isTrue);
    expect(status.pendingCount, 0);
    expect(status.reason, contains('Server returned 500'));
  });

  test('pending entries and last sync failed -> needed is true with combined reason', () async {
    await outbox.enqueueUpsert(
      recordType: 'product',
      localRecordId: '1',
      payload: {'name': 'X'},
    );
    coordinator.setLastResult(const SyncResult(
      pushed: 0,
      failed: 2,
      error: 'Network timeout',
    ));
    final status = await check.evaluate();
    expect(status.needed, isTrue);
    expect(status.pendingCount, 1);
    expect(status.reason, isNotNull);
  });

  test('evaluate against a database without the sync_outbox table -> needed is false, no throw', () async {
    // Create a fresh database at a new path with an older schema version (before sync_outbox was added)
    final dir = Directory.systemTemp.createTempSync('tindatrack_test_no_table_');
    final path = p.join(dir.path, 'tindatrack.db');

    // Create database with schema version 12 (before sync_outbox table was added in v13)
    final oldDb = await openDatabase(
      path,
      version: 12,
      onCreate: (db, version) async {
        // Create only basic tables, no sync_outbox
        await db.execute('''
          CREATE TABLE products(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL)
        ''');
        await db.execute('''
          CREATE TABLE inventory(
            product_id INTEGER PRIMARY KEY,
            current_stock_quantity INTEGER NOT NULL DEFAULT 0)
        ''');
        // Settings table is required by migration V5, create it here
        await db.execute(DatabaseHelper.settingsTable);
        // Seed minimal settings for migration V5 to succeed during upgrade
        await db.execute('''
          INSERT INTO settings (key, value) VALUES
            ('recommendation_period_days', '14'),
            ('recommendation_lead_time_days', '7'),
            ('recommendation_safety_stock_days', '3'),
            ('recommendation_min_history_days', '3'),
            ('purchase_budget_cents', '500000'),
            ('ai_assistance_enabled', '0')
        ''');
      },
    );
    await oldDb.close();

    // Now create a helper pointing to this existing database - it won't run migration
    // because the database already exists at version 12
    final helper = DatabaseHelper.atPath(path);

    // Now use this database with the check - it should not throw
    final prefs2 = await SharedPreferences.getInstance();
    final identity2 = DeviceIdentity(prefs2);
    final outbox2 = SyncOutbox(helper, identity2);
    final check2 = SyncStartupCheck(outbox: outbox2, coordinator: coordinator);

    final status = await check2.evaluate();
    expect(status.needed, isFalse);

    await helper.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
}