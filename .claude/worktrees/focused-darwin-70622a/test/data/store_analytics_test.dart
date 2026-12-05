import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tindatrack/data/database/database_helper.dart';
import 'package:tindatrack/data/store_analytics.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late DatabaseHelper helper;
  late StoreAnalyticsService analytics;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tindatrack-analytics-');
    helper = DatabaseHelper.atPath(p.join(directory.path, 'analytics.db'));
    analytics = StoreAnalyticsService(helper);
  });

  tearDown(() async {
    await helper.close();
    await directory.delete(recursive: true);
  });

  Future<int> addProduct(Database db, {required String name, int stock = 10}) =>
      db
          .insert('products', {
            'name': name,
            'category': 'Test',
            'unit_type': 'piece',
            'selling_price_cents': 1000,
            'cost_price_cents': 500,
            'created_at': DateTime.now().toIso8601String(),
          })
          .then((id) async {
            await db.insert('inventory', {
              'product_id': id,
              'current_stock_quantity': stock,
              'last_restock_quantity': stock,
              'reorder_level': 3,
              'updated_at': DateTime.now().toIso8601String(),
            });
            return id;
          });

  Future<int> addSale(
    Database db, {
    required int productId,
    required DateTime date,
    required int quantity,
    required int amountCents,
  }) async {
    final saleId = await db.insert('sales', {
      'receipt_number': 'ANALYTICS-${date.microsecondsSinceEpoch}-$quantity',
      'total_amount_cents': amountCents,
      'payment_type': 'cash',
      'created_at': date.toIso8601String(),
    });
    await db.insert('sale_items', {
      'sale_id': saleId,
      'product_id': productId,
      'quantity': quantity,
      'unit_price_cents': amountCents ~/ quantity,
      'subtotal_cents': amountCents,
    });
    return saleId;
  }

  test(
    'builds selected daily window and net product/revenue forecast',
    () async {
      final db = await helper.database;
      final productId = await addProduct(db, name: 'Rice');
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final todaySale = await addSale(
        db,
        productId: productId,
        date: today.add(const Duration(hours: 10)),
        quantity: 5,
        amountCents: 5000,
      );
      await addSale(
        db,
        productId: productId,
        date: today
            .subtract(const Duration(days: 2))
            .add(const Duration(hours: 9)),
        quantity: 2,
        amountCents: 2000,
      );
      await addSale(
        db,
        productId: productId,
        date: today
            .subtract(const Duration(days: 10))
            .add(const Duration(hours: 9)),
        quantity: 4,
        amountCents: 4000,
      );
      await addSale(
        db,
        productId: productId,
        date: today.subtract(const Duration(days: 40)),
        quantity: 7,
        amountCents: 7000,
      );
      final saleItem = (await db.query(
        'sale_items',
        where: 'sale_id = ?',
        whereArgs: [todaySale],
      )).single;
      final returnId = await db.insert('sale_returns', {
        'sale_id': todaySale,
        'reason': 'Test return',
        'total_refund_centavos': 1000,
        'created_at': today.add(const Duration(hours: 11)).toIso8601String(),
      });
      await db.insert('sale_return_items', {
        'return_id': returnId,
        'sale_item_id': saleItem['id'],
        'product_id': productId,
        'quantity': 1,
        'base_quantity': 1,
        'unit_price_centavos': 1000,
        'subtotal_centavos': 1000,
      });

      final snapshot = await analytics.load(periodDays: 7);

      expect(snapshot.actualSales, hasLength(7));
      expect(snapshot.actualSales.last.day, today);
      expect(snapshot.actualRevenueCents, 6000);
      expect(snapshot.forecastSales, hasLength(7));
      expect(snapshot.forecastRevenueCents, 5200);
      expect(
        snapshot.forecastSales.fold<int>(
          0,
          (total, day) => total + day.amountCents,
        ),
        snapshot.forecastRevenueCents,
      );
      expect(snapshot.products, hasLength(1));
      expect(snapshot.products.single.actualUnits, 6);
      expect(snapshot.products.single.projectedUnits, 5);
      expect(snapshot.products.single.hasLimitedHistory, isTrue);
    },
  );

  test('accepts only supported analysis periods', () async {
    await expectLater(analytics.load(periodDays: 10), throwsArgumentError);
  });
}
