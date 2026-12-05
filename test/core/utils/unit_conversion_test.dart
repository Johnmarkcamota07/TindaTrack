import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/core/errors/store_exception.dart';
import 'package:tindatrack/core/utils/unit_conversion.dart';

void main() {
  group('UnitConversion.toBase', () {
    test('5 boxes of 12 is 60 pieces (TC-10)', () {
      expect(UnitConversion.toBase(5, 12), 60);
    });

    test('a ratio of 1 leaves the quantity unchanged', () {
      expect(UnitConversion.toBase(7, 1), 7);
    });

    test('negative adjustments convert too', () {
      expect(UnitConversion.toBase(-2, 12), -24);
    });

    test('zero stays zero', () {
      expect(UnitConversion.toBase(0, 12), 0);
    });

    test('rejects an invalid ratio', () {
      expect(() => UnitConversion.toBase(1, 0), throwsA(isA<StoreException>()));
      expect(() => UnitConversion.toBase(1, -3), throwsA(isA<StoreException>()));
      expect(
        () => UnitConversion.toBase(1, UnitConversion.maxRatio + 1),
        throwsA(isA<StoreException>()),
      );
    });

    test('rejects absurdly large quantities', () {
      expect(
        () => UnitConversion.toBase(UnitConversion.maxQuantity + 1, 1),
        throwsA(isA<StoreException>()),
      );
      expect(
        () => UnitConversion.toBase(UnitConversion.maxQuantity, UnitConversion.maxRatio),
        throwsA(isA<StoreException>()),
      );
    });
  });
}
