import 'package:flutter_test/flutter_test.dart';
import 'package:somiti_mobile/core/money.dart';
import 'package:somiti_mobile/core/phone.dart';

void main() {
  group('formatBdt', () {
    test('uses South Asian grouping', () {
      expect(formatBdt(12500000), '৳ 1,25,000.00');
      expect(formatBdt(150000000), '৳ 15,00,000.00');
      expect(formatBdt(204000), '৳ 2,040.00');
      expect(formatBdt(99), '৳ 0.99');
    });

    test('handles negatives and no-decimals', () {
      expect(formatBdt(-5050), '-৳ 50.50');
      expect(formatBdt(100000, decimals: false), '৳ 1,000');
    });
  });

  group('parseBdtToPaisa', () {
    test('parses without floating point', () {
      expect(parseBdtToPaisa('2040'), 204000);
      expect(parseBdtToPaisa('2,040.5'), 204050);
      expect(parseBdtToPaisa('0.07'), 7);
    });

    test('rejects bad input', () {
      expect(parseBdtToPaisa(''), isNull);
      expect(parseBdtToPaisa('12.345'), isNull);
      expect(parseBdtToPaisa('-5'), isNull);
      expect(parseBdtToPaisa('abc'), isNull);
    });

    test('round-trips with paisaToInput', () {
      for (final p in [0, 1, 99, 100, 204000, 204050]) {
        expect(parseBdtToPaisa(paisaToInput(p)), p);
      }
    });
  });

  group('normalizeBdPhone', () {
    test('accepts local and international forms', () {
      expect(normalizeBdPhone('01711000001'), '+8801711000001');
      expect(normalizeBdPhone('+880 1711-000001'), '+8801711000001');
      expect(normalizeBdPhone('8801711000001'), '+8801711000001');
    });

    test('rejects invalid numbers', () {
      expect(normalizeBdPhone('01211000001'), isNull);
      expect(normalizeBdPhone('0171100000'), isNull);
    });
  });
}
