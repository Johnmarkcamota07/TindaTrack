import 'package:tindatrack/domain/entities/product.dart';

abstract class ProductRepository {
  Future<int> insert(Product product);
  Future<int> update(Product product);
  Future<int> delete(int id);
  Future<Product?> getById(int id);
  Future<Product?> getByBarcode(String barcode);
  Future<List<Product>> getAll({bool activeOnly = true});
  Future<List<Product>> search(String query);
  Future<List<Product>> getByCategory(String category);
}