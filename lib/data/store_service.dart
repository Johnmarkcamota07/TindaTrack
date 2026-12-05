import 'dart:io' as io;
import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../core/errors/store_exception.dart';
import '../core/utils/unit_conversion.dart';
import '../domain/entities/integrity_report.dart';
import 'ai_interpreter.dart';
import 'database/database_helper.dart';
import 'recommendation_engine.dart'
    show
        RecommendationEngine,
        PurchaseSuggestion,
        DailySales,
        SlowMover,
        BestSeller,
        InventoryValuation;
import 'store_service_returns.dart';

/// Single entry point the UI uses for all database work.
/// Every multi-step write runs inside one SQLite transaction.
class StoreService with StoreServiceReturns {
  StoreService._(this._helper, this._aiInterpreter);

  /// For tests: a service backed by its own database file.
  StoreService.withHelper(DatabaseHelper helper, {AIInterpreter? aiInterpreter})
    : this._(helper, aiInterpreter ?? AIInterpreter());

  /// Creates a service with app-level dependencies supplied by DI.
  StoreService.withDependencies({
    required DatabaseHelper helper,
    required AIInterpreter aiInterpreter,
  }) : this._(helper, aiInterpreter);

  static final instance = StoreService.withHelper(DatabaseHelper.instance);

  final DatabaseHelper _helper;

  /// AI interpreter for advisory explanations (optional, disabled by default).
  final AIInterpreter _aiInterpreter;

  @override
  DatabaseHelper get dbHelper => _helper;

  Future<Database> get db => _helper.database;
  Future<Database> get databaseAccess => _helper.database;
  String get now => DateTime.now().toIso8601String();

  Future<void> archiveRecord({
    required String recordType,
    required String recordId,
    required String summary,
    required Object data,
  }) async {
    final d = await db;
    await d.insert('record_archive', {
      'record_type': recordType,
      'record_id': recordId,
      'summary': summary,
      'data_json': jsonEncode(data),
      'archived_at': now,
    });
  }

  Future<void> archiveAndDeleteCustomer(int customerId) async {
    final d = await db;
    await d.transaction((txn) async {
      final rows = await txn.query(
        'customers',
        where: 'id = ?',
        whereArgs: [customerId],
      );
      if (rows.isEmpty) return;
      final credit = await txn.query(
        'credit_transactions',
        where: 'customer_id = ?',
        whereArgs: [customerId],
      );
      await txn.insert('record_archive', {
        'record_type': 'customer',
        'record_id': '$customerId',
        'summary': 'Deleted customer: ${rows.first['name']}',
        'data_json': jsonEncode({
          'customer': rows.first,
          'credit_transactions': credit,
        }),
        'archived_at': now,
      });
      await txn.delete('customers', where: 'id = ?', whereArgs: [customerId]);
    });
  }

  Future<void> archiveAndDeleteSale(int saleId) async {
    final d = await db;
    await d.transaction((txn) async {
      final sales = await txn.query(
        'sales',
        where: 'id = ?',
        whereArgs: [saleId],
      );
      if (sales.isEmpty) return;
      final sale = sales.first;
      final items = await txn.query(
        'sale_items',
        where: 'sale_id = ?',
        whereArgs: [saleId],
      );
      final returns = await txn.query(
        'sale_returns',
        where: 'sale_id = ?',
        whereArgs: [saleId],
      );
      final returnItems = <Map<String, Object?>>[];
      final movements = await txn.query(
        'stock_movements',
        where: '(movement_type = ? AND notes = ?) OR notes LIKE ?',
        whereArgs: ['sale', sale['receipt_number'], 'Sale #$saleId return:%'],
      );
      for (final ret in returns) {
        returnItems.addAll(
          await txn.query(
            'sale_return_items',
            where: 'return_id = ?',
            whereArgs: [ret['id']],
          ),
        );
      }
      final credits = await txn.query(
        'credit_transactions',
        where: 'sale_id = ?',
        whereArgs: [saleId],
      );
      await txn.insert('record_archive', {
        'record_type': 'sale',
        'record_id': '$saleId',
        'summary': 'Deleted sale ${sale['receipt_number']}',
        'data_json': jsonEncode({
          'sale': sale,
          'items': items,
          'returns': returns,
          'return_items': returnItems,
          'credit_transactions': credits,
          'stock_movements': movements,
        }),
        'archived_at': now,
      });

      final customerId = sale['customer_id'] as int?;
      if (customerId != null && sale['payment_type'] == 'credit') {
        final reversed = credits
            .where((row) => row['transaction_type'] == 'return_reversal')
            .fold<int>(0, (sum, row) => sum + (row['amount_cents'] as int));
        await txn.rawUpdate(
          'UPDATE customers SET current_credit_cents = current_credit_cents - ? WHERE id = ?',
          [(sale['total_amount_cents'] as int) - reversed, customerId],
        );
      }

      for (final item in items) {
        final productId = item['product_id'] as int;
        final sold =
            (item['quantity'] as int) *
            ((item['conversion_factor'] as int?) ?? 1);
        final returned = returnItems
            .where((row) => row['sale_item_id'] == item['id'])
            .fold<int>(0, (sum, row) => sum + (row['base_quantity'] as int));
        final restore = sold - returned;
        if (restore > 0) {
          await txn.rawUpdate(
            'UPDATE inventory SET current_stock_quantity = current_stock_quantity + ?, updated_at = ? WHERE product_id = ?',
            [restore, now, productId],
          );
        }
      }
      for (final ret in returns) {
        await txn.delete(
          'sale_return_items',
          where: 'return_id = ?',
          whereArgs: [ret['id']],
        );
      }
      await txn.delete(
        'sale_returns',
        where: 'sale_id = ?',
        whereArgs: [saleId],
      );
      await txn.delete(
        'credit_transactions',
        where: 'sale_id = ?',
        whereArgs: [saleId],
      );
      await txn.delete(
        'stock_movements',
        where: 'movement_type = ? AND notes = ?',
        whereArgs: ['sale', sale['receipt_number']],
      );
      await txn.delete(
        'stock_movements',
        where: 'notes LIKE ?',
        whereArgs: ['Sale #$saleId return:%'],
      );
      await txn.delete('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
      await txn.delete('sales', where: 'id = ?', whereArgs: [saleId]);
    });
  }

  Future<void> archiveProduct(int productId) async {
    final d = await db;
    await d.transaction((txn) async {
      final rows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [productId],
      );
      if (rows.isEmpty) return;
      final inventory = await txn.query(
        'inventory',
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      final units = await txn.query(
        'product_units',
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      final movements = await txn.query(
        'stock_movements',
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      final purchasePrices = await txn.query(
        'purchase_price_history',
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      final notifications = await txn.query(
        'notifications',
        where: 'product_id = ?',
        whereArgs: [productId],
      );
      final productSnapshot = Map<String, Object?>.from(rows.first);
      final image = productSnapshot['image_bytes'];
      if (image is Uint8List) {
        productSnapshot['image_bytes'] = base64Encode(image);
      }
      await txn.insert('record_archive', {
        'record_type': 'product',
        'record_id': '$productId',
        'summary': 'Archived product: ${rows.first['name']}',
        'data_json': jsonEncode({
          'product': productSnapshot,
          'inventory': inventory,
          'units': units,
          'stock_movements': movements,
          'purchase_price_history': purchasePrices,
          'notifications': notifications,
        }),
        'archived_at': now,
      });
      // Historical sale and return rows reference this product, so deactivate
      // it to preserve those ledgers while removing it from active product lists.
      await txn.update(
        'products',
        {'is_active': 0},
        where: 'id = ?',
        whereArgs: [productId],
      );
    });
  }

  /// Whether AI assistance is enabled. Defaults to false (offline-first,
  /// deterministic-only mode).
  Future<bool> get isAIEnabled async {
    final d = await db;
    final rows = await d.query(
      'settings',
      where: 'key = ?',
      whereArgs: ['ai_assistance_enabled'],
    );
    if (rows.isEmpty) return false;
    return (rows.first['value'] as String) == '1';
  }

  /// Sets AI assistance enabled/disabled in settings.
  Future<void> setAIEnabled(bool enabled) async {
    final d = await db;
    final val = enabled ? '1' : '0';
    await d.insert('settings', {
      'key': 'ai_assistance_enabled',
      'value': val,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    _aiInterpreter.initialize(enabled: enabled);
  }

  // ---------------------------------------------------------------- products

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

  // --------------------------------------------------------------- inventory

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

      await _revaluateThresholdInTransaction(t, productId, stamp);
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

  // ------------------------------------------------------------ purchase prices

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

  // --------------------------------------------------------------- integrity

  /// Cross-checks stock levels against the movement history and the basic
  /// shape of every inventory record. Read-only.
  Future<IntegrityReport> verifyInventoryIntegrity() async {
    final d = await db;
    final issues = <IntegrityIssue>[];

    final rows = await d.rawQuery('''
      SELECT p.id AS id,
             p.name AS name,
             i.product_id AS inventory_id,
             COALESCE(i.current_stock_quantity, 0) AS stock,
             COALESCE(i.last_restock_quantity, 0) AS last_restock,
             COALESCE(i.reorder_level, 5) AS reorder_level,
             COALESCE((SELECT SUM(m.quantity)
                       FROM stock_movements m
                       WHERE m.product_id = p.id), 0) AS moved
      FROM products p
      LEFT JOIN inventory i ON i.product_id = p.id
      ORDER BY p.name
    ''');

    for (final r in rows) {
      final name = r['name'] as String;
      final stock = r['stock'] as int;
      final moved = r['moved'] as int;

      if (r['inventory_id'] == null) {
        issues.add(
          IntegrityIssue(
            productName: name,
            message: 'has no inventory record.',
          ),
        );
        continue;
      }
      if (stock < 0) {
        issues.add(
          IntegrityIssue(
            productName: name,
            message: 'has negative stock ($stock).',
          ),
        );
      }
      if (stock != moved) {
        issues.add(
          IntegrityIssue(
            productName: name,
            message:
                'stock is $stock but the movement history adds up to $moved.',
          ),
        );
      }
      if ((r['last_restock'] as int) < 0) {
        issues.add(
          IntegrityIssue(
            productName: name,
            message: 'has a negative restock reference.',
          ),
        );
      }
      final reorderLevel = r['reorder_level'] as int;
      if (reorderLevel < 0) {
        issues.add(
          IntegrityIssue(
            productName: name,
            message: 'has a negative reorder level ($reorderLevel).',
          ),
        );
      }
    }

    final orphans = await d.rawQuery('''
      SELECT i.product_id AS id
      FROM inventory i
      LEFT JOIN products p ON p.id = i.product_id
      WHERE p.id IS NULL
    ''');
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

  // --------------------------------------------------------------- customers

  Future<List<Map<String, Object?>>> customers() async {
    final d = await db;
    return d.query('customers', orderBy: 'name');
  }

  Future<void> addCustomer(String name, String contact) async {
    if (name.trim().isEmpty) {
      throw const StoreException('Enter a customer name.');
    }
    final d = await db;
    await d.insert('customers', {
      'name': name.trim(),
      'contact_number': contact.trim(),
      'created_at': now,
    });
  }

  Future<void> payment(int customerId, int cents) async {
    final d = await db;
    final stamp = now;

    await d.transaction((t) async {
      final rows = await t.query(
        'customers',
        where: 'id = ?',
        whereArgs: [customerId],
      );
      if (rows.isEmpty) throw const StoreException('Customer not found.');

      final before = rows.first['current_credit_cents'] as int;
      if (cents <= 0) {
        throw const StoreException('Payment amount must be greater than zero.');
      }
      // Allow overpayment - negative balance means advance/prepayment
      final after = before - cents;

      await t.update(
        'customers',
        {'current_credit_cents': after},
        where: 'id = ?',
        whereArgs: [customerId],
      );
      await t.insert('credit_transactions', {
        'customer_id': customerId,
        'transaction_type': 'payment',
        'amount_cents': cents,
        'balance_after_cents': after,
        'created_at': stamp,
      });
    });
  }

  // ----------------------------------------------------------------- reports

  Future<int> salesToday() async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    return _cashSalesBetween(
      start.toIso8601String(),
      start.add(const Duration(days: 1)).toIso8601String(),
    );
  }

  /// Net sales revenue includes cash and credit sales, less recorded refunds.
  Future<int> netSalesRevenueToday() async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    return _netSalesBetween(
      start.toIso8601String(),
      start.add(const Duration(days: 1)).toIso8601String(),
    );
  }

  /// Net sales revenue includes both cash and credit sales, less refunds.
  Future<int> _netSalesBetween(String start, String end) async {
    final d = await db;
    final rows = await d.rawQuery(
      '''
      SELECT
        COALESCE((SELECT SUM(total_amount_cents) FROM sales
                  WHERE created_at >= ? AND created_at < ?), 0) -
        COALESCE((SELECT SUM(total_refund_centavos) FROM sale_returns
                  WHERE created_at >= ? AND created_at < ?), 0) AS total
    ''',
      [start, end, start, end],
    );
    return (rows.first['total'] as num).toInt();
  }

  Future<int> _cashSalesBetween(String start, String end) async {
    final d = await db;
    final rows = await d.rawQuery(
      '''
      SELECT
        COALESCE((SELECT SUM(total_amount_cents) FROM sales
                  WHERE payment_type = 'cash' AND created_at >= ? AND created_at < ?), 0) -
        COALESCE((SELECT SUM(cash_refund_centavos) FROM sale_returns
                  WHERE created_at >= ? AND created_at < ?), 0) AS total
    ''',
      [start, end, start, end],
    );
    return (rows.first['total'] as num).toInt();
  }

  Future<List<Map<String, Object?>>> recentSales({int? limit}) async {
    final d = await db;
    return d.rawQuery(
      'SELECT * FROM sales ORDER BY id DESC${limit == null ? '' : ' LIMIT ?'}',
      limit == null ? null : [limit],
    );
  }

  /// Recent sales enriched for the dashboard: item count and the customer
  /// name for credit (utang) sales.
  Future<List<Map<String, Object?>>> recentSalesDetailed({
    int limit = 5,
  }) async {
    final d = await db;
    return d.rawQuery(
      '''
      SELECT s.*,
             (SELECT COALESCE(SUM(si.quantity), 0) FROM sale_items si WHERE si.sale_id = s.id) AS item_count,
             c.name AS customer_name
      FROM sales s
      LEFT JOIN customers c ON c.id = s.customer_id
      ORDER BY s.id DESC
      LIMIT ?
    ''',
      [limit],
    );
  }

  /// Number of transactions recorded today.
  Future<int> salesCountToday() async {
    final d = await db;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final r = await d.rawQuery(
      'SELECT COUNT(*) AS n FROM sales WHERE created_at >= ? AND created_at < ?',
      [
        start.toIso8601String(),
        start.add(const Duration(days: 1)).toIso8601String(),
      ],
    );
    return r.first['n'] as int;
  }

  /// Sales total for the previous calendar week (the 7 days before today).
  Future<int> salesLast7DaysBeforeToday() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _cashSalesBetween(
      today.subtract(const Duration(days: 7)).toIso8601String(),
      today.toIso8601String(),
    );
  }

  /// Estimated gross profit for the selected period, after recorded returns.
  /// Uses current product costs because historical cost snapshots are not stored.
  Future<int> estimatedGrossProfit({int periodDays = 7}) async {
    if (![7, 14, 30].contains(periodDays)) {
      throw ArgumentError.value(periodDays, 'periodDays', 'Use 7, 14, or 30.');
    }
    final d = await db;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = today
        .subtract(Duration(days: periodDays - 1))
        .toIso8601String();
    final end = today.add(const Duration(days: 1)).toIso8601String();
    final r = await d.rawQuery(
      '''
      SELECT
        COALESCE((
          SELECT SUM(si.subtotal_cents - si.quantity * COALESCE(si.conversion_factor, 1) * p.cost_price_cents)
          FROM sale_items si
          JOIN sales s ON s.id = si.sale_id
          JOIN products p ON p.id = si.product_id
          WHERE s.created_at >= ? AND s.created_at < ?
        ), 0) - COALESCE((
          SELECT SUM(sri.subtotal_centavos - sri.base_quantity * p.cost_price_cents)
          FROM sale_return_items sri
          JOIN sale_returns sr ON sr.id = sri.return_id
          JOIN products p ON p.id = sri.product_id
          WHERE sr.created_at >= ? AND sr.created_at < ?
        ), 0) AS profit
    ''',
      [start, end, start, end],
    );
    return (r.first['profit'] as num).toInt();
  }

  /// Compatibility helper for the dashboard's 7-day profit tile.
  Future<int> profitLast7Days() => estimatedGrossProfit(periodDays: 7);

  Future<Map<String, Object?>> saleReceipt(int saleId) async {
    final d = await db;
    final sales = await d.query(
      'sales',
      where: 'id = ?',
      whereArgs: [saleId],
      limit: 1,
    );
    if (sales.isEmpty) throw const StoreException('Sale not found.');
    final items = await d.rawQuery(
      '''
      SELECT p.name, si.quantity, si.unit_price_cents, si.subtotal_cents,
             COALESCE(si.unit_name, p.unit_type, 'piece') AS unit_name
      FROM sale_items si JOIN products p ON p.id = si.product_id
      WHERE si.sale_id = ? ORDER BY si.id
    ''',
      [saleId],
    );
    return {'sale': sales.first, 'items': items};
  }

  Future<List<Map<String, Object?>>> creditCustomers({
    required bool paidArchive,
  }) async {
    final d = await db;
    return d.rawQuery('''
      SELECT c.* FROM customers c
      WHERE ${paidArchive ? 'c.current_credit_cents <= 0' : 'c.current_credit_cents > 0'}
        AND EXISTS (SELECT 1 FROM credit_transactions ct WHERE ct.customer_id = c.id)
      ORDER BY c.name COLLATE NOCASE
    ''');
  }

  Future<List<Map<String, Object?>>> creditAgingSummary() async {
    final d = await db;
    return d.rawQuery('''
      SELECT c.name, c.current_credit_cents,
             MIN(ct.created_at) AS oldest_credit_record
      FROM customers c
      JOIN credit_transactions ct ON ct.customer_id = c.id
      WHERE c.current_credit_cents > 0 AND ct.transaction_type = 'charge'
      GROUP BY c.id, c.name, c.current_credit_cents
      ORDER BY oldest_credit_record ASC
    ''');
  }

  Future<List<Map<String, Object?>>> customerCreditActivity(
    int customerId,
  ) async {
    final d = await db;
    return d.rawQuery(
      '''
      SELECT ct.*, s.receipt_number
      FROM credit_transactions ct LEFT JOIN sales s ON s.id = ct.sale_id
      WHERE ct.customer_id = ? ORDER BY ct.id DESC
    ''',
      [customerId],
    );
  }

  Future<int> totalCredit() async {
    final d = await db;
    final r = await d.rawQuery(
      '''SELECT COALESCE(SUM(CASE WHEN current_credit_cents > 0
        THEN current_credit_cents ELSE 0 END), 0) AS total FROM customers''',
    );
    return r.first['total'] as int;
  }

  Future<int> lowStockCount() async {
    final d = await db;
    final r = await d.rawQuery('''
      SELECT COUNT(*) AS n FROM inventory i
      JOIN products p ON p.id = i.product_id
      WHERE p.is_active = 1
        AND i.current_stock_quantity <= i.reorder_level
    ''');
    return r.first['n'] as int;
  }

  Future<List<Map<String, Object?>>> lowStock() async {
    final d = await db;
    return d.rawQuery('''
      SELECT p.name,
             i.current_stock_quantity AS stock,
             i.reorder_level AS warning
      FROM inventory i
      JOIN products p ON p.id = i.product_id
      WHERE p.is_active = 1
        AND i.current_stock_quantity <= i.reorder_level
      ORDER BY p.name
    ''');
  }

  // --------------------------------------------------------------- notifications

  /// Ensures a daily low-stock notification exists for [productId].
  /// Uses deduplication key to prevent multiple notifications per day.
  Future<void> _ensureLowStockNotification(
    Transaction t,
    int productId, {
    required String warningType,
    required String stamp,
  }) async {
    final today = stamp.substring(0, 10); // YYYY-MM-DD
    final dedupKey = '$productId|$warningType|$today';

    final existing = await t.query(
      'notifications',
      where: 'deduplication_key = ?',
      whereArgs: [dedupKey],
    );
    if (existing.isNotEmpty) return; // Already notified today

    await t.insert('notifications', {
      'product_id': productId,
      'warning_type': warningType,
      'status': 'active',
      'issued_date': today,
      'deduplication_key': dedupKey,
      'created_at': stamp,
    });
  }

  /// Resolves active low-stock notifications when stock rises above threshold.
  Future<void> _resolveLowStockNotifications(
    Transaction t,
    int productId,
    String stamp,
  ) async {
    await t.update(
      'notifications',
      {'status': 'resolved', 'resolved_at': stamp},
      where: 'product_id = ? AND warning_type IN (?, ?) AND status = ?',
      whereArgs: [productId, 'low_stock', 'out_of_stock', 'active'],
    );
  }

  /// Re-evaluates threshold after a product or stock change.
  Future<void> revaluateThreshold(int productId) async {
    final d = await db;
    await d.transaction((t) async {
      await _revaluateThresholdInTransaction(t, productId, now);
    });
  }

  Future<void> _revaluateThresholdInTransaction(
    Transaction t,
    int productId,
    String stamp,
  ) async {
    final rows = await t.rawQuery(
      '''
      SELECT i.current_stock_quantity AS stock,
             i.reorder_level AS reorder_level
      FROM inventory i
      WHERE i.product_id = ?
    ''',
      [productId],
    );
    if (rows.isEmpty) return;

    final stock = rows.first['stock'] as int;
    final reorderLevel = rows.first['reorder_level'] as int;
    if (stock <= reorderLevel) {
      final warningType = stock == 0 ? 'out_of_stock' : 'low_stock';
      await t.update(
        'notifications',
        {'status': 'resolved', 'resolved_at': stamp},
        where: 'product_id = ? AND warning_type != ? AND status = ?',
        whereArgs: [productId, warningType, 'active'],
      );
      await _ensureLowStockNotification(
        t,
        productId,
        warningType: warningType,
        stamp: stamp,
      );
    } else {
      await _resolveLowStockNotifications(t, productId, stamp);
    }
  }

  /// Fetches active notifications for the dashboard.
  Future<List<Map<String, Object?>>> activeNotifications() async {
    final d = await db;
    final stamp = now;
    await d.transaction((t) async {
      final products = await t.rawQuery('''
        SELECT i.product_id
        FROM inventory i JOIN products p ON p.id = i.product_id
        WHERE p.is_active = 1
      ''');
      for (final row in products) {
        await _revaluateThresholdInTransaction(
          t,
          row['product_id'] as int,
          stamp,
        );
      }
    });
    return d.rawQuery('''
      SELECT n.*, p.name AS product_name,
             i.current_stock_quantity AS stock,
             i.reorder_level AS reorder_level,
             p.unit_type AS unit_type
      FROM notifications n
      JOIN products p ON p.id = n.product_id
      JOIN inventory i ON i.product_id = p.id
      WHERE n.status = 'active'
        AND n.id = (
          SELECT MAX(n2.id) FROM notifications n2
          WHERE n2.product_id = n.product_id AND n2.status = 'active'
        )
      ORDER BY CASE n.warning_type WHEN 'out_of_stock' THEN 0 ELSE 1 END,
               p.name
    ''');
  }

  /// Dismisses a notification (owner acknowledged but not resolved).
  Future<void> dismissNotification(int notificationId) async {
    final d = await db;
    await d.update(
      'notifications',
      {'status': 'dismissed'},
      where: 'id = ?',
      whereArgs: [notificationId],
    );
  }

  // --------------------------------------------------------- recommendation engine

  late final RecommendationEngine _recommendationEngine = RecommendationEngine(
    _helper,
  );

  /// Generates purchase recommendations using the deterministic engine.
  Future<List<PurchaseSuggestion>> getPurchaseRecommendations() async {
    final deterministic = await getDeterministicPurchaseRecommendations();
    if (await isAIEnabled) {
      _aiInterpreter.initialize(enabled: true);
      await _aiInterpreter.ensureReady();
      // Use AI to enhance them if enabled
      return _aiInterpreter.explainRecommendations(
        deterministic,
        budgetCents: await _getPurchaseBudgetCents(),
        periodDays: 14, // default period, could be configurable
      );
    }
    return deterministic;
  }

  /// Returns arithmetic recommendations without loading or calling the model.
  Future<List<PurchaseSuggestion>> getDeterministicPurchaseRecommendations() =>
      _recommendationEngine.generateRecommendations();

  /// Gets sales history for a specific product.
  Future<List<DailySales>> getProductSalesHistory(
    int productId, {
    int days = 30,
  }) async {
    return _recommendationEngine.getProductSalesHistory(productId, days);
  }

  /// Gets slow-moving products.
  Future<List<SlowMover>> getSlowMovers({int days = 30}) async {
    return _recommendationEngine.getSlowMovers(days);
  }

  /// Gets best-selling products.
  Future<List<BestSeller>> getBestSellers({
    int days = 30,
    int limit = 10,
  }) async {
    return _recommendationEngine.getBestSellers(days, limit: limit);
  }

  /// Gets inventory valuation.
  Future<InventoryValuation> getInventoryValuation() async {
    return _recommendationEngine.getInventoryValuation();
  }

  /// Creates a backup copy of the current database file.
  Future<String> createBackup() async {
    final currentDb = await db;
    final currentPath = currentDb.path;
    final timestamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    final backupPath = path.join(
      path.dirname(currentPath),
      'tindatrack_backup_$timestamp.db',
    );

    // Closing through DatabaseHelper clears its cached handle, flushes SQLite's
    // WAL, and ensures the next service call receives a fresh connection.
    await _helper.close();
    await io.File(currentPath).copy(backupPath);
    await db;

    return backupPath;
  }

  /// Imports a backup database file, replacing the current database.
  /// Returns true if import succeeded.
  Future<bool> importBackup(String backupFilePath) async {
    final source = io.File(backupFilePath);
    if (!await source.exists() || await source.length() == 0) {
      throw const StoreException('Backup file not found or empty.');
    }

    // Check the selected file before replacing the live database.
    final candidate = await openDatabase(backupFilePath, readOnly: true);
    try {
      final integrity = await candidate.rawQuery('PRAGMA integrity_check');
      if (integrity.isEmpty || integrity.first.values.first != 'ok') {
        throw const StoreException('This backup database is damaged.');
      }
      final tables = await candidate.rawQuery('''
        SELECT name FROM sqlite_master WHERE type = 'table'
      ''');
      final tableNames = tables.map((row) => row['name']).toSet();
      if (!tableNames.contains('products') ||
          !tableNames.contains('inventory')) {
        throw const StoreException('This is not a TindaTrack backup.');
      }
    } finally {
      await candidate.close();
    }

    final currentDb = await db;
    final currentPath = currentDb.path;
    final stagedPath = '$currentPath.restore.tmp';
    final previousPath = '$currentPath.restore.previous';
    await source.copy(stagedPath);

    await _helper.close();
    final liveFile = io.File(currentPath);
    final previousFile = io.File(previousPath);
    try {
      if (await previousFile.exists()) await previousFile.delete();
      await liveFile.copy(previousPath);
      if (await liveFile.exists()) await liveFile.delete();
      await io.File(stagedPath).rename(currentPath);
      await db;
      return true;
    } catch (e) {
      if (await previousFile.exists()) {
        if (await liveFile.exists()) await liveFile.delete();
        await previousFile.copy(currentPath);
      }
      await db;
      rethrow;
    } finally {
      final stagedFile = io.File(stagedPath);
      if (await stagedFile.exists()) await stagedFile.delete();
      if (await previousFile.exists()) await previousFile.delete();
    }
  }

  /// Verifies database integrity via the inventory integrity report.
  Future<IntegrityReport> verifyDatabaseIntegrity() async {
    return verifyInventoryIntegrity();
  }

  /// Updates a recommendation setting.
  Future<void> updateRecommendationSetting(String key, String value) async {
    return _recommendationEngine.updateSetting(key, value);
  }

  /// Gets current recommendation settings.
  Future<Map<String, String>> getRecommendationSettings() async {
    final d = await db;
    final rows = await d.query(
      'settings',
      where: 'key LIKE ?',
      whereArgs: ['recommendation_%'],
    );
    return {for (final r in rows) r['key'] as String: r['value'] as String};
  }

  /// Gets the purchase budget from settings, defaulting to 500000 (₱5,000).
  Future<int> _getPurchaseBudgetCents() async {
    final d = await db;
    final rows = await d.query(
      'settings',
      where: 'key = ?',
      whereArgs: ['purchase_budget_cents'],
    );
    if (rows.isEmpty) return 500000;
    return int.tryParse(rows.first['value'] as String) ?? 500000;
  }

  // ---------------------------------------------------------------- checkout

  /// [quantities] maps productId -> quantity in base units. Zero quantities
  /// are ignored (the POS leaves an item at 0 when the cashier taps minus).
  /// Passing a [customerId] records the sale as credit (utang).
  /// Everything commits together or not at all.
  Future<void> checkout(Map<int, int> quantities, {int? customerId}) async {
    final wanted = quantities.entries.where((e) => e.value > 0).toList();
    if (wanted.isEmpty) throw const StoreException('Add an item to the cart.');

    final d = await db;
    final stamp = now;

    await d.transaction((t) async {
      Map<String, Object?>? customer;
      if (customerId != null) {
        final rows = await t.query(
          'customers',
          where: 'id = ?',
          whereArgs: [customerId],
        );
        if (rows.isEmpty) throw const StoreException('Customer not found.');
        customer = rows.first;
      }

      var total = 0;
      final lines = <_CartLine>[];
      for (final entry in wanted) {
        final product = await t.query(
          'products',
          where: 'id = ? AND is_active = 1',
          whereArgs: [entry.key],
        );
        final inv = await t.query(
          'inventory',
          where: 'product_id = ?',
          whereArgs: [entry.key],
        );
        if (product.isEmpty || inv.isEmpty) {
          throw const StoreException('A product is unavailable.');
        }

        final available = inv.first['current_stock_quantity'] as int;
        if (available < entry.value) {
          throw StoreException(
            'Not enough stock for ${product.first['name']}.',
          );
        }

        final unitPrice = product.first['selling_price_cents'] as int;
        lines.add(
          _CartLine(
            productId: entry.key,
            quantity: entry.value,
            unitPriceCents: unitPrice,
            balanceAfter: available - entry.value,
            baseUnit: product.first['unit_type'] as String,
          ),
        );
        total += unitPrice * entry.value;
      }

      final receiptBase = 'TT-${DateTime.now().microsecondsSinceEpoch}';
      var receipt = receiptBase;
      var suffix = 1;
      while ((await t.query(
        'sales',
        columns: ['id'],
        where: 'receipt_number = ?',
        whereArgs: [receipt],
        limit: 1,
      )).isNotEmpty) {
        receipt = '$receiptBase-$suffix';
        suffix++;
      }
      final saleId = await t.insert('sales', {
        'receipt_number': receipt,
        'total_amount_cents': total,
        'payment_type': customerId == null ? 'cash' : 'credit',
        'customer_id': customerId,
        'created_at': stamp,
      });

      for (final line in lines) {
        await t.insert('sale_items', {
          'sale_id': saleId,
          'product_id': line.productId,
          'quantity': line.quantity,
          'unit_price_cents': line.unitPriceCents,
          'subtotal_cents': line.unitPriceCents * line.quantity,
          'unit_name': line.baseUnit,
          'conversion_factor': 1,
        });

        await t.rawUpdate(
          'UPDATE inventory '
          'SET current_stock_quantity = current_stock_quantity - ?, '
          'updated_at = ? WHERE product_id = ?',
          [line.quantity, stamp, line.productId],
        );

        await t.insert('stock_movements', {
          'product_id': line.productId,
          'movement_type': 'sale',
          'quantity': -line.quantity,
          'notes': receipt,
          'entered_quantity': line.quantity,
          'entered_unit': line.baseUnit,
          'balance_after': line.balanceAfter,
          'created_at': stamp,
        });

        await _revaluateThresholdInTransaction(t, line.productId, stamp);
      }

      if (customer != null) {
        final balance = (customer['current_credit_cents'] as int) + total;
        await t.update(
          'customers',
          {'current_credit_cents': balance},
          where: 'id = ?',
          whereArgs: [customerId],
        );
        await t.insert('credit_transactions', {
          'customer_id': customerId,
          'sale_id': saleId,
          'transaction_type': 'charge',
          'amount_cents': total,
          'balance_after_cents': balance,
          'notes': receipt,
          'created_at': stamp,
        });
      }
    });
  }
}

class _CartLine {
  const _CartLine({
    required this.productId,
    required this.quantity,
    required this.unitPriceCents,
    required this.balanceAfter,
    required this.baseUnit,
  });

  final int productId;
  final int quantity;
  final int unitPriceCents;
  final int balanceAfter;
  final String baseUnit;
}
