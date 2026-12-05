class IntegrityIssue {
  const IntegrityIssue({required this.productName, required this.message});

  final String productName;
  final String message;

  @override
  String toString() => '$productName: $message';
}

class IntegrityReport {
  const IntegrityReport({required this.productsChecked, required this.issues});

  final int productsChecked;
  final List<IntegrityIssue> issues;

  bool get isHealthy => issues.isEmpty;
}
