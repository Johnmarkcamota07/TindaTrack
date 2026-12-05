import 'package:sqflite/sqflite.dart';

import '../core/errors/store_exception.dart';

/// Customer records and credit/payment operations, mixed into [StoreService].
mixin StoreServiceCustomers {
  Future<Database> get db;
  String get now;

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
}
