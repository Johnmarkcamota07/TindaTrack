import 'package:equatable/equatable.dart';
import '../../core/utils/money_utils.dart';

enum CreditTransactionType { charge, payment }

class Customer extends Equatable {
  final int? id;
  final String name;
  final String? contactNumber;
  final int currentCreditCents;
  final DateTime createdAt;

  const Customer({
    this.id,
    required this.name,
    this.contactNumber,
    this.currentCreditCents = 0,
    required this.createdAt,
  });

  Customer copyWith({
    int? id,
    String? name,
    String? contactNumber,
    int? currentCreditCents,
    DateTime? createdAt,
    bool clearContactNumber = false,
  }) {
    return Customer(
      id: id ?? this.id,
      name: name ?? this.name,
      contactNumber: clearContactNumber ? null : (contactNumber ?? this.contactNumber),
      currentCreditCents: currentCreditCents ?? this.currentCreditCents,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    contactNumber,
    currentCreditCents,
    createdAt,
  ];

  String get formattedCredit => MoneyUtils.formatCents(currentCreditCents);
  bool get hasOutstandingCredit => currentCreditCents > 0;
}

class CreditTransaction extends Equatable {
  final int? id;
  final int customerId;
  final int? saleId;
  final CreditTransactionType transactionType;
  final int amountCents;
  final int balanceAfterCents;
  final String? notes;
  final DateTime createdAt;

  const CreditTransaction({
    this.id,
    required this.customerId,
    this.saleId,
    required this.transactionType,
    required this.amountCents,
    required this.balanceAfterCents,
    this.notes,
    required this.createdAt,
  });

  @override
  List<Object?> get props => [
    id,
    customerId,
    saleId,
    transactionType,
    amountCents,
    balanceAfterCents,
    notes,
    createdAt,
  ];

  String get formattedAmount => MoneyUtils.formatCents(amountCents);
  String get formattedBalance => MoneyUtils.formatCents(balanceAfterCents);
  String get typeLabel => transactionType == CreditTransactionType.charge ? 'Charge (Utang)' : 'Payment';
}
