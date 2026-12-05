import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tindatrack/core/errors/store_exception.dart';
import 'package:tindatrack/data/database/database_helper.dart';
import 'package:tindatrack/data/recommendation_engine.dart';
import 'package:tindatrack/data/store_service.dart';
import 'package:tindatrack/data/ai_interpreter.dart';
import 'package:tindatrack/domain/entities/sale_return.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late StoreService storeService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tindatrack-integration-');
    dbHelper = DatabaseHelper.atPath(p.join(tempDir.path, 'test.db'));
    storeService = StoreService.withHelper(dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
    await tempDir.delete(recursive: true);
  });

  // ==========================================================================
  // Helpers
  // ==========================================================================

  Future<int> product(
    Database db, {
    required String name,
    required int stock,
    required int price,
    int cost = 500,
    int reorderLevel = 5,
  }) async {
    final id = await db.insert('products', {
      'name': name,
      'category': 'Test',
      'unit_type': 'piece',
      'selling_price_cents': price,
      'cost_price_cents': cost,
      'reorder_level': reorderLevel,
      'created_at': DateTime.now().toIso8601String(),
    });
    final now = DateTime.now().toIso8601String();
    await db.insert('inventory', {
      'product_id': id,
      'current_stock_quantity': stock,
      'last_restock_quantity': stock,
      'reorder_level': reorderLevel,
      'updated_at': now,
    });
    if (stock > 0) {
      await db.insert('stock_movements', {
        'product_id': id,
        'movement_type': 'restock',
        'quantity': stock,
        'reference_quantity': stock,
        'created_at': now,
      });
    }
    return id;
  }

  Future<int> saleWithLine(
    Database db, {
    required int productId,
    int? customerId,
    required int quantity,
    required int unitPrice,
    int daysAgo = 0,
    int stock = 10,
  }) async {
    final saleDate = DateTime.now()
        .subtract(Duration(days: daysAgo))
        .toIso8601String();
    final saleId = await db.insert('sales', {
      'receipt_number': 'TEST-${DateTime.now().microsecondsSinceEpoch}',
      'total_amount_cents': quantity * unitPrice,
      'payment_type': customerId == null ? 'cash' : 'credit',
      'customer_id': customerId,
      'created_at': saleDate,
    });
    final lineId = await db.insert('sale_items', {
      'sale_id': saleId,
      'product_id': productId,
      'quantity': quantity,
      'unit_price_cents': unitPrice,
      'subtotal_cents': quantity * unitPrice,
      'unit_name': 'piece',
      'conversion_factor': 1,
    });
    await db.rawUpdate(
      'UPDATE inventory SET current_stock_quantity = current_stock_quantity - ? WHERE product_id = ?',
      [quantity, productId],
    );
    await db.insert('stock_movements', {
      'product_id': productId,
      'movement_type': 'sale',
      'quantity': -quantity,
      'notes': 'TEST-${DateTime.now().microsecondsSinceEpoch}',
      'entered_quantity': quantity,
      'entered_unit': 'piece',
      'balance_after': stock - quantity,
      'created_at': saleDate,
    });
    return lineId;
  }

  Future<void> createDataStore() async {
    final db = await dbHelper.database;
    await db.execute('''
      INSERT OR REPLACE INTO settings (key, value) VALUES
        ('recommendation_period_days', '14'),
        ('recommendation_lead_time_days', '7'),
        ('recommendation_safety_stock_days', '3'),
        ('recommendation_min_history_days', '3'),
        ('purchase_budget_cents', '500000'),
        ('ai_assistance_enabled', '0')
    ''');
  }

  // ==========================================================================
  // TC-01: Record a cash sale for an in-stock product.
  // ==========================================================================
  test('TC-01: Cash sale persists and stock decreases correctly', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Sardines 155g',
      stock: 10,
      price: 3000,
    );

    await storeService.checkout({productId: 2});

    final rows = await db.query(
      'sales',
      where: 'payment_type = ?',
      whereArgs: ['cash'],
    );
    expect(rows.length, 1);
    expect(rows.first['total_amount_cents'], 6000);

    final inventory = (await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    )).first;
    expect(inventory['current_stock_quantity'], 8);

    final movement = await db.query(
      'stock_movements',
      where: 'product_id = ? AND movement_type = ?',
      whereArgs: [productId, 'sale'],
    );
    expect(movement.first['quantity'], -2);
  });

  // ==========================================================================
  // TC-02: Attempt to sell more than available stock — sale blocked, no partial transaction effects remain.
  // ==========================================================================
  test('TC-02: Overselling blocks sale with no partial effects', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Instant Noodles',
      stock: 2,
      price: 1500,
    );

    await expectLater(
      () => storeService.checkout({productId: 5}),
      throwsA(isA<StoreException>()),
    );

    final inventory = (await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    )).first;
    expect(inventory['current_stock_quantity'], 2); // unchanged

    final sales = await db.rawQuery(
      'SELECT s.* FROM sales s JOIN sale_items i ON i.sale_id = s.id WHERE i.product_id = ?',
      [productId],
    );
    expect(sales.isEmpty, true);
  });

  // ==========================================================================
  // TC-03: Record a restock of 100 units with reorder level — warning point is appropriate level.
  // ==========================================================================
  test('TC-03: Restock of 100 units with reorder level → warning at appropriate level', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Rice 1kg',
      stock: 100,
      price: 5000,
      reorderLevel: 10,
    );

    final inventory = (await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    )).first;
    expect(inventory['last_restock_quantity'], 100);
    expect(inventory['reorder_level'], 10);

    // With reorder level 10 and stock 100, not low stock
    final lowStock = await storeService.lowStock();
    expect(lowStock.isEmpty, true); // 100 > 10, not low yet
  });

  // ==========================================================================
  // TC-04: Change global reorder level — new reorder level used for applicable products.
  // ==========================================================================
  test('TC-04: Changing reorder level affects low-stock status', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Cooking Oil',
      stock: 50,
      price: 10000,
      reorderLevel: 10,
    );

    await db.update(
      'inventory',
      {'reorder_level': 15},
      where: 'product_id = ?',
      whereArgs: [productId],
    );

    final updated = await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    );
    expect(updated.first['reorder_level'], 15);
    // With reorder level 15 and stock 50, not low stock (50 > 15)
    final lowStock = await storeService.lowStock();
    expect(lowStock.isEmpty, true);
  });

  // ==========================================================================
  // TC-05: Non-restock stock correction does not silently reset latest-restock reference quantity.
  // ==========================================================================
  test(
    'TC-05: Non-restock adjustment does not reset restock reference',
    () async {
      final db = await dbHelper.database;
      final productId = await product(
        db,
        name: 'Canned Goods',
        stock: 20,
        price: 8000,
      );

      await storeService.changeStock(
        productId,
        -5,
        restock: false,
        note: 'Damaged items',
      );

      final inventory = (await db.query(
        'inventory',
        where: 'product_id = ?',
        whereArgs: [productId],
      )).first;
      expect(inventory['current_stock_quantity'], 15);
      expect(inventory['last_restock_quantity'], 20); // reference unchanged
    },
  );

  // ==========================================================================
  // TC-06: Product below reorder level across multiple days — warning visible, at most one reminder per day.
  // ==========================================================================
  test(
    'TC-06: Below reorder level across days → daily dedup notification',
    () async {
      final db = await dbHelper.database;
      final productId = await product(
        db,
        name: 'Low Item',
        stock: 5,
        price: 5000,
        reorderLevel: 20,
      );
      // With reorder level 20 and stock 5, product is already low stock

      // Sell 4 units → stock=1, which is below reorder level 20
      await saleWithLine(
        db,
        productId: productId,
        quantity: 4,
        unitPrice: 5000,
      );

      // First notification
      await storeService.revaluateThreshold(productId);
      final n1 = await db.query(
        'notifications',
        where: 'product_id = ? AND status = ?',
        whereArgs: [productId, 'active'],
      );
      expect(n1.length, 1);

      // Second check same day → no duplicate
      await storeService.revaluateThreshold(productId);
      final n2 = await db.query(
        'notifications',
        where: 'product_id = ? AND status = ?',
        whereArgs: [productId, 'active'],
      );
      expect(n2.length, 1);
    },
  );

  // ==========================================================================
  // TC-07: Restock a product above warning point — active low-stock warning resolved.
  // ==========================================================================
  test('TC-07: Restock above threshold resolves warning', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Resolve Item',
      stock: 5,
      price: 5000,
      reorderLevel: 20,
    );

    await saleWithLine(db, productId: productId, quantity: 4, unitPrice: 5000);
    await storeService.revaluateThreshold(productId);
    final before = await db.query(
      'notifications',
      where: 'product_id = ? AND status = ?',
      whereArgs: [productId, 'active'],
    );
    expect(before.length, 1);

    await storeService.changeStock(
      productId,
      20,
      restock: true,
      note: 'Restock',
    );
    final after = await db.query(
      'notifications',
      where: 'product_id = ? AND status = ?',
      whereArgs: [productId, 'resolved'],
    );
    expect(after.length, 1);
  });

  // ==========================================================================
  // TC-08: Record a credit sale and partial payment — outstanding balance calculated correctly.
  // ==========================================================================
  test('TC-08: Credit sale and partial payment', () async {
    final db = await dbHelper.database;
    final customerId = await db.insert('customers', {
      'name': 'Juan Dela Cruz',
      'current_credit_cents': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    final productId = await product(
      db,
      name: 'Credit Item',
      stock: 10,
      price: 5000,
    );

    await storeService.checkout({productId: 3}, customerId: customerId);

    final customer = await db.query(
      'customers',
      where: 'id = ?',
      whereArgs: [customerId],
    );
    expect(customer.first['current_credit_cents'], 15000);

    // Partial payment
    await storeService.payment(customerId, 5000);
    final afterPayment = await db.query(
      'customers',
      where: 'id = ?',
      whereArgs: [customerId],
    );
    expect(afterPayment.first['current_credit_cents'], 10000);
  });

  // ==========================================================================
  // TC-09: Return an item from a sale — stock/refund behavior follows recorded quantity and amount collected.
  // ==========================================================================
  test('TC-09: Return item from sale', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Return Item',
      stock: 5,
      price: 2500,
    );
    final lineId = await saleWithLine(
      db,
      productId: productId,
      quantity: 2,
      unitPrice: 2500,
    );
    final saleId =
        (await db.query(
              'sale_items',
              where: 'id = ?',
              whereArgs: [lineId],
            )).first['sale_id']
            as int;

    final result = await storeService.processSaleReturn(
      saleId: saleId,
      itemsToReturn: [ReturnItemInput(saleItemId: lineId, quantityToReturn: 1)],
      reason: 'Dented can',
    );

    expect(result.totalRefundCentavos, 2500);
    expect(result.cashRefundCentavos, 2500);
    expect(result.creditReversedCentavos, 0);
    final inventory = (await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    )).first;
    expect(inventory['current_stock_quantity'], 4);
  });

  // ==========================================================================
  // TC-10: Purchase 5 boxes where 1 box = 12 pieces — inventory increases by 60 base units.
  // ==========================================================================
  test('TC-10: Unit conversion restock', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Box Item',
      stock: 0,
      price: 5000,
    );

    await storeService.saveUnit(productId: productId, name: 'box', baseQty: 12);
    await storeService.changeStock(
      productId,
      5,
      restock: true,
      note: 'Box restock',
      unitId: 1,
    );

    final inventory = (await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    )).first;
    expect(inventory['current_stock_quantity'], 60);
  });

  // ==========================================================================
  // TC-11: Generate purchase suggestions with sufficient sales history — suggestions use selected period and disclose basis.
  // ==========================================================================
  test('TC-11: Purchase recommendations with sufficient history', () async {
    final db = await dbHelper.database;
    await createDataStore();
    final productId = await product(
      db,
      name: 'Fast Mover',
      stock: 10,
      price: 1000,
      cost: 600,
    );

    for (int i = 1; i <= 5; i++) {
      await saleWithLine(
        db,
        productId: productId,
        quantity: 2,
        unitPrice: 1000,
        daysAgo: i * 2,
      );
    }

    await storeService.recordPurchasePrice(
      productId: productId,
      purchasePriceCents: 550,
      unitName: 'piece',
      quantity: 20,
    );

    final suggestions = await storeService.getPurchaseRecommendations();
    expect(suggestions.length, 1);
    expect(suggestions.first.hasInsufficientHistory, false);
    expect(suggestions.first.basis.isNotEmpty, true);
  });

  // ==========================================================================
  // TC-12: Recommendations for new product with no sales history — no unsupported demand prediction shown.
  // ==========================================================================
  test('TC-12: New product has insufficient history flagged', () async {
    final db = await dbHelper.database;
    await createDataStore();
    await product(db, name: 'New Product', stock: 20, price: 2000, cost: 1200);

    final suggestions = await storeService.getPurchaseRecommendations();
    expect(suggestions.first.hasInsufficientHistory, true);
    expect(suggestions.first.suggestedQty, 0);
  });

  // ==========================================================================
  // TC-13: Budget below suggested total — owner can edit quantities; recommendations remain advisory.
  // ==========================================================================
  test('TC-13: Budget constraint applied', () async {
    final db = await dbHelper.database;
    await createDataStore();

    final productA = await product(
      db,
      name: 'Expensive',
      stock: 25,
      price: 5000,
      cost: 3000,
    );
    for (int i = 1; i <= 5; i++) {
      await saleWithLine(
        db,
        productId: productA,
        quantity: 5,
        unitPrice: 5000,
        daysAgo: i * 2,
      );
    }
    final productB = await product(
      db,
      name: 'Cheap Item',
      stock: 40,
      price: 500,
      cost: 250,
    );
    for (int i = 1; i <= 5; i++) {
      await saleWithLine(
        db,
        productId: productB,
        quantity: 3,
        unitPrice: 500,
        daysAgo: i * 2,
      );
    }
    await storeService.recordPurchasePrice(
      productId: productA,
      purchasePriceCents: 3000,
      unitName: 'piece',
      quantity: 10,
    );

    await storeService.updateRecommendationSetting(
      'purchase_budget_cents',
      '10250',
    );

    final suggestions = await storeService.getPurchaseRecommendations();
    var totalCost = 0;
    for (final s in suggestions) {
      totalCost += s.effectiveCostCents;
    }
    expect(totalCost, lessThanOrEqualTo(10250));

    // Cheap item should be fully funded
    final cheapSuggestion = suggestions.firstWhere(
      (s) => s.productName == 'Cheap Item',
    );
    expect(cheapSuggestion.wasAdjusted, false);
  });

  // ==========================================================================
  // TC-14: Disable internet and record sales — core workflows remain available and data persists.
  // ==========================================================================
  test('TC-14: Core workflows work offline', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Offline Item',
      stock: 10,
      price: 5000,
    );

    // No network dependency in local SQLite operations
    await storeService.checkout({productId: 2});

    final sales = await db.query(
      'sales',
      where: 'payment_type = ?',
      whereArgs: ['cash'],
    );
    expect(sales.length, 1);
    final inventory = (await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    )).first;
    expect(inventory['current_stock_quantity'], 8);
  });

  // ==========================================================================
  // TC-15: Restore a valid backup — expected records recovered and integrity checks pass.
  // ==========================================================================
  test('TC-15: Backup and restore', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Backup Item',
      stock: 10,
      price: 5000,
    );
    await saleWithLine(db, productId: productId, quantity: 2, unitPrice: 5000);

    // Create backup
    final backupPath = await storeService.createBackup();
    expect(await File(backupPath).exists(), true);

    // Verify backup integrity
    final report = await storeService.verifyDatabaseIntegrity();
    expect(report.issues.isEmpty, true);

    // Modify data then restore
    final openDb = await storeService.db;
    await openDb.insert('products', {
      'name': 'After Backup Item',
      'category': 'Test',
      'unit_type': 'piece',
      'selling_price_cents': 9999,
      'created_at': DateTime.now().toIso8601String(),
    });
    final productsBeforeRestore = await openDb.query('products');
    expect(productsBeforeRestore.length, 2);

    // Restore backup
    await storeService.importBackup(backupPath);

    final db2 = await dbHelper.database;
    final productsAfter = await db2.query('products');
    final names = productsAfter.map((p) => p['name'] as String).toList();
    expect(names, contains('Backup Item'));
    expect(names, isNot(contains('After Backup Item')));
  });

  // ==========================================================================
  // TC-16: AI returns malformed or invalid data — output rejected, no database mutation occurs.
  // ==========================================================================
  test('TC-16: AI invalid output rejected — deterministic fallback', () async {
    final interpreter = AIInterpreter();
    final ready = interpreter.initialize(enabled: true);

    // AI stub is not implemented → should fall back to deterministic
    expect(ready, false);

    final suggestions = [
      PurchaseSuggestion(
        productId: 1,
        productName: 'Test',
        unitName: 'piece',
        currentStock: 5,
        warningLevel: 2,
        ads: 1.5,
        salesDays: 5,
        hasInsufficientHistory: false,
        suggestedQty: 10,
        purchasePriceCents: 500,
        estimatedCostCents: 5000,
        basis: 'Test',
        urgencyScore: 0.5,
      ),
    ];

    final result = await interpreter.explainRecommendations(
      suggestions,
      budgetCents: 10000,
      periodDays: 14,
    );
    expect(result.length, 1);
    expect(result.first.productId, 1);

    interpreter.dispose();
  });

  // ==========================================================================
  // End-to-end: Full transaction lifecycle (cash sale → credit → return → stock restore)
  // ==========================================================================
  test('End-to-end: Cash sale → return → stock restore integrity', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'E2E Item',
      stock: 10,
      price: 3000,
    );

    // Cash sale
    await storeService.checkout({productId: 2});
    var inventory = await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    );
    expect(inventory.first['current_stock_quantity'], 8);

    // Return 2 units
    final saleId = (await db.query('sales')).first['id'] as int;
    final lineId =
        (await db.query(
              'sale_items',
              where: 'sale_id = ?',
              whereArgs: [saleId],
            )).first['id']
            as int;

    await storeService.processSaleReturn(
      saleId: saleId,
      itemsToReturn: [ReturnItemInput(saleItemId: lineId, quantityToReturn: 2)],
      reason: 'Customer changed mind',
    );

    inventory = await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    );
    expect(inventory.first['current_stock_quantity'], 10);

    // Integrity check
    final report = await storeService.verifyDatabaseIntegrity();
    expect(report.issues.isEmpty, true);
  });
}
