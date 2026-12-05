import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tindatrack/data/database/database_helper.dart';
import 'package:tindatrack/data/store_service.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late StoreService storeService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tindatrack-rec-');
    dbHelper = DatabaseHelper.atPath(p.join(tempDir.path, 'test.db'));
    storeService = StoreService.withHelper(dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
    await tempDir.delete(recursive: true);
  });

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

  Future<void> recordSale(
    Database db, {
    required int productId,
    required int quantity,
    required int unitPrice,
    int daysAgo = 0,
  }) async {
    final saleDate = DateTime.now().subtract(Duration(days: daysAgo));
    final saleId = await db.insert('sales', {
      'receipt_number': 'TEST-${DateTime.now().microsecondsSinceEpoch}',
      'total_amount_cents': quantity * unitPrice,
      'payment_type': 'cash',
      'created_at': saleDate.toIso8601String(),
    });
    await db.insert('sale_items', {
      'sale_id': saleId,
      'product_id': productId,
      'quantity': quantity,
      'unit_price_cents': unitPrice,
      'subtotal_cents': quantity * unitPrice,
    });
    // This fixture exercises recommendation arithmetic, not checkout stock
    // enforcement. Keep the test's owner-entered current stock unchanged.
  }

  test(
    'recommendation engine generates suggestions with sufficient history',
    () async {
      final db = await dbHelper.database;
      final productId = await product(
        db,
        name: 'Fast Seller',
        stock: 5,
        price: 1000,
        cost: 600,
      );

      // Record sales: 10 units over 5 days in 14-day period → ADS = 2.0
      for (int i = 1; i <= 5; i++) {
        await recordSale(
          db,
          productId: productId,
          quantity: 2,
          unitPrice: 1000,
          daysAgo: i * 2,
        );
      }

      // Record purchase price
      await storeService.recordPurchasePrice(
        productId: productId,
        purchasePriceCents: 550,
        unitName: 'piece',
        quantity: 20,
      );

      final suggestions = await storeService.getPurchaseRecommendations();
      expect(suggestions.length, 1);

      final s = suggestions.first;
      expect(s.productName, 'Fast Seller');
      expect(s.currentStock, 5);
      expect(s.ads, closeTo(2.0, 0.1));
      expect(s.salesDays, 5);
      expect(s.hasInsufficientHistory, false);
      // leadTime=7 + safetyStock=3 = 10 days * ADS 2.0 = 20 demand - 5 stock = 15 suggested
      expect(s.suggestedQty, 15);
      expect(s.purchasePriceCents, 550);
      expect(s.estimatedCostCents, 15 * 550);
    },
  );

  test('recommendation engine flags insufficient history', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'New Product',
      stock: 20,
      price: 2000,
      cost: 1200,
    );

    // Only 1 sale day (less than minHistoryDays=3)
    await recordSale(
      db,
      productId: productId,
      quantity: 1,
      unitPrice: 2000,
      daysAgo: 1,
    );

    await storeService.recordPurchasePrice(
      productId: productId,
      purchasePriceCents: 1100,
      unitName: 'piece',
      quantity: 10,
    );

    final suggestions = await storeService.getPurchaseRecommendations();
    expect(suggestions.length, 1);

    final s = suggestions.first;
    expect(s.hasInsufficientHistory, true);
    expect(s.salesDays, 1);
    expect(s.basis, contains('Insufficient sales history'));
  });

  test('recommendation engine respects budget constraint', () async {
    final db = await dbHelper.database;

    // Product A: high demand, expensive
    final productA = await product(
      db,
      name: 'Expensive Item',
      stock: 25,
      price: 5000,
      cost: 3000,
    );
    for (int i = 1; i <= 5; i++) {
      await recordSale(
        db,
        productId: productA,
        quantity: 5,
        unitPrice: 5000,
        daysAgo: i * 2,
      );
    }
    await storeService.recordPurchasePrice(
      productId: productA,
      purchasePriceCents: 3000,
      unitName: 'piece',
      quantity: 10,
    );

    // Product B: lower demand, cheap
    final productB = await product(
      db,
      name: 'Cheap Item',
      stock: 0,
      price: 500,
      cost: 250,
    );
    for (int i = 1; i <= 5; i++) {
      await recordSale(
        db,
        productId: productB,
        quantity: 3,
        unitPrice: 500,
        daysAgo: i * 2,
      );
    }
    await storeService.recordPurchasePrice(
      productId: productB,
      purchasePriceCents: 250,
      unitName: 'piece',
      quantity: 10,
    );

    // Set budget to ₱1,000 (100,000 centavos)
    await storeService.updateRecommendationSetting(
      'purchase_budget_cents',
      '100000',
    );

    final suggestions = await storeService.getPurchaseRecommendations();

    // Product A needs ~ (5*14 - 25) = 45 units * 3000 = 135,000 > budget.
    // Product B needs ~ (3*14 - 0) = 42 units * 250 = 10,500
    // The lower urgency of A lets the budget fully fund B first.
    var totalCost = 0;
    for (final s in suggestions) {
      totalCost += s.effectiveCostCents;
    }
    expect(totalCost, lessThanOrEqualTo(100000));

    // Cheap item should be fully funded
    final cheapSuggestion = suggestions.firstWhere(
      (s) => s.productName == 'Cheap Item',
    );
    expect(cheapSuggestion.wasAdjusted, false);
  });

  test('getSlowMovers returns products with low sales', () async {
    final db = await dbHelper.database;

    // Fast mover
    final fastId = await product(db, name: 'Fast', stock: 10, price: 1000);
    for (int i = 1; i <= 5; i++) {
      await recordSale(
        db,
        productId: fastId,
        quantity: 5,
        unitPrice: 1000,
        daysAgo: i,
      );
    }

    // Slow mover
    final slowId = await product(db, name: 'Slow', stock: 50, price: 1000);
    await recordSale(
      db,
      productId: slowId,
      quantity: 1,
      unitPrice: 1000,
      daysAgo: 2,
    );

    // No sales
    await product(db, name: 'Dead', stock: 30, price: 1000);

    final slowMovers = await storeService.getSlowMovers(days: 30);
    expect(slowMovers.length, greaterThanOrEqualTo(2));
    final names = slowMovers.map((s) => s.productName).toList();
    expect(names, contains('Slow'));
    expect(names, contains('Dead'));
    expect(names, isNot(contains('Fast')));
  });

  test('getBestSellers returns products with highest ADS', () async {
    final db = await dbHelper.database;

    final id1 = await product(db, name: 'Best Seller', stock: 10, price: 1000);
    for (int i = 1; i <= 10; i++) {
      await recordSale(
        db,
        productId: id1,
        quantity: 10,
        unitPrice: 1000,
        daysAgo: i,
      );
    }

    final id2 = await product(
      db,
      name: 'Medium Seller',
      stock: 10,
      price: 1000,
    );
    for (int i = 1; i <= 5; i++) {
      await recordSale(
        db,
        productId: id2,
        quantity: 3,
        unitPrice: 1000,
        daysAgo: i * 2,
      );
    }

    final id3 = await product(db, name: 'Low Seller', stock: 10, price: 1000);
    await recordSale(
      db,
      productId: id3,
      quantity: 1,
      unitPrice: 1000,
      daysAgo: 1,
    );
    await recordSale(
      db,
      productId: id3,
      quantity: 1,
      unitPrice: 1000,
      daysAgo: 2,
    );
    await recordSale(
      db,
      productId: id3,
      quantity: 1,
      unitPrice: 1000,
      daysAgo: 2,
    );

    final bestSellers = await storeService.getBestSellers(days: 30, limit: 3);
    expect(bestSellers.length, 3);
    expect(bestSellers[0].productName, 'Best Seller');
    expect(bestSellers[1].productName, 'Medium Seller');
    expect(bestSellers[2].productName, 'Low Seller');
    expect(bestSellers[0].ads > bestSellers[1].ads, true);
    expect(bestSellers[1].ads > bestSellers[2].ads, true);
  });

  test('getBestSellers includes products with sales on only 1 day', () async {
    final db = await dbHelper.database;

    // Product with sales only on 1 day (today)
    final id1 = await product(db, name: 'Today Seller', stock: 10, price: 1000);
    await recordSale(
      db,
      productId: id1,
      quantity: 20,
      unitPrice: 1000,
      daysAgo: 0,
    );

    // Product with sales on 2 days
    final id2 = await product(db, name: 'Two Day Seller', stock: 10, price: 1000);
    await recordSale(
      db,
      productId: id2,
      quantity: 5,
      unitPrice: 1000,
      daysAgo: 1,
    );
    await recordSale(
      db,
      productId: id2,
      quantity: 5,
      unitPrice: 1000,
      daysAgo: 2,
    );

    final bestSellers = await storeService.getBestSellers(days: 7, limit: 2);

    // Both should appear, ordered by ADS (Today Seller = 20/1 = 20, Two Day Seller = 10/2 = 5)
    expect(bestSellers.length, 2);
    expect(bestSellers[0].productName, 'Today Seller');
    expect(bestSellers[1].productName, 'Two Day Seller');
    expect(bestSellers[0].ads, 20.0);
    expect(bestSellers[1].ads, 5.0);
  });

  test('getInventoryValuation computes cost and retail values', () async {
    final db = await dbHelper.database;

    await product(db, name: 'Item A', stock: 10, price: 2000, cost: 1200);
    await product(db, name: 'Item B', stock: 5, price: 1000, cost: 600);

    final valuation = await storeService.getInventoryValuation();
    expect(valuation.itemCount, 2);
    expect(valuation.totalCostValueCents, 10 * 1200 + 5 * 600); // 15000
    expect(valuation.totalRetailValueCents, 10 * 2000 + 5 * 1000); // 25000

    final items = valuation.items;
    expect(
      items.any((i) => i.productName == 'Item A' && i.costValueCents == 12000),
      true,
    );
    expect(
      items.any((i) => i.productName == 'Item B' && i.retailValueCents == 5000),
      true,
    );
  });

  test('getProductSalesHistory returns daily breakdown', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'History Test',
      stock: 20,
      price: 1000,
    );

    await recordSale(
      db,
      productId: productId,
      quantity: 3,
      unitPrice: 1000,
      daysAgo: 2,
    );
    await recordSale(
      db,
      productId: productId,
      quantity: 2,
      unitPrice: 1000,
      daysAgo: 1,
    );

    final history = await storeService.getProductSalesHistory(
      productId,
      days: 7,
    );
    expect(history.length, 2);
    expect(history[0].quantity, 3); // 2 days ago
    expect(history[1].quantity, 2); // 1 day ago
    expect(history[0].revenueCents, 3000);
    expect(history[1].revenueCents, 2000);
  });
}
