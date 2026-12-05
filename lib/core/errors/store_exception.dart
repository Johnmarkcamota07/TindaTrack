/// A business-rule failure with a message that is safe to show the owner.
class StoreException implements Exception {
  const StoreException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ProductInUseException extends StoreException {
  const ProductInUseException(super.message);
}
