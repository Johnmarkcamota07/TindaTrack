import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/domain/entities/inventory.dart';

void main() {
  test('return stock movements round trip through their map representation', () {
    final movement = StockMovement(
      productId: 7,
      movementType: StockMovementType.return_,
      quantity: 3,
      notes: 'Customer return',
      createdAt: DateTime.utc(2026, 1, 2),
    );

    final restored = StockMovement.fromMap(movement.toMap());

    expect(restored, movement);
    expect(movement.toMap()['movement_type'], 'return_');
  });
}
