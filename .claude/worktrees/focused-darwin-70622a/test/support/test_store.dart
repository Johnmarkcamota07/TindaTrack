import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tindatrack/data/database/database_helper.dart';
import 'package:tindatrack/data/store_service.dart';

/// Call once at the top of a test file's `main()`.
void useFfiDatabase() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
}

/// A throw-away store backed by a real SQLite file in a temp folder.
class TestStore {
  TestStore._(this._dir, this.path, this._helper, this.service);

  final Directory _dir;
  final String path;
  DatabaseHelper _helper;
  StoreService service;
  DatabaseHelper get helper => _helper;

  static TestStore create() {
    final dir = Directory.systemTemp.createTempSync('tindatrack_test_');
    final path = p.join(dir.path, 'tindatrack.db');
    final helper = DatabaseHelper.atPath(path);
    return TestStore._(dir, path, helper, StoreService.withHelper(helper));
  }

  Future<Database> get db => service.db;

  /// Simulates closing and relaunching the app: same file, brand-new objects.
  Future<void> restart() async {
    await _helper.close();
    _helper = DatabaseHelper.atPath(path);
    service = StoreService.withHelper(_helper);
  }

  Future<void> dispose() async {
    await _helper.close();
    if (_dir.existsSync()) _dir.deleteSync(recursive: true);
  }

  Future<int> addProduct(
    String name, {
    int stock = 0,
    int price = 1000,
    int reorderLevel = 5,
  }) async {
    await service.saveProduct(
      name: name,
      category: 'General',
      cost: price ~/ 2,
      price: price,
      stock: stock,
      reorderLevel: reorderLevel,
    );
    final rows = await service.products(search: name);
    return rows.firstWhere((r) => r['name'] == name)['id'] as int;
  }

  Future<int> addCustomer(String name) async {
    await service.addCustomer(name, '');
    final rows = await service.customers();
    return rows.firstWhere((r) => r['name'] == name)['id'] as int;
  }

  Future<int> stockOf(int productId) async {
    final rows = await service.products();
    return rows.firstWhere((r) => r['id'] == productId)['stock'] as int;
  }

  /// Oldest first.
  Future<List<Map<String, Object?>>> movements(int productId) async {
    return (await db).query(
      'stock_movements',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'id',
    );
  }

  Future<int> count(String table) async {
    final r = await (await db).rawQuery('SELECT COUNT(*) AS n FROM $table');
    return r.first['n'] as int;
  }

  Future<void> recordSale({
    required int productId,
    required int quantity,
    required int unitPrice,
    int daysAgo = 0,
  }) async {
    final database = await service.db;
    final saleDate = DateTime.now().subtract(Duration(days: daysAgo));
    final saleId = await database.insert('sales', {
      'receipt_number': 'TEST-${DateTime.now().microsecondsSinceEpoch}',
      'total_amount_cents': quantity * unitPrice,
      'payment_type': 'cash',
      'created_at': saleDate.toIso8601String(),
    });
    await database.insert('sale_items', {
      'sale_id': saleId,
      'product_id': productId,
      'quantity': quantity,
      'unit_price_cents': unitPrice,
      'subtotal_cents': quantity * unitPrice,
    });
  }
}
