import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/domain/entities/inventory.dart';

void main() {
  group('Inventory', () {
    test('toMap/fromMap round-trips', () {
      final inv = Inventory(
        productId: 7,
        currentStockQuantity: 42,
        lastRestockQuantity: 100,
        reorderLevel: 5,
        updatedAt: DateTime(2026, 11, 24, 9, 30),
      );
      expect(Inventory.fromMap(inv.toMap()), inv);
    });

    test('low stock when current stock is at or below reorder level', () {
      Inventory withStock(int stock, {int reorderLevel = 5}) => Inventory(
            productId: 1,
            currentStockQuantity: stock,
            reorderLevel: reorderLevel,
            updatedAt: DateTime(2026),
          );

      // Stock above reorder level = Normal
      expect(withStock(6).isLowStock, isFalse);
      expect(withStock(10).isLowStock, isFalse);

      // Stock equal to reorder level = Low Stock
      expect(withStock(5).isLowStock, isTrue);

      // Stock below reorder level = Low Stock
      expect(withStock(4).isLowStock, isTrue);
      expect(withStock(1).isLowStock, isTrue);

      // Stock at zero = Out of Stock (also low stock)
      expect(withStock(0).isLowStock, isTrue);
      expect(withStock(0).isOutOfStock, isTrue);
    });

    test('reorder level of zero is valid', () {
      final inv = Inventory(
        productId: 1,
        currentStockQuantity: 0,
        reorderLevel: 0,
        updatedAt: DateTime(2026),
      );
      expect(inv.isLowStock, isTrue);
      expect(inv.isOutOfStock, isTrue);
    });

    test('negative reorder levels are rejected via validation', () {
      expect(() => Inventory(
            productId: 1,
            reorderLevel: -1,
            updatedAt: DateTime(2026),
          ), throwsA(isA<AssertionError>()));
    });
  });
}
