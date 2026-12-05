import 'package:sqflite/sqflite.dart';
import 'package:tindatrack/data/database/database_helper.dart';
import 'package:tindatrack/data/repositories/inventory_repository.dart';
import 'package:tindatrack/domain/entities/inventory.dart';

class InventoryRepositoryImpl implements InventoryRepository {
  final DatabaseHelper _dbHelper;

  InventoryRepositoryImpl(this._dbHelper);

  Future<Database> get _db => _dbHelper.database;

  @override
  Future<int> upsert(Inventory inventory) async {
    if (inventory.reorderLevel < 0) {
      throw ArgumentError.value(inventory.reorderLevel, 'reorderLevel');
    }
    final db = await _db;
    return db.transaction((t) async {
      final existing = await t.query('inventory', where: 'product_id = ?', whereArgs: [inventory.productId], limit: 1);
      final result = existing.isEmpty
          ? await t.insert('inventory', inventory.toMap())
          : await t.update('inventory', {
              'current_stock_quantity': inventory.currentStockQuantity,
              'last_restock_quantity': inventory.lastRestockQuantity,
              'reorder_level': inventory.reorderLevel,
              'updated_at': inventory.updatedAt.toIso8601String(),
            }, where: 'product_id = ?', whereArgs: [inventory.productId]);
      await t.update(
        'products',
        {'reorder_level': inventory.reorderLevel},
        where: 'id = ?',
        whereArgs: [inventory.productId],
      );
      return result;
    });
  }

  @override
  Future<Inventory?> getByProductId(int productId) async {
    final db = await _db;
    final maps = await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return Inventory.fromMap(maps.first);
  }

  @override
  Future<List<Inventory>> getAll() async {
    final db = await _db;
    final maps = await db.query('inventory');
    return maps.map(Inventory.fromMap).toList();
  }

  @override
  Future<List<Inventory>> getLowStockItems() async {
    final db = await _db;
    final maps = await db.rawQuery('''
      SELECT i.* FROM inventory i
      WHERE i.current_stock_quantity <= i.reorder_level
    ''');
    return maps.map(Inventory.fromMap).toList();
  }

  @override
  Future<int> updateStock(int productId, int newQuantity) async {
    final db = await _db;
    if (newQuantity < 0) throw ArgumentError.value(newQuantity, 'newQuantity');
    return db.transaction((t) async {
      final rows = await t.query('inventory', where: 'product_id = ?', whereArgs: [productId], limit: 1);
      if (rows.isEmpty) return 0;
      final oldQuantity = (rows.first['current_stock_quantity'] as num).toInt();
      final delta = newQuantity - oldQuantity;
      final stamp = DateTime.now().toIso8601String();
      await t.update('inventory', {'current_stock_quantity': newQuantity, 'updated_at': stamp}, where: 'product_id = ?', whereArgs: [productId]);
      if (delta != 0) {
        final product = await t.query('products', columns: ['unit_type'], where: 'id = ?', whereArgs: [productId], limit: 1);
        await t.insert('stock_movements', {
          'product_id': productId, 'movement_type': 'adjustment', 'quantity': delta,
          'notes': 'Stock updated through inventory repository', 'entered_quantity': delta.abs(),
          'entered_unit': product.first['unit_type'], 'balance_after': newQuantity, 'created_at': stamp,
        });
      }
      return 1;
    });
  }

  @override
  Future<int> updateLastRestockQuantity(int productId, int quantity) async {
    final db = await _db;
    return await db.update(
      'inventory',
      {'last_restock_quantity': quantity, 'updated_at': DateTime.now().toIso8601String()},
      where: 'product_id = ?',
      whereArgs: [productId],
    );
  }

  @override
  Future<int> updateReorderLevel(int productId, int reorderLevel) async {
    if (reorderLevel < 0) {
      throw ArgumentError.value(reorderLevel, 'reorderLevel');
    }
    final db = await _db;
    return db.transaction((t) async {
      final updated = await t.update(
        'inventory',
        {'reorder_level': reorderLevel, 'updated_at': DateTime.now().toIso8601String()},
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      await t.update(
        'products',
        {'reorder_level': reorderLevel},
        where: 'id = ?',
        whereArgs: [productId],
      );
      return updated;
    });
  }
}
