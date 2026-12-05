import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tindatrack/data/database/database_helper.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test(
    'v2 upgrade keeps owner thresholds and existing store records',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'tindatrack-migration-',
      );
      final path = p.join(directory.path, 'legacy.db');
      Database? legacy;
      final upgradedHelper = DatabaseHelper.atPath(path);
      try {
        legacy = await databaseFactory.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 2,
            onCreate: (db, _) async {
              for (final sql in DatabaseHelper.schemaV2) {
                await db.execute(sql);
              }
            },
          ),
        );
        final stamp = DateTime(2026, 1, 2).toIso8601String();
        final productId = await legacy.insert('products', {
          'name': 'Rice',
          'category': 'Staples',
          'created_at': stamp,
        });
        await legacy.insert('inventory', {
          'product_id': productId,
          'current_stock_quantity': 3,
          'last_restock_quantity': 20,
          'reorder_level': 12,
          'updated_at': stamp,
        });
        final customerId = await legacy.insert('customers', {
          'name': 'A customer',
          'created_at': stamp,
        });
        final saleId = await legacy.insert('sales', {
          'receipt_number': 'LEGACY-1',
          'total_amount_cents': 2500,
          'payment_type': 'credit',
          'customer_id': customerId,
          'created_at': stamp,
        });
        await legacy.insert('credit_transactions', {
          'customer_id': customerId,
          'sale_id': saleId,
          'transaction_type': 'charge',
          'amount_cents': 2500,
          'balance_after_cents': 2500,
          'created_at': stamp,
        });
        await legacy.close();
        legacy = null;

        final upgraded = await upgradedHelper.database;
        final product = (await upgraded.query(
          'products',
          where: 'id = ?',
          whereArgs: [productId],
        )).single;
        final inventory = (await upgraded.query(
          'inventory',
          where: 'product_id = ?',
          whereArgs: [productId],
        )).single;
        expect(product['reorder_level'], 12);
        expect(inventory['reorder_level'], 12);
        expect(inventory['current_stock_quantity'], 3);
        expect(
          await upgraded.query('sales', where: 'id = ?', whereArgs: [saleId]),
          hasLength(1),
        );
        expect(
          await upgraded.query(
            'credit_transactions',
            where: 'sale_id = ?',
            whereArgs: [saleId],
          ),
          hasLength(1),
        );
      } finally {
        await legacy?.close();
        await upgradedHelper.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'v10 upgrade adds report indexes without changing stored sales',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'tindatrack-v10-',
      );
      final path = p.join(directory.path, 'legacy-v10.db');
      Database? legacy;
      final upgradedHelper = DatabaseHelper.atPath(path);
      try {
        legacy = await databaseFactory.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 10,
            onCreate: (db, _) async {
              for (final sql in DatabaseHelper.schemaV2) {
                await db.execute(sql);
              }
              for (final migration in [
                DatabaseHelper.migrationV3,
                DatabaseHelper.migrationV4,
                DatabaseHelper.migrationV5,
                DatabaseHelper.migrationV6,
              ]) {
                for (final sql in migration) {
                  await db.execute(sql);
                }
              }
              final productColumns = await db.rawQuery(
                'PRAGMA table_info(products)',
              );
              if (!productColumns.any(
                (column) => column['name'] == 'reorder_level',
              )) {
                for (final sql in DatabaseHelper.migrationV7) {
                  await db.execute(sql);
                }
              }
              final inventoryColumns = await db.rawQuery(
                'PRAGMA table_info(inventory)',
              );
              if (!inventoryColumns.any(
                (column) => column['name'] == 'reorder_level',
              )) {
                for (final sql in DatabaseHelper.migrationV8) {
                  await db.execute(sql);
                }
              }
              await db.execute(DatabaseHelper.migrationV9.single);
              await db.execute(DatabaseHelper.migrationV10.single);
            },
          ),
        );
        final stamp = DateTime.now().toIso8601String();
        final saleId = await legacy.insert('sales', {
          'receipt_number': 'BEFORE-V11',
          'total_amount_cents': 1200,
          'payment_type': 'cash',
          'created_at': stamp,
        });
        await legacy.close();
        legacy = null;

        final upgraded = await upgradedHelper.database;
        final indexes = await upgraded.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'index'",
        );
        final names = indexes.map((row) => row['name']).toSet();
        expect(
          names,
          containsAll([
            'idx_sales_created_at',
            'idx_sales_created_payment',
            'idx_sale_items_sale_product',
            'idx_sale_items_product_sale',
            'idx_sale_returns_created_at',
            'idx_sale_return_items_return_product',
            'idx_sale_return_items_product_return',
            'idx_credit_transactions_customer_type_date',
          ]),
        );
        final sales = await upgraded.query(
          'sales',
          where: 'id = ?',
          whereArgs: [saleId],
        );
        expect(sales.single['receipt_number'], 'BEFORE-V11');
        expect(sales.single['total_amount_cents'], 1200);
      } finally {
        await legacy?.close();
        await upgradedHelper.close();
        await directory.delete(recursive: true);
      }
    },
  );
}
