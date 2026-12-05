import 'package:equatable/equatable.dart';

class Inventory extends Equatable {
  final int productId;
  final int currentStockQuantity;
  final int lastRestockQuantity;
  final int reorderLevel;
  final DateTime updatedAt;

  const Inventory({
    required this.productId,
    this.currentStockQuantity = 0,
    this.lastRestockQuantity = 0,
    this.reorderLevel = 5,
    required this.updatedAt,
  }) : assert(reorderLevel >= 0, 'Reorder level cannot be negative.');

  Inventory copyWith({
    int? productId,
    int? currentStockQuantity,
    int? lastRestockQuantity,
    int? reorderLevel,
    DateTime? updatedAt,
  }) {
    return Inventory(
      productId: productId ?? this.productId,
      currentStockQuantity: currentStockQuantity ?? this.currentStockQuantity,
      lastRestockQuantity: lastRestockQuantity ?? this.lastRestockQuantity,
      reorderLevel: reorderLevel ?? this.reorderLevel,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    productId,
    currentStockQuantity,
    lastRestockQuantity,
    reorderLevel,
    updatedAt,
  ];

  bool get isLowStock => currentStockQuantity <= reorderLevel;

  bool get isOutOfStock => currentStockQuantity <= 0;

  /// Returns the stock status based on current stock and the given [reorderLevel].
  /// Returns 'OUT OF STOCK' if current stock is 0 or less.
  /// Returns 'LOW STOCK' if current stock is at or below reorder level (but > 0).
  /// Returns 'IN STOCK' if current stock is above reorder level.
  String stockStatus(int reorderLevel) {
    if (currentStockQuantity <= 0) return 'OUT OF STOCK';
    if (currentStockQuantity <= reorderLevel) return 'LOW STOCK';
    return 'IN STOCK';
  }

  Map<String, Object?> toMap() {
    return {
      'product_id': productId,
      'current_stock_quantity': currentStockQuantity,
      'last_restock_quantity': lastRestockQuantity,
      'reorder_level': reorderLevel,
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  static Inventory fromMap(Map<String, Object?> map) {
    return Inventory(
      productId: map['product_id'] as int,
      currentStockQuantity: map['current_stock_quantity'] as int,
      lastRestockQuantity: map['last_restock_quantity'] as int,
      reorderLevel: map['reorder_level'] as int,
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

enum StockMovementType { restock, sale, return_, adjustment }

class StockMovement extends Equatable {
  final int? id;
  final int productId;
  final StockMovementType movementType;
  final int quantity;
  final int? referenceQuantity;
  final String? notes;
  final DateTime createdAt;

  const StockMovement({
    this.id,
    required this.productId,
    required this.movementType,
    required this.quantity,
    this.referenceQuantity,
    this.notes,
    required this.createdAt,
  });

  @override
  List<Object?> get props => [
    id,
    productId,
    movementType,
    quantity,
    referenceQuantity,
    notes,
    createdAt,
  ];

  String get typeLabel {
    switch (movementType) {
      case StockMovementType.restock:
        return 'Restock';
      case StockMovementType.sale:
        return 'Sale';
      case StockMovementType.return_:
        return 'Return';
      case StockMovementType.adjustment:
        return 'Adjustment';
    }
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'product_id': productId,
      'movement_type': movementType.name,
      'quantity': quantity,
      'reference_quantity': referenceQuantity,
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
    };
  }

  static StockMovement fromMap(Map<String, Object?> map) {
    return StockMovement(
      id: map['id'] as int?,
      productId: map['product_id'] as int,
      movementType: StockMovementType.values.byName(map['movement_type'] as String),
      quantity: map['quantity'] as int,
      referenceQuantity: map['reference_quantity'] as int?,
      notes: map['notes'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
