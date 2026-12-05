import 'package:tindatrack/domain/entities/sale.dart';

abstract class SaleRepository {
  Future<int> insertSale(Sale sale);
  Future<int> insertSaleItem(SaleItem item);
  Future<Sale?> getSaleById(int id);
  Future<Sale?> getSaleByReceiptNumber(String receiptNumber);
  Future<List<Sale>> getAllSales({DateTime? startDate, DateTime? endDate});
  Future<List<SaleItem>> getSaleItems(int saleId);
  Future<int> getDailySalesTotal(DateTime date);
  Future<int> getSalesTotalInRange(DateTime start, DateTime end);
}