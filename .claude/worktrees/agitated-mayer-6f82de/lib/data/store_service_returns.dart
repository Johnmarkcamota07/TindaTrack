import 'package:sqflite/sqflite.dart';

import '../core/errors/store_exception.dart';
import '../domain/entities/sale_return.dart';
import '../domain/entities/inventory.dart';
import 'database/database_helper.dart';

mixin StoreServiceReturns {
  DatabaseHelper get dbHelper;

  Future<Map<String, dynamic>> getSaleDetailsForReturn(int saleId) async {
    final db = await dbHelper.database;
    final sales = await db.query('sales', where: 'id = ?', whereArgs: [saleId]);
    if (sales.isEmpty) throw StoreException('Sale #$saleId not found.');

    final rows = await db.rawQuery('''
      SELECT si.id AS sale_item_id, si.product_id, p.name AS product_name,
             COALESCE(si.unit_name, p.unit_type, 'piece') AS unit_name,
             COALESCE(si.conversion_factor, 1) AS conversion_factor,
             si.quantity AS original_quantity, si.unit_price_cents,
             COALESCE((SELECT SUM(sri.quantity) FROM sale_return_items sri
                       WHERE sri.sale_item_id = si.id), 0) AS already_returned_quantity
      FROM sale_items si JOIN products p ON p.id = si.product_id
      WHERE si.sale_id = ? ORDER BY si.id
    ''', [saleId]);

    final items = rows.map((row) => ReturnableSaleItem(
      saleItemId: row['sale_item_id'] as int,
      productId: row['product_id'] as int,
      productName: row['product_name'] as String,
      unitName: row['unit_name'] as String,
      conversionFactor: row['conversion_factor'] as int,
      originalQuantity: row['original_quantity'] as int,
      alreadyReturnedQuantity: row['already_returned_quantity'] as int,
      unitPriceCentavos: row['unit_price_cents'] as int,
    )).toList();
    return {'sale': sales.first, 'items': items};
  }

  Future<SaleReturnRecord> processSaleReturn({
    required int saleId,
    required List<ReturnItemInput> itemsToReturn,
    required String reason,
    DateTime? timestamp,
  }) async {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) throw const StoreException('A return reason is required.');
    final inputs = itemsToReturn.where((item) => item.quantityToReturn > 0).toList();
    if (inputs.isEmpty) throw const StoreException('Select at least one item to return.');

    final db = await dbHelper.database;
    final nowIso = (timestamp ?? DateTime.now()).toIso8601String();
    return db.transaction((txn) async {
      final saleRows = await txn.query('sales', where: 'id = ?', whereArgs: [saleId]);
      if (saleRows.isEmpty) throw StoreException('Sale #$saleId not found.');
      final sale = saleRows.first;
      final customerId = sale['customer_id'] as int?;
      final paymentType = (sale['payment_type'] as String).toLowerCase();
      final saleLines = await txn.rawQuery('''
        SELECT si.id AS sale_item_id, si.product_id, si.quantity,
               si.unit_price_cents, COALESCE(si.conversion_factor, 1) AS conversion_factor,
               COALESCE((SELECT SUM(sri.quantity) FROM sale_return_items sri
                         WHERE sri.sale_item_id = si.id), 0) AS already_returned_quantity
        FROM sale_items si WHERE si.sale_id = ?
      ''', [saleId]);
      final lineById = {for (final line in saleLines) line['sale_item_id'] as int: line};
      final seen = <int>{};
      final prepared = <Map<String, Object?>>[];
      var totalRefund = 0;

      for (final input in inputs) {
        if (!seen.add(input.saleItemId)) throw const StoreException('Duplicate sale item in return.');
        final line = lineById[input.saleItemId];
        if (line == null) throw const StoreException('Sale item does not belong to this sale.');
        final remaining = (line['quantity'] as int) - (line['already_returned_quantity'] as int);
        if (input.quantityToReturn > remaining) {
          throw StoreException('Return quantity exceeds the $remaining remaining item(s).');
        }
        final unitPrice = line['unit_price_cents'] as int;
        final baseQuantity = input.quantityToReturn * (line['conversion_factor'] as int);
        final subtotal = input.quantityToReturn * unitPrice;
        totalRefund += subtotal;
        prepared.add({
          'sale_item_id': input.saleItemId,
          'product_id': line['product_id'] as int,
          'quantity': input.quantityToReturn,
          'base_quantity': baseQuantity,
          'unit_price_centavos': unitPrice,
          'subtotal_centavos': subtotal,
        });
      }

      var creditReversed = 0;
      var cashRefund = 0;
      if (paymentType == 'cash') {
        cashRefund = totalRefund;
      } else if (paymentType == 'credit') {
        if (customerId == null) throw const StoreException('Credit sale has no customer.');
        final customers = await txn.query('customers', where: 'id = ?', whereArgs: [customerId]);
        if (customers.isEmpty) throw const StoreException('Customer not found.');
        final balance = customers.first['current_credit_cents'] as int;
        creditReversed = totalRefund < balance ? totalRefund : balance;
        cashRefund = totalRefund - creditReversed;
        final newBalance = balance - creditReversed;
        await txn.update('customers', {'current_credit_cents': newBalance}, where: 'id = ?', whereArgs: [customerId]);
        if (creditReversed > 0) {
          await txn.insert('credit_transactions', {
            'customer_id': customerId,
            'sale_id': saleId,
            'transaction_type': 'return_reversal',
            'amount_cents': creditReversed,
            'balance_after_cents': newBalance,
            'notes': 'Return reversal: $cleanReason',
            'created_at': nowIso,
          });
        }
      } else {
        throw StoreException('Unsupported payment type: $paymentType');
      }

      final returnId = await txn.insert('sale_returns', {
        'sale_id': saleId,
        'customer_id': customerId,
        'reason': cleanReason,
        'total_refund_centavos': totalRefund,
        'cash_refund_centavos': cashRefund,
        'credit_reversed_centavos': creditReversed,
        'created_at': nowIso,
      });

      for (final item in prepared) {
        await txn.insert('sale_return_items', {'return_id': returnId, ...item});
        final productId = item['product_id'] as int;
        final restored = item['base_quantity'] as int;
        await txn.rawUpdate('''
          UPDATE inventory SET current_stock_quantity = current_stock_quantity + ?, updated_at = ?
          WHERE product_id = ?
        ''', [restored, nowIso, productId]);
        final product = await txn.query('products', columns: ['unit_type'], where: 'id = ?', whereArgs: [productId]);
        await txn.insert('stock_movements', StockMovement(
          productId: productId,
          movementType: StockMovementType.return_,
          quantity: restored,
          notes: 'Sale #$saleId return: $cleanReason',
          createdAt: DateTime.parse(nowIso),
        ).toMap()..addAll({
          'entered_quantity': item['quantity'],
          'entered_unit': product.first['unit_type'],
          'balance_after': (await txn.query('inventory', columns: ['current_stock_quantity'], where: 'product_id = ?', whereArgs: [productId])).first['current_stock_quantity'],
        }));

        // Re-evaluate threshold after stock restoration from return
        await _revaluateThresholdInTxn(txn, productId, nowIso);
      }

      final allReturned = saleLines.every((line) {
        final returnedNow = prepared.where((item) => item['sale_item_id'] == line['sale_item_id'])
            .fold<int>(0, (sum, item) => sum + (item['quantity'] as int));
        return (line['already_returned_quantity'] as int) + returnedNow >= (line['quantity'] as int);
      });
      await txn.update('sales', {'status': allReturned ? 'returned' : 'partially_returned'}, where: 'id = ?', whereArgs: [saleId]);

      return SaleReturnRecord(
        id: returnId,
        saleId: saleId,
        customerId: customerId,
        reason: cleanReason,
        totalRefundCentavos: totalRefund,
        cashRefundCentavos: cashRefund,
        creditReversedCentavos: creditReversed,
        createdAt: DateTime.parse(nowIso),
      );
    });
  }

  /// Transaction-scoped threshold re-evaluation for returns.
  Future<void> _revaluateThresholdInTxn(Transaction t, int productId, String stamp) async {
    final rows = await t.rawQuery('''
      SELECT i.current_stock_quantity AS stock,
             i.reorder_level AS reorder_level
      FROM inventory i
      WHERE i.product_id = ?
    ''', [productId]);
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
      final today = DateTime.parse(stamp).toIso8601String().substring(0, 10);
      final dedupKey = '$productId|$warningType|$today';

      final existing = await t.query(
        'notifications',
        where: 'deduplication_key = ?',
        whereArgs: [dedupKey],
      );
      if (existing.isEmpty) {
        await t.insert('notifications', {
          'product_id': productId,
          'warning_type': warningType,
          'status': 'active',
          'issued_date': today,
          'deduplication_key': dedupKey,
          'created_at': stamp,
        });
      }
    } else {
      await t.update(
        'notifications',
        {
          'status': 'resolved',
          'resolved_at': stamp,
        },
        where: 'product_id = ? AND warning_type IN (?, ?) AND status = ?',
        whereArgs: [productId, 'low_stock', 'out_of_stock', 'active'],
      );
    }
  }
}
