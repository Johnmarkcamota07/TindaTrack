import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../core/errors/store_exception.dart';
import '../core/utils/unit_conversion.dart';

/// Product catalog and unit-of-measure operations, mixed into [StoreService].
mixin StoreServiceProducts {
  Future<Database> get db;
  String get now;
  Future<void> revaluateThreshold(int productId);

  Future<List<Map<String, Object?>>> products({String search = ''}) async {
    final d = await db;
    final escaped = search
        .replaceAll('!', '!!')
        .replaceAll('%', '!%')
        .replaceAll('_', '!_');
    return d.rawQuery(
      '''
      SELECT p.*,
             COALESCE(i.current_stock_quantity, 0) AS stock,
             COALESCE(i.last_restock_quantity, 0) AS last_restock,
             COALESCE(i.reorder_level, p.reorder_level, 5) AS inventory_reorder_level
      FROM products p
      LEFT JOIN inventory i ON i.product_id = p.id
      WHERE p.is_active = 1 AND (p.name LIKE ? ESCAPE '!' OR p.barcode LIKE ? ESCAPE '!' OR p.category LIKE ? ESCAPE '!')
      ORDER BY p.name
    ''',
      ['%$escaped%', '%$escaped%', '%$escaped%'],
    );
  }

  /// Returns a product's existing barcode or creates a stable app barcode value.
  /// The barcode stores only this identifier; mutable price and stock are queried
  /// from the database when the code is scanned.
  Future<String> ensureProductBarcode(int productId) async {
    final d = await db;
    return d.transaction((txn) async {
      final rows = await txn.query(
        'products',
        columns: ['barcode'],
        where: 'id = ? AND is_active = 1',
        whereArgs: [productId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const StoreException('This product is no longer available.');
      }
      final existing = (rows.first['barcode'] as String?)?.trim();
      if (existing != null && existing.isNotEmpty) return existing;

      final barcode = 'TINDATRACK-PRODUCT-$productId';
      final collision = await txn.query(
        'products',
        columns: ['id'],
        where: 'barcode = ? AND id != ?',
        whereArgs: [barcode, productId],
        limit: 1,
      );
      if (collision.isNotEmpty) {
        throw const StoreException(
          'Could not create a unique barcode for this product.',
        );
      }
      await txn.update(
        'products',
        {'barcode': barcode},
        where: 'id = ?',
        whereArgs: [productId],
      );
      return barcode;
    });
  }

  /// Finds an active product by its exact barcode value, with current stock.
  Future<Map<String, Object?>?> productByBarcode(String barcode) async {
    final d = await db;
    final rows = await d.rawQuery(
      '''
      SELECT p.*,
             COALESCE(i.current_stock_quantity, 0) AS stock,
             COALESCE(i.last_restock_quantity, 0) AS last_restock,
             COALESCE(i.reorder_level, p.reorder_level, 5) AS inventory_reorder_level
      FROM products p
      LEFT JOIN inventory i ON i.product_id = p.id
      WHERE p.is_active = 1 AND p.barcode = ?
      LIMIT 1
    ''',
      [barcode.trim()],
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> saveProduct({
    int? id,
    required String name,
    required String category,
    required int cost,
    required int price,
    required int stock,
    required int reorderLevel,
    String? barcode,
    Uint8List? imageBytes,
    bool removeImage = false,
  }) async {
    if (name.trim().isEmpty) {
      throw const StoreException('Enter a product name.');
    }
    if (cost < 0 || price < 0) {
      throw const StoreException('Prices cannot be negative.');
    }
    if (stock < 0) {
      throw const StoreException('Opening stock cannot be negative.');
    }
    if (stock > UnitConversion.maxBaseQuantity) {
      throw const StoreException('Opening stock is too large.');
    }
    if (reorderLevel < 0) {
      throw const StoreException('Reorder level cannot be negative.');
    }

    final d = await db;
    final stamp = now;
    final cleanName = name.trim();
    final cleanCategory = category.trim().isEmpty ? 'General' : category.trim();
    final cleanBarcode = barcode?.trim().isNotEmpty == true
        ? barcode!.trim()
        : null;

    var savedProductId = id;
    await d.transaction((t) async {
      if (cleanBarcode != null) {
        final duplicates = await t.query(
          'products',
          columns: ['id'],
          where: id == null ? 'barcode = ?' : 'barcode = ? AND id != ?',
          whereArgs: id == null ? [cleanBarcode] : [cleanBarcode, id],
          limit: 1,
        );
        if (duplicates.isNotEmpty) {
          throw const StoreException(
            'This barcode / SKU is already assigned to another product.',
          );
        }
      }

      final int productId;
      if (id == null) {
        productId = await t.insert('products', {
          'name': cleanName,
          'barcode': cleanBarcode,
          'category': cleanCategory,
          'cost_price_cents': cost,
          'selling_price_cents': price,
          'reorder_level': reorderLevel,
          'created_at': stamp,
          'image_bytes': imageBytes,
        });
      } else {
        productId = id;
        await t.update(
          'products',
          {
            'name': cleanName,
            'barcode': cleanBarcode,
            'category': cleanCategory,
            'cost_price_cents': cost,
            'selling_price_cents': price,
            'reorder_level': reorderLevel,
            if (imageBytes != null || removeImage)
              'image_bytes': removeImage ? null : imageBytes,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      savedProductId = productId;

      final rows = await t.query(
        'inventory',
        where: 'product_id = ?',
        whereArgs: [productId],
      );

      if (rows.isEmpty) {
        await t.insert('inventory', {
          'product_id': productId,
          'current_stock_quantity': stock,
          'last_restock_quantity': stock,
          'reorder_level': reorderLevel,
          'updated_at': stamp,
        });
        if (stock > 0) {
          final unit = await t.query(
            'products',
            columns: ['unit_type'],
            where: 'id = ?',
            whereArgs: [productId],
          );
          await t.insert('stock_movements', {
            'product_id': productId,
            'movement_type': 'restock',
            'quantity': stock,
            'reference_quantity': stock,
            'notes': 'Opening stock',
            'entered_quantity': stock,
            'entered_unit': unit.first['unit_type'],
            'balance_after': stock,
            'created_at': stamp,
          });
        }
      } else {
        await t.update(
          'inventory',
          {'reorder_level': reorderLevel, 'updated_at': stamp},
          where: 'product_id = ?',
          whereArgs: [productId],
        );
      }
    });
    // Reorder-level edits can resolve an existing alert or create one. Recheck
    // after the write transaction commits so this does not start a nested DB
    // transaction.
    await revaluateThreshold(savedProductId!);
  }

  // ------------------------------------------------------------------- units

  Future<List<Map<String, Object?>>> unitsFor(int productId) async {
    final d = await db;
    return d.query(
      'product_units',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'base_qty, unit_name',
    );
  }

  /// Defines "1 [name] = [baseQty] base units" for a product (e.g. box = 12).
  Future<void> saveUnit({
    required int productId,
    required String name,
    required int baseQty,
  }) async {
    final cleaned = name.trim();
    if (cleaned.isEmpty) throw const StoreException('Enter a unit name.');
    if (cleaned.length > 20) {
      throw const StoreException(
        'Unit name is too long (20 characters maximum).',
      );
    }
    if (baseQty < 2 || baseQty > UnitConversion.maxRatio) {
      throw const StoreException(
        'A unit must contain between 2 and ${UnitConversion.maxRatio} base units.',
      );
    }

    final d = await db;
    final stamp = now;
    await d.transaction((t) async {
      final product = await t.query(
        'products',
        columns: ['unit_type'],
        where: 'id = ?',
        whereArgs: [productId],
      );
      if (product.isEmpty) throw const StoreException('Product not found.');

      final baseUnit = product.first['unit_type'] as String;
      if (cleaned.toLowerCase() == baseUnit.toLowerCase()) {
        throw StoreException(
          '"$cleaned" is already the base unit of this product.',
        );
      }

      final duplicate = await t.rawQuery(
        'SELECT 1 FROM product_units WHERE product_id = ? AND lower(unit_name) = lower(?)',
        [productId, cleaned],
      );
      if (duplicate.isNotEmpty) {
        throw StoreException(
          'This product already has a unit named "$cleaned".',
        );
      }

      await t.insert('product_units', {
        'product_id': productId,
        'unit_name': cleaned,
        'base_qty': baseQty,
        'created_at': stamp,
      });
    });
  }

  /// Past movements keep the unit name as text, so history is unaffected.
  Future<void> deleteUnit(int unitId) async {
    final d = await db;
    final removed = await d.delete(
      'product_units',
      where: 'id = ?',
      whereArgs: [unitId],
    );
    if (removed == 0) throw const StoreException('Unit not found.');
  }

  // ---------------------------------------------------------- purchase prices

  /// Records a purchase price for a product (used by recommendation engine).
  Future<void> recordPurchasePrice({
    required int productId,
    required int purchasePriceCents,
    required String unitName,
    required int quantity,
    String source = 'manual',
    String note = '',
  }) async {
    if (purchasePriceCents < 0) {
      throw const StoreException('Purchase price cannot be negative.');
    }
    if (quantity <= 0) {
      throw const StoreException('Quantity must be positive.');
    }
    final d = await db;
    await d.insert('purchase_price_history', {
      'product_id': productId,
      'purchase_price_cents': purchasePriceCents,
      'unit_name': unitName.trim(),
      'quantity': quantity,
      'source': source,
      'notes': note.trim(),
      'created_at': now,
    });
  }

  /// Gets the latest purchase price for a product.
  Future<int?> getLatestPurchasePrice(int productId) async {
    final d = await db;
    final rows = await d.query(
      'purchase_price_history',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['purchase_price_cents'] as int;
  }
}
