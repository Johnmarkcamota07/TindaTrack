import 'package:tindatrack/domain/entities/customer.dart';

abstract class CustomerRepository {
  Future<int> insert(Customer customer);
  Future<int> update(Customer customer);
  Future<int> delete(int id);
  Future<Customer?> getById(int id);
  Future<List<Customer>> getAll({bool withCreditOnly = false});
  Future<List<Customer>> search(String query);
  Future<int> updateCreditBalance(int customerId, int newBalanceCents);

  // Credit Transactions
  Future<int> insertCreditTransaction(CreditTransaction transaction);
  Future<List<CreditTransaction>> getCreditHistory(int customerId);
  Future<int> getTotalOutstandingCredit();
}