import 'package:sqflite/sqflite.dart';

import '../core/errors/store_exception.dart';

/// POS checkout operations, mixed into [StoreService].
mixin StoreServiceCheckout {
  Future<Database> get db;
  String get now;
  Future<void> revaluateThresholdInTransaction(
    DatabaseExecutor t,
    int productId,
    String stamp,
  );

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

      final ids = wanted.map((e) => e.key).toList();
      final placeholders = List.filled(ids.length, '?').join(', ');

      // One query per table for the whole cart instead of two per line.
      final productRows = await t.rawQuery(
        '''
        SELECT id, name, selling_price_cents, unit_type
        FROM products
        WHERE is_active = 1 AND id IN ($placeholders)
      ''',
        ids,
      );
      final productsById = {
        for (final row in productRows) row['id'] as int: row,
      };
      final inventoryRows = await t.rawQuery(
        '''
        SELECT product_id, current_stock_quantity
        FROM inventory
        WHERE product_id IN ($placeholders)
      ''',
        ids,
      );
      final stockById = {
        for (final row in inventoryRows)
          row['product_id'] as int: row['current_stock_quantity'] as int,
      };

      var total = 0;
      final lines = <_CartLine>[];
      for (final entry in wanted) {
        final product = productsById[entry.key];
        final available = stockById[entry.key];
        if (product == null || available == null) {
          throw const StoreException('A product is unavailable.');
        }
        if (available < entry.value) {
          throw StoreException('Not enough stock for ${product['name']}.');
        }

        final unitPrice = product['selling_price_cents'] as int;
        lines.add(
          _CartLine(
            productId: entry.key,
            quantity: entry.value,
            unitPriceCents: unitPrice,
            balanceAfter: available - entry.value,
            baseUnit: product['unit_type'] as String,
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

        await revaluateThresholdInTransaction(t, line.productId, stamp);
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
