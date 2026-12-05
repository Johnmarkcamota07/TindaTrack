import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tindatrack/core/errors/store_exception.dart';
import 'package:tindatrack/data/database/database_helper.dart';
import 'package:tindatrack/data/store_service.dart';
import 'package:tindatrack/domain/entities/sale_return.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late StoreService storeService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tindatrack-return-');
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
    int reorderLevel = 5,
  }) async {
    final id = await db.insert('products', {
      'name': name,
      'category': 'Test',
      'unit_type': 'piece',
      'selling_price_cents': price,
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
    await db.insert('stock_movements', {
      'product_id': id,
      'movement_type': 'restock',
      'quantity': stock,
      'reference_quantity': stock,
      'created_at': now,
    });
    return id;
  }

  Future<int> saleWithLine(
    Database db, {
    required int productId,
    int? customerId,
    required int quantity,
    required int unitPrice,
  }) async {
    final saleId = await db.insert('sales', {
      'receipt_number': 'TEST-${DateTime.now().microsecondsSinceEpoch}',
      'total_amount_cents': quantity * unitPrice,
      'payment_type': customerId == null ? 'cash' : 'credit',
      'customer_id': customerId,
      'created_at': DateTime.now().toIso8601String(),
    });
    final lineId = await db.insert('sale_items', {
      'sale_id': saleId,
      'product_id': productId,
      'quantity': quantity,
      'unit_price_cents': unitPrice,
      'subtotal_cents': quantity * unitPrice,
    });
    await db.rawUpdate(
      'UPDATE inventory SET current_stock_quantity = current_stock_quantity - ? WHERE product_id = ?',
      [quantity, productId],
    );
    await db.insert('stock_movements', {
      'product_id': productId,
      'movement_type': 'sale',
      'quantity': -quantity,
      'created_at': DateTime.now().toIso8601String(),
    });
    return lineId;
  }

  test(
    'cash partial return restores stock and records the original-price refund',
    () async {
      final db = await dbHelper.database;
      final productId = await product(
        db,
        name: 'Sardines 155g',
        stock: 10,
        price: 3000,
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
        itemsToReturn: [
          ReturnItemInput(saleItemId: lineId, quantityToReturn: 1),
        ],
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
      expect(inventory['current_stock_quantity'], 9);
      final movement = await db.query(
        'stock_movements',
        where: 'product_id = ? AND movement_type = ?',
        whereArgs: [productId, 'return_'],
      );
      expect(movement.single['quantity'], 1);
      final sale = (await db.query(
        'sales',
        where: 'id = ?',
        whereArgs: [saleId],
      )).first;
      expect(sale['status'], 'partially_returned');
    },
  );

  test(
    'over-returning across partial returns is rejected without changing stock',
    () async {
      final db = await dbHelper.database;
      final productId = await product(
        db,
        name: 'Instant Noodles',
        stock: 10,
        price: 1500,
      );
      final lineId = await saleWithLine(
        db,
        productId: productId,
        quantity: 3,
        unitPrice: 1500,
      );
      final saleId =
          (await db.query(
                'sale_items',
                where: 'id = ?',
                whereArgs: [lineId],
              )).first['sale_id']
              as int;

      await storeService.processSaleReturn(
        saleId: saleId,
        itemsToReturn: [
          ReturnItemInput(saleItemId: lineId, quantityToReturn: 2),
        ],
        reason: 'Wrong flavor',
      );
      await expectLater(
        () => storeService.processSaleReturn(
          saleId: saleId,
          itemsToReturn: [
            ReturnItemInput(saleItemId: lineId, quantityToReturn: 2),
          ],
          reason: 'Duplicate attempt',
        ),
        throwsA(isA<StoreException>()),
      );
      final inventory = (await db.query(
        'inventory',
        where: 'product_id = ?',
        whereArgs: [productId],
      )).first;
      expect(inventory['current_stock_quantity'], 9);
    },
  );

  test(
    'credit return reverses outstanding credit before refunding cash',
    () async {
      final db = await dbHelper.database;
      final customerId = await db.insert('customers', {
        'name': 'Juan Dela Cruz',
        'current_credit_cents': 4000,
        'created_at': DateTime.now().toIso8601String(),
      });
      final productId = await product(
        db,
        name: 'Cooking Oil 500ml',
        stock: 5,
        price: 5000,
      );
      final lineId = await saleWithLine(
        db,
        productId: productId,
        customerId: customerId,
        quantity: 2,
        unitPrice: 5000,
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
        itemsToReturn: [
          ReturnItemInput(saleItemId: lineId, quantityToReturn: 2),
        ],
        reason: 'Leaking seal',
      );
      expect(result.totalRefundCentavos, 10000);
      expect(result.creditReversedCentavos, 4000);
      expect(result.cashRefundCentavos, 6000);
      final customer = (await db.query(
        'customers',
        where: 'id = ?',
        whereArgs: [customerId],
      )).first;
      expect(customer['current_credit_cents'], 0);
    },
  );

  test('sale below threshold creates daily notification; restock resolves it', () async {
    final db = await dbHelper.database;
    // Product with stock=5, reorder_level=5 → stock <= reorder level, low stock
    final productId = await product(
      db,
      name: 'Test Product',
      stock: 5,
      price: 1000,
    );

    // Sell 5 units → stock goes to 0, below reorder level
    await saleWithLine(db, productId: productId, quantity: 5, unitPrice: 1000);
    await storeService.revaluateThreshold(productId);

    // Checkout should trigger notification
    final notifications = await db.query(
      'notifications',
      where: 'product_id = ?',
      whereArgs: [productId],
    );
    expect(notifications.length, 1);
    expect(notifications.first['status'], 'active');
    expect(notifications.first['warning_type'], 'out_of_stock');

    // The checkout-triggered notification is unique for this product and day.
    final notifications2 = await db.query(
      'notifications',
      where: 'product_id = ?',
      whereArgs: [productId],
    );
    expect(notifications2.length, 1); // Still only one

    // Restock above reorder level → notification resolved
    await storeService.changeStock(
      productId,
      10,
      restock: true,
      note: 'Restock',
    );
    final inventory = (await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    )).first;
    expect(inventory['current_stock_quantity'], 10);
    final resolvedNotifications = await db.query(
      'notifications',
      where: 'product_id = ? AND status = ?',
      whereArgs: [productId, 'resolved'],
    );
    expect(resolvedNotifications.length, 1);
  });

  test('return restores stock and re-evaluates threshold', () async {
    final db = await dbHelper.database;
    final productId = await product(
      db,
      name: 'Return Test',
      stock: 5,
      price: 1000,
      reorderLevel: 1,
    );

    // Sell 4 units → stock=1, at reorder level (1)
    final lineId = await saleWithLine(
      db,
      productId: productId,
      quantity: 4,
      unitPrice: 1000,
    );
    await storeService.revaluateThreshold(productId);
    final saleId =
        (await db.query(
              'sale_items',
              where: 'id = ?',
              whereArgs: [lineId],
            )).first['sale_id']
            as int;

    // Notification should exist
    var notifications = await db.query(
      'notifications',
      where: 'product_id = ? AND status = ?',
      whereArgs: [productId, 'active'],
    );
    expect(notifications.length, 1);

    // Return 2 units → stock=3, above reorder level
    await storeService.processSaleReturn(
      saleId: saleId,
      itemsToReturn: [ReturnItemInput(saleItemId: lineId, quantityToReturn: 2)],
      reason: 'Test return',
    );

    // Notification should be resolved
    final resolved = await db.query(
      'notifications',
      where: 'product_id = ? AND status = ?',
      whereArgs: [productId, 'resolved'],
    );
    expect(resolved.length, 1);
    final inventory = (await db.query(
      'inventory',
      where: 'product_id = ?',
      whereArgs: [productId],
    )).first;
    expect(inventory['current_stock_quantity'], 3);
  });

  test(
    'activeNotifications returns only active notifications with product name',
    () async {
      final db = await dbHelper.database;
      final productId = await product(
        db,
        name: 'Notification Test',
        stock: 5,
        price: 1000,
      );

      // Trigger notification
      await saleWithLine(
        db,
        productId: productId,
        quantity: 5,
        unitPrice: 1000,
      );

      final active = await storeService.activeNotifications();
      expect(active.length, 1);
      expect(active.first['product_name'], 'Notification Test');
      expect(active.first['status'], 'active');
    },
  );
}
