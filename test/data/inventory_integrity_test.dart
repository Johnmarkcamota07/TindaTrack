// M2.10 - Inventory Integrity Verification.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tindatrack/core/errors/store_exception.dart';
import 'package:tindatrack/core/utils/unit_conversion.dart';
import 'package:tindatrack/data/database/database_helper.dart';

import '../support/test_store.dart';

void main() {
  useFfiDatabase();

  late TestStore s;
  setUp(() => s = TestStore.create());
  tearDown(() => s.dispose());

  Matcher rejects() => throwsA(isA<StoreException>());

  group('stock-in', () {
    test('opening stock is recorded as a movement', () async {
      final id = await s.addProduct('Lucky Me', stock: 20);

      expect(await s.stockOf(id), 20);
      final m = await s.movements(id);
      expect(m, hasLength(1));
      expect(m.single['movement_type'], 'restock');
      expect(m.single['quantity'], 20);
      expect(m.single['balance_after'], 20);
    });

    test('restock adds to stock, logs a movement and sets the reference', () async {
      final id = await s.addProduct('Lucky Me', stock: 20, reorderLevel: 5);

      await s.service.changeStock(id, 100, restock: true, note: 'Delivery');

      expect(await s.stockOf(id), 120);
      final m = await s.movements(id);
      expect(m, hasLength(2));
      expect(m.last['movement_type'], 'restock');
      expect(m.last['quantity'], 100);
      expect(m.last['balance_after'], 120);
      expect(m.last['notes'], 'Delivery');
      final row = (await s.service.products()).single;
      expect(row['last_restock'], 100);
      expect(row['reorder_level'], 5);
    });
  });

  group('adjustments', () {
    test('write a traceable movement and keep the restock reference (TC-05)', () async {
      final id = await s.addProduct('Coke', stock: 50);

      await s.service.changeStock(id, -5, restock: false, note: 'Damaged');

      expect(await s.stockOf(id), 45);
      final m = (await s.movements(id)).last;
      expect(m['movement_type'], 'adjustment');
      expect(m['quantity'], -5);
      expect(m['notes'], 'Damaged');
      expect(m['balance_after'], 45);
      expect((await s.service.products()).single['last_restock'], 50);
    });

    test('a positive adjustment also works and is logged', () async {
      final id = await s.addProduct('Coke', stock: 10);
      await s.service.changeStock(id, 3, restock: false, note: 'Found extra');
      expect(await s.stockOf(id), 13);
      expect((await s.movements(id)).last['quantity'], 3);
    });

    test('a reason is required', () async {
      final id = await s.addProduct('Coke', stock: 10);
      await expectLater(
        s.service.changeStock(id, -1, restock: false, note: '   '),
        rejects(),
      );
      expect(await s.stockOf(id), 10);
      expect(await s.movements(id), hasLength(1));
    });
  });

  group('invalid quantities are rejected', () {
    test('restock must be greater than zero', () async {
      final id = await s.addProduct('Sugar', stock: 5);
      await expectLater(s.service.changeStock(id, 0, restock: true), rejects());
      await expectLater(s.service.changeStock(id, -3, restock: true), rejects());
      expect(await s.stockOf(id), 5);
      expect(await s.movements(id), hasLength(1));
    });

    test('an adjustment of zero is rejected', () async {
      final id = await s.addProduct('Sugar', stock: 5);
      await expectLater(
        s.service.changeStock(id, 0, restock: false, note: 'nothing'),
        rejects(),
      );
      expect(await s.movements(id), hasLength(1));
    });

    test('absurdly large quantities are rejected', () async {
      final id = await s.addProduct('Sugar', stock: 5);
      await expectLater(
        s.service.changeStock(id, UnitConversion.maxQuantity + 1, restock: true),
        rejects(),
      );
      expect(await s.stockOf(id), 5);
    });

    test('unknown products are rejected', () async {
      await expectLater(s.service.changeStock(999, 5, restock: true), rejects());
    });

    test('bad product details are rejected', () async {
      Future<void> save({String name = 'X', int price = 100, int stock = 0, int reorderLevel = 5}) =>
          s.service.saveProduct(
            name: name,
            category: '',
            cost: 0,
            price: price,
            stock: stock,
            reorderLevel: reorderLevel,
          );
      await expectLater(save(name: '  '), rejects());
      await expectLater(save(price: -1), rejects());
      await expectLater(save(stock: -1), rejects());
      await expectLater(save(reorderLevel: -1), rejects());

      // The database itself also enforces a negative-stock trigger even when
      // the service layer is bypassed (covered in the next group).
      expect(await s.count('products'), 0);
    });
  });

  group('negative stock is prevented', () {
    test('by the service for adjustments', () async {
      final id = await s.addProduct('Eggs', stock: 4);
      await expectLater(
        s.service.changeStock(id, -5, restock: false, note: 'Oops'),
        rejects(),
      );
      expect(await s.stockOf(id), 4);
      expect(await s.movements(id), hasLength(1));
    });

    test('an adjustment down to exactly zero is allowed', () async {
      final id = await s.addProduct('Eggs', stock: 4);
      await s.service.changeStock(id, -4, restock: false, note: 'Spoiled');
      expect(await s.stockOf(id), 0);
    });

    test('by the database itself, even if the service is bypassed', () async {
      final id = await s.addProduct('Eggs', stock: 4);
      final db = await s.db;
      await expectLater(
        db.rawUpdate(
          'UPDATE inventory SET current_stock_quantity = -1 WHERE product_id = ?',
          [id],
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect(await s.stockOf(id), 4);
    });

    test('a zero-quantity movement is refused by the database', () async {
      final id = await s.addProduct('Eggs', stock: 4);
      final db = await s.db;
      await expectLater(
        db.insert('stock_movements', {
          'product_id': id,
          'movement_type': 'adjustment',
          'quantity': 0,
          'created_at': 'now',
        }),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('unit conversions', () {
    test('5 boxes of 12 adds 60 pieces and records both amounts (TC-10)', () async {
      final id = await s.addProduct('Noodles', stock: 0);
      await s.service.saveUnit(productId: id, name: 'box', baseQty: 12);
      final box = (await s.service.unitsFor(id)).single['id'] as int;

      await s.service.changeStock(id, 5, restock: true, unitId: box);

      expect(await s.stockOf(id), 60);
      final m = (await s.movements(id)).last;
      expect(m['quantity'], 60);
      expect(m['entered_quantity'], 5);
      expect(m['entered_unit'], 'box');
      expect(m['balance_after'], 60);
      final row = (await s.service.products()).single;
      expect(row['last_restock'], 60);
      expect(row['reorder_level'], 5); // Default reorder level
    });

    test('without a unit the base unit is recorded', () async {
      final id = await s.addProduct('Noodles', stock: 0);
      await s.service.changeStock(id, 7, restock: true);
      final m = (await s.movements(id)).last;
      expect(m['entered_quantity'], 7);
      expect(m['entered_unit'], 'piece');
    });

    test('adjustments can use a unit too', () async {
      final id = await s.addProduct('Noodles', stock: 60);
      await s.service.saveUnit(productId: id, name: 'box', baseQty: 12);
      final box = (await s.service.unitsFor(id)).single['id'] as int;

      await s.service.changeStock(id, -2, restock: false, note: 'Rained on', unitId: box);

      expect(await s.stockOf(id), 36);
      expect((await s.movements(id)).last['quantity'], -24);
    });

    test('converted adjustments still cannot push stock below zero', () async {
      final id = await s.addProduct('Noodles', stock: 20);
      await s.service.saveUnit(productId: id, name: 'box', baseQty: 12);
      final box = (await s.service.unitsFor(id)).single['id'] as int;

      await expectLater(
        s.service.changeStock(id, -2, restock: false, note: 'Too many', unitId: box),
        rejects(),
      );
      expect(await s.stockOf(id), 20);
    });

    test('invalid unit definitions are rejected', () async {
      final id = await s.addProduct('Noodles');
      Future<void> unit(String name, int qty) =>
          s.service.saveUnit(productId: id, name: name, baseQty: qty);

      await expectLater(unit('box', 0), rejects());
      await expectLater(unit('box', 1), rejects());
      await expectLater(unit('box', -12), rejects());
      await expectLater(unit('  ', 12), rejects());
      await expectLater(unit('piece', 12), rejects()); // already the base unit
      await expectLater(unit('x' * 21, 12), rejects());
      expect(await s.service.unitsFor(id), isEmpty);
    });

    test('duplicate unit names are rejected, ignoring case', () async {
      final id = await s.addProduct('Noodles');
      await s.service.saveUnit(productId: id, name: 'box', baseQty: 12);
      await expectLater(
        s.service.saveUnit(productId: id, name: 'BOX', baseQty: 24),
        rejects(),
      );
      expect(await s.service.unitsFor(id), hasLength(1));
    });

    test("another product's unit cannot be used", () async {
      final a = await s.addProduct('Noodles', stock: 5);
      final b = await s.addProduct('Biscuits', stock: 5);
      await s.service.saveUnit(productId: a, name: 'box', baseQty: 12);
      final boxOfA = (await s.service.unitsFor(a)).single['id'] as int;

      await expectLater(
        s.service.changeStock(b, 1, restock: true, unitId: boxOfA),
        rejects(),
      );
      expect(await s.stockOf(b), 5);
    });

    test('removing a unit keeps the history readable', () async {
      final id = await s.addProduct('Noodles');
      await s.service.saveUnit(productId: id, name: 'box', baseQty: 12);
      final box = (await s.service.unitsFor(id)).single['id'] as int;
      await s.service.changeStock(id, 2, restock: true, unitId: box);

      await s.service.deleteUnit(box);

      expect(await s.service.unitsFor(id), isEmpty);
      expect(await s.stockOf(id), 24);
      expect((await s.movements(id)).last['entered_unit'], 'box');
      await expectLater(s.service.deleteUnit(box), rejects());
    });
  });

  group('data survives an app restart', () {
    test('products, stock, units, movements and sales are all still there', () async {
      final id = await s.addProduct('Noodles', stock: 10, price: 1500);
      await s.service.saveUnit(productId: id, name: 'box', baseQty: 12);
      final box = (await s.service.unitsFor(id)).single['id'] as int;
      await s.service.changeStock(id, 2, restock: true, unitId: box);
      await s.service.changeStock(id, -1, restock: false, note: 'Damaged');
      await s.service.checkout({id: 3});
      final stockBefore = await s.stockOf(id);
      final movementsBefore = (await s.movements(id)).length;

      await s.restart();

      expect(await s.stockOf(id), stockBefore);
      expect(stockBefore, 10 + 24 - 1 - 3);
      expect(await s.movements(id), hasLength(movementsBefore));
      expect(await s.service.unitsFor(id), hasLength(1));
      expect(await s.count('sales'), 1);
      expect(await s.count('sale_items'), 1);
      expect((await s.service.verifyInventoryIntegrity()).isHealthy, isTrue);
    });
  });

  group('integrity check', () {
    test('is healthy on an empty database', () async {
      final report = await s.service.verifyInventoryIntegrity();
      expect(report.isHealthy, isTrue);
      expect(report.productsChecked, 0);
    });

    test('stays healthy after a mix of stock-in, adjustments and sales', () async {
      final a = await s.addProduct('Noodles', stock: 30);
      final b = await s.addProduct('Coke', stock: 0);
      final customer = await s.addCustomer('Aling Nena');
      await s.service.saveUnit(productId: b, name: 'case', baseQty: 24);
      final kase = (await s.service.unitsFor(b)).single['id'] as int;

      await s.service.changeStock(b, 2, restock: true, unitId: kase);
      await s.service.changeStock(a, -4, restock: false, note: 'Expired');
      await s.service.checkout({a: 5, b: 10});
      await s.service.checkout({a: 1}, customerId: customer);
      await s.service.changeStock(a, 12, restock: true);

      final report = await s.service.verifyInventoryIntegrity();
      expect(report.issues, isEmpty);
      expect(report.productsChecked, 2);
      expect(await s.stockOf(a), 30 - 4 - 5 - 1 + 12);
      expect(await s.stockOf(b), 48 - 10);
    });

    test('catches stock that was changed without a movement', () async {
      final id = await s.addProduct('Noodles', stock: 10);
      final db = await s.db;
      await db.rawUpdate(
        'UPDATE inventory SET current_stock_quantity = current_stock_quantity + 5 WHERE product_id = ?',
        [id],
      );

      final report = await s.service.verifyInventoryIntegrity();
      expect(report.isHealthy, isFalse);
      expect(report.issues.single.productName, 'Noodles');
      expect(report.issues.single.message, contains('movement history'));
    });

    test('catches a product with no inventory record', () async {
      final id = await s.addProduct('Noodles', stock: 10);
      final db = await s.db;
      await db.delete('inventory', where: 'product_id = ?', whereArgs: [id]);

      final report = await s.service.verifyInventoryIntegrity();
      expect(report.isHealthy, isFalse);
      expect(report.issues.first.message, contains('no inventory record'));
    });
  });

  group('schema upgrade from version 2', () {
    test('keeps existing data and adds the new protections', () async {
      final old = await databaseFactory.openDatabase(
        s.path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            for (final sql in DatabaseHelper.schemaV2) {
              await db.execute(sql);
            }
          },
        ),
      );
      await old.insert('products', {
        'name': 'Old Item',
        'category': 'General',
        'cost_price_cents': 100,
        'selling_price_cents': 150,
        'unit_type': 'piece',
        'is_active': 1,
        'created_at': '2026-01-01T00:00:00.000',
      });
      await old.insert('inventory', {
        'product_id': 1,
        'current_stock_quantity': 8,
        'last_restock_quantity': 10,
        'reorder_level': 10,
        'updated_at': '2026-01-01T00:00:00.000',
      });
      await old.insert('stock_movements', {
        'product_id': 1,
        'movement_type': 'restock',
        'quantity': 8,
        'reference_quantity': 8,
        'notes': 'Opening stock',
        'created_at': '2026-01-01T00:00:00.000',
      });
      await old.close();

      // Opening through the app's helper runs the upgrade.
      final products = await s.service.products();
      expect(products.single['name'], 'Old Item');
      expect(products.single['stock'], 8);

      final legacy = (await s.movements(1)).single;
      expect(legacy['entered_unit'], 'piece');
      expect(legacy['entered_quantity'], 8);
      expect(legacy['balance_after'], isNull);

      await expectLater(
        (await s.db).rawUpdate('UPDATE inventory SET current_stock_quantity = -1'),
        throwsA(isA<DatabaseException>()),
      );

      await s.service.saveUnit(productId: 1, name: 'box', baseQty: 12);
      final box = (await s.service.unitsFor(1)).single['id'] as int;
      await s.service.changeStock(1, 1, restock: true, unitId: box);
      expect(await s.stockOf(1), 20);
      expect((await s.service.verifyInventoryIntegrity()).isHealthy, isTrue);
    });
  });
}

