import 'package:sqflite/sqflite.dart';
import 'package:tindatrack/data/database/database_helper.dart';
import 'package:tindatrack/data/repositories/product_repository.dart';
import 'package:tindatrack/domain/entities/product.dart';
import 'package:tindatrack/core/errors/store_exception.dart';

class ProductRepositoryImpl implements ProductRepository {
  final DatabaseHelper _dbHelper;

  ProductRepositoryImpl(this._dbHelper);

  Future<Database> get _db => _dbHelper.database;

  @override
  Future<int> insert(Product product) async {
    if (product.reorderLevel < 0) {
      throw ArgumentError.value(product.reorderLevel, 'reorderLevel');
    }
    final db = await _db;
    return await db.insert('products', product.toMap());
  }

  @override
  Future<int> update(Product product) async {
    if (product.reorderLevel < 0) {
      throw ArgumentError.value(product.reorderLevel, 'reorderLevel');
    }
    final db = await _db;
    return db.transaction((t) async {
      final values = product.toMap()
        ..remove('id')
        ..remove('created_at');
      if (product.toMap()['image_bytes'] == null) values.remove('image_bytes');
      final updated = await t.update(
        'products',
        values,
        where: 'id = ?',
        whereArgs: [product.id],
      );
      await t.update(
        'inventory',
        {'reorder_level': product.reorderLevel},
        where: 'product_id = ?',
        whereArgs: [product.id],
      );
      return updated;
    });
  }

  @override
  Future<int> delete(int id) async {
    final db = await _db;
    try {
      return await db.transaction((t) async {
        final references = await t.query('sale_items', columns: ['id'], where: 'product_id = ?', whereArgs: [id], limit: 1);
        if (references.isNotEmpty) {
          throw const ProductInUseException('This product has sales history and cannot be deleted.');
        }
        return t.delete('products', where: 'id = ?', whereArgs: [id]);
      });
    } on DatabaseException catch (e) {
      if (e.toString().toLowerCase().contains('foreign key')) {
        throw const ProductInUseException('This product is still in use and cannot be deleted.');
      }
      rethrow;
    }
  }

  @override
  Future<Product?> getById(int id) async {
    final db = await _db;
    final maps = await db.query(
      'products',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return Product.fromMap(maps.first);
  }

  @override
  Future<Product?> getByBarcode(String barcode) async {
    final db = await _db;
    final maps = await db.query(
      'products',
      where: 'barcode = ?',
      whereArgs: [barcode],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return Product.fromMap(maps.first);
  }

  @override
  Future<List<Product>> getAll({bool activeOnly = true}) async {
    final db = await _db;
    final where = activeOnly ? 'is_active = 1' : null;
    final maps = await db.query(
      'products',
      where: where,
      orderBy: 'name ASC',
    );
    return maps.map(Product.fromMap).toList();
  }

  @override
  Future<List<Product>> search(String query) async {
    final db = await _db;
    final maps = await db.query(
      'products',
      where: 'is_active = 1 AND (name LIKE ? OR barcode LIKE ? OR category LIKE ?)',
      whereArgs: ['%$query%', '%$query%', '%$query%'],
      orderBy: 'name ASC',
    );
    return maps.map(Product.fromMap).toList();
  }

  @override
  Future<List<Product>> getByCategory(String category) async {
    final db = await _db;
    final maps = await db.query(
      'products',
      where: 'is_active = 1 AND category = ?',
      whereArgs: [category],
      orderBy: 'name ASC',
    );
    return maps.map(Product.fromMap).toList();
  }
}
