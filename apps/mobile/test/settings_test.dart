import 'package:flutter_test/flutter_test.dart';
import 'package:somiti_mobile/data/models.dart';

void main() {
  group('PaymentCharge (integer paisa, configured in settings)', () {
    test('percentage: 2% of ৳2,000 = ৳40', () {
      expect(const PaymentCharge(bps: 200).compute(200000, 2), 4000);
    });

    test('rounds half up without floating point', () {
      // 1.85% of ৳1,234.50 = ৳22.83825 → ৳22.84
      expect(const PaymentCharge(bps: 185).compute(123450, 1), 2284);
    });

    test('minimum and maximum clamp the charge', () {
      const c = PaymentCharge(bps: 100, min: 1000, max: 5000);
      expect(c.compute(50000, 1), 1000); // 1% of ৳500 = ৳5 → min ৳10
      expect(c.compute(1000000, 1), 5000); // 1% of ৳10,000 = ৳100 → max ৳50
    });

    test('fixed and per-account parts add up', () {
      expect(const PaymentCharge(fixed: 2000, perAccount: 500).compute(300000, 3), 3500);
    });

    test('nothing due means no charge', () {
      expect(const PaymentCharge(fixed: 2000, min: 1000).compute(0, 2), 0);
    });

    test('round-trips through Firestore JSON', () {
      const c = PaymentCharge(bps: 185, fixed: 100, perAccount: 0, min: 1000, max: 9000);
      final back = PaymentCharge.fromJson(c.toJson());
      expect(back.compute(200000, 2), c.compute(200000, 2));
      expect(back.max, 9000);
    });

    test('a payment method without a charge entry is free', () {
      final m = PaymentMethodConfig.fromJson({'method': 'CASH', 'enabled': true});
      expect(m.charge.isFree, isTrue);
      expect(m.charge.label, isNull);
    });
  });

  test('bpsToPercent', () {
    expect(bpsToPercent(200), '2%');
    expect(bpsToPercent(185), '1.85%');
    expect(bpsToPercent(150), '1.5%');
    expect(bpsToPercent(5), '0.05%');
  });

  test('society totals are hidden unless the president enables them', () {
    final s = PublicSettings.fromJson({
      'org': {'name': 'X'},
      'paymentMethods': <Map<String, dynamic>>[],
      'allowPartialPayment': true,
    });
    expect(s.visibility.totalSavings, isFalse);
    expect(s.visibility.totalDps, isFalse);
    expect(s.visibility.totalMemberDeposits, isFalse);
    expect(s.visibility.totalMembers, isFalse);
  });
}
