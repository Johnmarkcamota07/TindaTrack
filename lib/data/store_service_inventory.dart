import 'package:sqflite/sqflite.dart';

import '../core/errors/store_exception.dart';
import '../core/utils/unit_conversion.dart';
import '../domain/entities/integrity_report.dart';

/// Stock movement and inventory integrity operations, mixed into [StoreService].
mixin StoreServiceInventory {
  Future<Database> get db;
  String get now;
  Future<void> revaluateThresholdInTransaction(
    DatabaseExecutor t,
    int productId,
    String stamp,
  );

  /// [restock] = true adds stock and makes the added amount the new warning
  /// reference. [restock] = false applies a signed adjustment (a reason is
  /// required) and never touches the reference quantity.
  ///
  /// [qty] is in the chosen unit. When [unitId] is null it is in the
  /// product's base unit; otherwise it is converted using the unit's ratio.
  /// The movement keeps both the entered amount/unit and the base quantity.
  Future<void> changeStock(
    int productId,
    int qty, {
    required bool restock,
    String note = '',
    int? unitId,
  }) async {
    if (restock && qty <= 0) {
      throw const StoreException('Enter a quantity greater than zero.');
    }
    if (!restock && qty == 0) {
      throw const StoreException('Enter a non-zero adjustment.');
    }
    final reason = note.trim();
    if (!restock && reason.isEmpty) {
      throw const StoreException('Enter a reason for the adjustment.');
    }

    final d = await db;
    final stamp = now;

    await d.transaction((t) async {
      final rows = await t.rawQuery(
        '''
        SELECT i.current_stock_quantity AS stock, p.unit_type AS base_unit
        FROM inventory i
        JOIN products p ON p.id = i.product_id
        WHERE i.product_id = ?
      ''',
        [productId],
      );
      if (rows.isEmpty) throw const StoreException('Product not found.');

      final current = rows.first['stock'] as int;
      final baseUnit = rows.first['base_unit'] as String;

      var ratio = 1;
      var enteredUnit = baseUnit;
      if (unitId != null) {
        final unitRows = await t.query(
          'product_units',
          where: 'id = ? AND product_id = ?',
          whereArgs: [unitId, productId],
        );
        if (unitRows.isEmpty) {
          throw const StoreException(
            'That unit does not belong to this product.',
          );
        }
        ratio = unitRows.first['base_qty'] as int;
        enteredUnit = unitRows.first['unit_name'] as String;
      }

      final delta = UnitConversion.toBase(qty, ratio);
      final next = current + delta;
      if (next < 0) {
        throw StoreException(
          'Stock cannot go below zero (only $current in stock).',
        );
      }

      await t.update(
        'inventory',
        {
          'current_stock_quantity': next,
          if (restock) 'last_restock_quantity': delta,
          'updated_at': stamp,
        },
        where: 'product_id = ?',
        whereArgs: [productId],
      );

      await t.insert('stock_movements', {
        'product_id': productId,
        'movement_type': restock ? 'restock' : 'adjustment',
        'quantity': delta,
        'reference_quantity': restock ? delta : null,
        'notes': reason,
        'entered_quantity': qty,
        'entered_unit': enteredUnit,
        'balance_after': next,
        'created_at': stamp,
      });

      await revaluateThresholdInTransaction(t, productId, stamp);
    });
  }

  /// Newest first.
  Future<List<Map<String, Object?>>> movementsFor(
    int productId, {
    int limit = 100,
  }) async {
    final d = await db;
    return d.query(
      'stock_movements',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'id DESC',
      limit: limit,
    );
  }

  /// Cross-checks stock levels against the movement history and the basic
  /// shape of every inventory record. Read-only.
  Future<IntegrityReport> verifyInventoryIntegrity() async {
    final d = await db;
    final issues = <IntegrityIssue>[];
    final rows = await d.rawQuery(
      '''
      SELECT p.id AS id,
             p.name AS name,
             i.product_id AS inventory_id,
             COALESCE(i.current_stock_quantity, 0) AS stock,
             COALESCE(i.last_restock_quantity, 0) AS last_restock,
             COALESCE(i.reorder_level, 5) AS reorder_level,
             COALESCE((SELECT SUM(m.quantity) FROM stock_movements m
                       WHERE m.product_id = p.id), 0) AS moved
      FROM products p
      LEFT JOIN inventory i ON i.product_id = p.id
      ORDER BY p.name
    ''',
    );
    for (final r in rows) {
      final inventoryId = r['inventory_id'];
      final stock = r['stock'] as int;
      final moved = r['moved'] as int;
      if (inventoryId == null) {
        issues.add(
          IntegrityIssue(productName: r['name'] as String, message: 'has no inventory record.'),
        );
        continue;
      }
      if (stock < 0) {
        issues.add(
          IntegrityIssue(productName: r['name'] as String, message: 'has negative stock ($stock).'),
        );
      }
      if (stock != moved) {
        issues.add(
          IntegrityIssue(
            productName: r['name'] as String,
            message: 'stock is $stock but the movement history adds up to $moved.',
          ),
        );
      }
      if ((r['last_restock'] as int) < 0) {
        issues.add(
          IntegrityIssue(productName: r['name'] as String, message: 'has a negative restock reference.'),
        );
      }
      final reorderLevel = r['reorder_level'] as int;
      if (reorderLevel < 0) {
        issues.add(
          IntegrityIssue(
            productName: r['name'] as String,
            message: 'has a negative reorder level ($reorderLevel).',
          ),
        );
      }
    }

    final orphans = await d.rawQuery(
      '''
      SELECT i.product_id AS id
      FROM inventory i
      LEFT JOIN products p ON p.id = i.product_id
      WHERE p.id IS NULL
    ''',
    );
    for (final o in orphans) {
      issues.add(
        IntegrityIssue(
          productName: 'Product #${o['id']}',
          message: 'has an inventory record but no product.',
        ),
      );
    }

    return IntegrityReport(productsChecked: rows.length, issues: issues);
  }
}
