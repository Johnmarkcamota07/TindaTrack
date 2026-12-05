import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/core/utils/money_utils.dart';

void main() {
  group('MoneyUtils', () {
    group('formatCents', () {
      test('formats zero correctly', () {
        expect(MoneyUtils.formatCents(0), 'PHP 0.00');
      });

      test('formats positive cents correctly', () {
        expect(MoneyUtils.formatCents(100), 'PHP 1.00');
        expect(MoneyUtils.formatCents(1550), 'PHP 15.50');
        expect(MoneyUtils.formatCents(10000), 'PHP 100.00');
        expect(MoneyUtils.formatCents(123456), 'PHP 1,234.56');
      });

      test('formats negative cents correctly', () {
        expect(MoneyUtils.formatCents(-100), '-PHP 1.00');
        expect(MoneyUtils.formatCents(-1550), '-PHP 15.50');
      });

      test('handles centavo padding correctly', () {
        expect(MoneyUtils.formatCents(105), 'PHP 1.05');
        expect(MoneyUtils.formatCents(110), 'PHP 1.10');
        expect(MoneyUtils.formatCents(1), 'PHP 0.01');
        expect(MoneyUtils.formatCents(10), 'PHP 0.10');
      });
    });

    group('parseToCents', () {
      test('parses peso string with symbol', () {
        expect(MoneyUtils.parseToCents('₱15.50'), 1550);
        expect(MoneyUtils.parseToCents('₱100.00'), 10000);
        expect(MoneyUtils.parseToCents('₱0.50'), 50);
      });

      test('parses plain number string', () {
        expect(MoneyUtils.parseToCents('15.50'), 1550);
        expect(MoneyUtils.parseToCents('100'), 10000);
        expect(MoneyUtils.parseToCents('0.01'), 1);
      });

      test('parses negative values', () {
        expect(MoneyUtils.parseToCents('-15.50'), -1550);
        expect(MoneyUtils.parseToCents('-₱100'), -10000);
      });

      test('handles integer-only strings', () {
        expect(MoneyUtils.parseToCents('15'), 1500);
        expect(MoneyUtils.parseToCents('100'), 10000);
      });

      test('handles single decimal digit (pads)', () {
        expect(MoneyUtils.parseToCents('15.5'), 1550);
        expect(MoneyUtils.parseToCents('10.1'), 1010);
      });

      test('normalizes leading decimal and rounds extra cent digits', () {
        expect(MoneyUtils.parseToCents('.50'), 50);
        expect(MoneyUtils.parseToCents('-.50'), -50);
        expect(MoneyUtils.parseToCents('15.999'), 1600);
      });
    });

    group('arithmetic operations', () {
      test('add works correctly', () {
        expect(MoneyUtils.add(1000, 500), 1500);
        expect(MoneyUtils.add(-100, 200), 100);
        expect(MoneyUtils.add(0, 0), 0);
      });

      test('subtract works correctly', () {
        expect(MoneyUtils.subtract(1500, 500), 1000);
        expect(MoneyUtils.subtract(100, 200), -100);
      });

      test('multiply works correctly', () {
        expect(MoneyUtils.multiply(150, 3), 450);
        expect(MoneyUtils.multiply(1000, 0), 0);
        expect(MoneyUtils.multiply(-50, 2), -100);
      });

      test('percentage works correctly', () {
        expect(MoneyUtils.percentage(10000, 10), 1000); // 10% of ₱100 = ₱10
        expect(
          MoneyUtils.percentage(1550, 5),
          77,
        ); // 5% of ₱15.50 = ₱0.77 (truncated)
      });
    });

    group('utility functions', () {
      test('isZero works correctly', () {
        expect(MoneyUtils.isZero(0), true);
        expect(MoneyUtils.isZero(1), false);
        expect(MoneyUtils.isZero(-1), false);
      });

      test('isNegative works correctly', () {
        expect(MoneyUtils.isNegative(-1), true);
        expect(MoneyUtils.isNegative(0), false);
        expect(MoneyUtils.isNegative(1), false);
      });
    });
  });
}
