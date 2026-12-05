import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

class MoneyUtils {
  static const currencyPreferenceKey = 'tindatrack_currency_symbol_v1';
  static String currencySymbol = '₱';
  static final ValueNotifier<String> currencySymbolListenable =
      ValueNotifier<String>(currencySymbol);

  static void setCurrencySymbol(String symbol) {
    if (!const {'₱', r'$', '€', '£', '¥', '₹'}.contains(symbol)) {
      throw ArgumentError.value(
        symbol,
        'symbol',
        'Unsupported currency symbol.',
      );
    }
    currencySymbol = symbol;
    currencySymbolListenable.value = symbol;
  }

  /// The app can inherit decorative system fonts that omit the peso glyph.
  /// Use the unambiguous ISO code for displayed values in that case.
  static String get displayCurrencySymbol =>
      currencySymbol == '₱' ? 'PHP ' : currencySymbol;

  /// Formats report quantities with stable thousands separators.
  static String formatNumber(num value, {int decimalDigits = 0}) {
    final fraction = decimalDigits == 0
        ? ''
        : '.${List.filled(decimalDigits, '0').join()}';
    final formatter = NumberFormat('#,##0$fraction', 'en_US');
    return formatter.format(value);
  }

  /// Format cents (minor units) with the selected currency marker.
  static String formatCents(int cents) {
    final isNegative = cents < 0;
    final absCents = cents.abs();
    final pesos = absCents ~/ 100;
    final centavos = absCents % 100;
    final sign = isNegative ? '-' : '';
    final groupedPesos = formatNumber(pesos);
    return '$sign$displayCurrencySymbol$groupedPesos.${centavos.toString().padLeft(2, '0')}';
  }

  /// Format cents using NumberFormat for proper locale handling
  static String formatCentsLocale(int cents) {
    return formatCents(cents);
  }

  /// Parse a currency string (e.g., "PHP 15.50", "15.50", "15") to cents.
  static int parseToCents(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'[₱$€£¥₹]'), '')
        .replaceAll(RegExp(r'PHP', caseSensitive: false), '')
        .replaceAll(',', '')
        .replaceAll(' ', '')
        .trim();

    if (cleaned.isEmpty) return 0;
    if (!RegExp(r'^-?\d*(\.\d*)?$').hasMatch(cleaned) ||
        cleaned == '-' ||
        cleaned == '.') {
      throw FormatException('Invalid money amount', input);
    }

    // Check if it's already an integer (no decimal)
    if (!cleaned.contains('.')) {
      return int.parse(cleaned) * 100;
    }

    final isNegative = cleaned.startsWith('-');
    final unsigned = isNegative ? cleaned.substring(1) : cleaned;
    final parts = unsigned.split('.');
    final pesos = int.parse(parts[0].isEmpty ? '0' : parts[0]);
    final fraction = parts.length > 1 ? parts[1] : '';
    final centavos = int.parse(fraction.padRight(2, '0').substring(0, 2));
    var totalCents = pesos * 100 + centavos;
    if (fraction.length > 2 && int.parse(fraction[2]) >= 5) totalCents++;
    return isNegative ? -totalCents : totalCents;
  }

  /// Add two cent amounts safely
  static int add(int a, int b) => a + b;

  /// Subtract b from a safely
  static int subtract(int a, int b) => a - b;

  /// Multiply cents by quantity
  static int multiply(int cents, int quantity) => cents * quantity;

  /// Calculate percentage of cents (e.g., for tax or discount)
  static int percentage(int cents, int percent) => (cents * percent) ~/ 100;

  /// Format for compact display (e.g., "₱1.2K")
  static String formatCompact(int cents) {
    final pesos = cents.abs() ~/ 100;
    if (pesos < 1000) return formatCents(cents);
    const scales = <int>[1000000000000, 1000000000, 1000000, 1000];
    const suffixes = <String>['T', 'B', 'M', 'K'];
    final index = scales.indexWhere((scale) => pesos >= scale);
    final scale = scales[index];
    final roundedTenths = (pesos * 10 + scale ~/ 2) ~/ scale;
    final amount = roundedTenths % 10 == 0
        ? '${roundedTenths ~/ 10}'
        : '${roundedTenths ~/ 10}.${roundedTenths % 10}';
    return '${cents < 0 ? '-' : ''}$displayCurrencySymbol$amount${suffixes[index]}';
  }

  /// Check if amount is zero
  static bool isZero(int cents) => cents == 0;

  /// Check if amount is negative
  static bool isNegative(int cents) => cents < 0;
}
