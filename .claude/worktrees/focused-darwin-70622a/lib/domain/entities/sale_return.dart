class ReturnItemInput {
  final int saleItemId;
  final int quantityToReturn;

  const ReturnItemInput({
    required this.saleItemId,
    required this.quantityToReturn,
  });
}

class ReturnableSaleItem {
  final int saleItemId;
  final int productId;
  final String productName;
  final String unitName;
  final int conversionFactor;
  final int originalQuantity;
  final int alreadyReturnedQuantity;
  final int unitPriceCentavos;

  const ReturnableSaleItem({
    required this.saleItemId,
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.conversionFactor,
    required this.originalQuantity,
    required this.alreadyReturnedQuantity,
    required this.unitPriceCentavos,
  });

  int get remainingReturnableQuantity =>
      (originalQuantity - alreadyReturnedQuantity).clamp(0, originalQuantity).toInt();
}

class SaleReturnRecord {
  final int id;
  final int saleId;
  final int? customerId;
  final String reason;
  final int totalRefundCentavos;
  final int cashRefundCentavos;
  final int creditReversedCentavos;
  final DateTime createdAt;

  const SaleReturnRecord({
    required this.id,
    required this.saleId,
    this.customerId,
    required this.reason,
    required this.totalRefundCentavos,
    required this.cashRefundCentavos,
    required this.creditReversedCentavos,
    required this.createdAt,
  });
}
