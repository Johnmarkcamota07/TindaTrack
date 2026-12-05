import 'package:equatable/equatable.dart';
import '../../core/utils/money_utils.dart';

enum PaymentType { cash, credit }

class Sale extends Equatable {
  final int? id;
  final String receiptNumber;
  final int totalAmountCents;
  final PaymentType paymentType;
  final int? customerId;
  final DateTime createdAt;

  const Sale({
    this.id,
    required this.receiptNumber,
    required this.totalAmountCents,
    required this.paymentType,
    this.customerId,
    required this.createdAt,
  });

  @override
  List<Object?> get props => [
    id,
    receiptNumber,
    totalAmountCents,
    paymentType,
    customerId,
    createdAt,
  ];

  String get formattedTotal => MoneyUtils.formatCents(totalAmountCents);
  String get paymentTypeLabel => paymentType == PaymentType.cash ? 'Cash' : 'Credit (Utang)';
}

class SaleItem extends Equatable {
  final int? id;
  final int saleId;
  final int productId;
  final int quantity;
  final int unitPriceCents;
  final int subtotalCents;

  const SaleItem({
    this.id,
    required this.saleId,
    required this.productId,
    required this.quantity,
    required this.unitPriceCents,
    required this.subtotalCents,
  });

  @override
  List<Object?> get props => [
    id,
    saleId,
    productId,
    quantity,
    unitPriceCents,
    subtotalCents,
  ];

  String get formattedUnitPrice => MoneyUtils.formatCents(unitPriceCents);
  String get formattedSubtotal => MoneyUtils.formatCents(subtotalCents);
}