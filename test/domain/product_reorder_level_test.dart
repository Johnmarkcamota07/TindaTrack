import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/domain/entities/inventory.dart';
import 'package:tindatrack/domain/entities/product.dart';

Product makeProduct({int reorderLevel = 5}) => Product(
      name: 'Test item',
      category: 'Food',
      costPriceCents: 100,
      sellingPriceCents: 150,
      reorderLevel: reorderLevel,
      createdAt: DateTime(2026, 1, 1),
    );

void main() {
  group('owner-configured reorder level', () {
    test('stock above reorder level is in stock', () {
      final product = makeProduct(reorderLevel: 5);
      expect(product.isLowStock(6), isFalse);
      expect(
        Inventory(
          productId: 1,
          currentStockQuantity: 6,
          updatedAt: DateTime(2026),
        ).stockStatus(5),
        'IN STOCK',
      );
    });

    test('stock equal to or below reorder level is low stock', () {
      final product = makeProduct(reorderLevel: 5);
      expect(product.isLowStock(5), isTrue);
      expect(product.isLowStock(2), isTrue);
      expect(
        Inventory(
          productId: 1,
          currentStockQuantity: 5,
          updatedAt: DateTime(2026),
        ).stockStatus(5),
        'LOW STOCK',
      );
    });

    test('zero stock is out of stock even when reorder level is zero', () {
      final product = makeProduct(reorderLevel: 0);
      final inventory = Inventory(
        productId: 1,
        currentStockQuantity: 0,
        updatedAt: DateTime(2026),
      );
      expect(product.reorderLevel, 0);
      expect(product.isLowStock(0), isTrue);
      expect(inventory.stockStatus(product.reorderLevel), 'OUT OF STOCK');
    });

    test('negative reorder levels are rejected', () {
      expect(() => makeProduct(reorderLevel: -1), throwsAssertionError);
    });

    test('reorder level is included in persisted product map', () {
      final product = makeProduct(reorderLevel: 12);
      expect(product.toMap()['reorder_level'], 12);
      expect(Product.fromMap({...product.toMap(), 'id': 1}).reorderLevel, 12);
    });
  });
}
