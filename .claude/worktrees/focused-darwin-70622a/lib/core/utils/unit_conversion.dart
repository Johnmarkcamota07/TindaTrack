import '../errors/store_exception.dart';

/// Converts quantities entered in a purchase/adjustment unit (e.g. "box")
/// into the product's base unit (e.g. "piece"). Pure and database-free so it
/// can be tested on its own.
class UnitConversion {
  UnitConversion._();

  /// Largest quantity a person may type in one entry.
  static const int maxQuantity = 1000000;

  /// Largest number of base units one unit may contain.
  static const int maxRatio = 100000;

  /// Largest resulting base-unit change for one entry.
  static const int maxBaseQuantity = 10000000;

  /// [enteredQuantity] may be negative (stock adjustments).
  static int toBase(int enteredQuantity, int baseQtyPerUnit) {
    if (baseQtyPerUnit < 1 || baseQtyPerUnit > maxRatio) {
      throw const StoreException('Unit size must be between 1 and $maxRatio.');
    }
    if (enteredQuantity.abs() > maxQuantity) {
      throw const StoreException('Quantity is too large (maximum $maxQuantity).');
    }
    final base = enteredQuantity * baseQtyPerUnit;
    if (base.abs() > maxBaseQuantity) {
      throw const StoreException('That quantity is too large.');
    }
    return base;
  }
}
