import 'package:equatable/equatable.dart';
import 'dart:typed_data';
import '../../core/utils/money_utils.dart';

enum UnitType { piece, pack, box }

class Product extends Equatable {
  final int? id;
  final String? barcode;
  final String name;
  final String category;
  final int costPriceCents;
  final int sellingPriceCents;
  final UnitType unitType;
  final bool isActive;
  final DateTime createdAt;
  final int reorderLevel;
  final Uint8List? imageBytes;

  const Product({
    this.id,
    this.barcode,
    required this.name,
    required this.category,
    required this.costPriceCents,
    required this.sellingPriceCents,
    this.unitType = UnitType.piece,
    this.isActive = true,
    required this.createdAt,
    this.reorderLevel = 5,
    this.imageBytes,
  }) : assert(reorderLevel >= 0, 'Reorder level cannot be negative.');

  Product copyWith({
    int? id,
    String? barcode,
    String? name,
    String? category,
    int? costPriceCents,
    int? sellingPriceCents,
    UnitType? unitType,
    bool? isActive,
    DateTime? createdAt,
    int? reorderLevel,
    bool clearBarcode = false,
    bool clearImageBytes = false,
    Uint8List? imageBytes,
  }) {
    return Product(
      id: id ?? this.id,
      barcode: clearBarcode ? null : (barcode ?? this.barcode),
      name: name ?? this.name,
      category: category ?? this.category,
      costPriceCents: costPriceCents ?? this.costPriceCents,
      sellingPriceCents: sellingPriceCents ?? this.sellingPriceCents,
      unitType: unitType ?? this.unitType,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      reorderLevel: reorderLevel ?? this.reorderLevel,
      imageBytes: clearImageBytes ? null : (imageBytes ?? this.imageBytes),
    );
  }

  @override
  List<Object?> get props => [
    id,
    barcode,
    name,
    category,
    costPriceCents,
    sellingPriceCents,
    unitType,
    isActive,
    createdAt,
    reorderLevel,
  ];

  String get formattedCostPrice => MoneyUtils.formatCents(costPriceCents);
  String get formattedSellingPrice => MoneyUtils.formatCents(sellingPriceCents);
  int get profitPerUnitCents => sellingPriceCents - costPriceCents;
  String get formattedProfit => MoneyUtils.formatCents(profitPerUnitCents);

  /// Returns true if the given [quantity] is at or below the product's reorder level.
  bool isLowStock(int quantity) => quantity <= reorderLevel;

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'barcode': barcode,
      'name': name,
      'category': category,
      'cost_price_cents': costPriceCents,
      'selling_price_cents': sellingPriceCents,
      'unit_type': unitType.name,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
      'reorder_level': reorderLevel,
      'image_bytes': imageBytes,
    };
  }

  static Product fromMap(Map<String, Object?> map) {
    return Product(
      id: map['id'] as int?,
      barcode: map['barcode'] as String?,
      name: map['name'] as String,
      category: map['category'] as String,
      costPriceCents: map['cost_price_cents'] as int,
      sellingPriceCents: map['selling_price_cents'] as int,
      unitType: UnitType.values.byName(map['unit_type'] as String),
      isActive: (map['is_active'] as int) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
      reorderLevel: map['reorder_level'] as int,
      imageBytes: map['image_bytes'] as Uint8List?,
    );
  }
}
