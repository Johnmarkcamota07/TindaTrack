import 'package:tindatrack/domain/entities/inventory.dart';

abstract class InventoryRepository {
  Future<int> upsert(Inventory inventory);
  Future<Inventory?> getByProductId(int productId);
  Future<List<Inventory>> getAll();
  Future<List<Inventory>> getLowStockItems();
  Future<int> updateStock(int productId, int newQuantity);
  Future<int> updateLastRestockQuantity(int productId, int quantity);
  Future<int> updateReorderLevel(int productId, int reorderLevel);
}