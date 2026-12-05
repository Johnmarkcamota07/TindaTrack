import 'package:tindatrack/domain/entities/inventory.dart';

abstract class StockMovementRepository {
  Future<int> insert(StockMovement movement);
  Future<List<StockMovement>> getByProductId(int productId);
  Future<List<StockMovement>> getAll({DateTime? startDate, DateTime? endDate});
  Future<List<StockMovement>> getByType(StockMovementType type);
  Future<int> getTotalRestockedQuantity(int productId);
}