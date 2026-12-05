import 'dart:io' as io;
import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../core/errors/store_exception.dart';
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
import 'store_service_products.dart';
import 'store_service_inventory.dart';
import 'store_service_customers.dart';
import 'store_service_checkout.dart';

/// Single entry point the UI uses for all database work.
/// Every multi-step write runs inside one SQLite transaction.
class StoreService
    with
        StoreServiceReturns,
        StoreServiceProducts,
        StoreServiceInventory,
        StoreServiceCustomers,
        StoreServiceCheckout {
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

  @override
  Future<Database> get db => _helper.database;
  Future<Database> get databaseAccess => _helper.database;
  @override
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
    DatabaseExecutor t,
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
    DatabaseExecutor t,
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
  @override
  Future<void> revaluateThreshold(int productId) async {
    final d = await db;
    await d.transaction((t) async {
      await revaluateThresholdInTransaction(t, productId, now);
    });
  }

  @override
  Future<void> revaluateThresholdInTransaction(
    DatabaseExecutor t,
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
        await revaluateThresholdInTransaction(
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

}
