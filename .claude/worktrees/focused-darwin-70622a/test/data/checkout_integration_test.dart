// POS checkout against the verified inventory (TC-01, TC-02, TC-08).
import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/core/errors/store_exception.dart';

import '../support/test_store.dart';

void main() {
  useFfiDatabase();

  late TestStore s;
  setUp(() => s = TestStore.create());
  tearDown(() => s.dispose());

  Matcher rejects() => throwsA(isA<StoreException>());

  test('a cash sale persists and deducts stock (TC-01)', () async {
    final id = await s.addProduct(
      'Noodles',
      stock: 10,
      price: 1500,
      reorderLevel: 5,
    );

    await s.service.checkout({id: 3});

    expect(await s.stockOf(id), 7);
    expect(await s.count('sales'), 1);
    expect(await s.count('sale_items'), 1);
    final sale = (await (await s.db).query('sales')).single;
    expect(sale['total_amount_cents'], 4500);
    expect(sale['payment_type'], 'cash');
    final m = (await s.movements(id)).last;
    expect(m['movement_type'], 'sale');
    expect(m['quantity'], -3);
    expect(m['balance_after'], 7);
    expect(m['notes'], sale['receipt_number']);
    expect(await s.service.salesToday(), 4500);
  });

  test(
    'selling more than is in stock is blocked with no partial effects (TC-02)',
    () async {
      final a = await s.addProduct('Noodles', stock: 5, reorderLevel: 5);
      final b = await s.addProduct('Coke', stock: 1, reorderLevel: 5);

      await expectLater(s.service.checkout({a: 2, b: 3}), rejects());

      expect(await s.stockOf(a), 5);
      expect(await s.stockOf(b), 1);
      expect(await s.count('sales'), 0);
      expect(await s.count('sale_items'), 0);
      expect(await s.movements(a), hasLength(1));
      expect(await s.movements(b), hasLength(1));
    },
  );

  test('selling the last unit leaves stock at exactly zero', () async {
    final id = await s.addProduct('Coke', stock: 2, reorderLevel: 5);
    await s.service.checkout({id: 2});
    expect(await s.stockOf(id), 0);
    await expectLater(s.service.checkout({id: 1}), rejects());
    expect(await s.stockOf(id), 0);
  });

  test('items left at zero in the cart are ignored', () async {
    final a = await s.addProduct('Noodles', stock: 5, reorderLevel: 5);
    final b = await s.addProduct('Coke', stock: 5, reorderLevel: 5);

    await s.service.checkout({a: 0, b: 2});

    expect(await s.stockOf(a), 5);
    expect(await s.stockOf(b), 3);
    expect(await s.count('sale_items'), 1);
  });

  test('an empty or all-zero cart is rejected', () async {
    final a = await s.addProduct('Noodles', stock: 5, reorderLevel: 5);
    await expectLater(s.service.checkout({}), rejects());
    await expectLater(s.service.checkout({a: 0}), rejects());
    expect(await s.count('sales'), 0);
  });

  test('unknown products cannot be sold', () async {
    await expectLater(s.service.checkout({999: 1}), rejects());
    expect(await s.count('sales'), 0);
  });

  test(
    'a credit sale raises the balance, and payments lower it (TC-08)',
    () async {
      final id = await s.addProduct(
        'Noodles',
        stock: 10,
        price: 1500,
        reorderLevel: 5,
      );
      final customer = await s.addCustomer('Aling Nena');

      await s.service.checkout({id: 4}, customerId: customer);

      Future<int> balance() async =>
          (await s.service.customers()).single['current_credit_cents'] as int;

      expect(await balance(), 6000);
      expect(await s.service.totalCredit(), 6000);
      expect(await s.service.salesToday(), 0); // credit is not cash collected
      expect(await s.service.netSalesRevenueToday(), 6000);
      final charge = (await (await s.db).query('credit_transactions')).single;
      expect(charge['transaction_type'], 'charge');
      expect(charge['balance_after_cents'], 6000);

      await s.service.payment(customer, 2500);
      expect(await balance(), 3500);

      await expectLater(s.service.payment(customer, 0), rejects());
      expect(await balance(), 3500);

      await s.service.payment(customer, 3501);
      expect(await balance(), -1); // Overpayment is stored as customer credit.
      expect(await s.count('credit_transactions'), 3);
    },
  );

  test('a credit sale to an unknown customer leaves nothing behind', () async {
    final id = await s.addProduct('Noodles', stock: 10, reorderLevel: 5);

    await expectLater(s.service.checkout({id: 1}, customerId: 999), rejects());

    expect(await s.stockOf(id), 10);
    expect(await s.count('sales'), 0);
    expect(await s.count('credit_transactions'), 0);
  });

  test('sales are still there after a restart', () async {
    final id = await s.addProduct(
      'Noodles',
      stock: 10,
      price: 1500,
      reorderLevel: 5,
    );
    await s.service.checkout({id: 2});

    await s.restart();

    expect(await s.stockOf(id), 8);
    expect(await s.count('sales'), 1);
    expect(await s.service.salesToday(), 3000);
  });
}
