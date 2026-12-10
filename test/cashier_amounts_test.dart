import 'package:feedtrack_fluttermobile/models/cashier_amounts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cash and quantities reject negatives or more than two decimals', () {
    for (final invalid in ['', '.', '-1', '1e3', '0.001', 'NaN', '100000000']) {
      expect(CashierAmounts.parse(invalid), isNull, reason: invalid);
    }
    expect(CashierAmounts.parse('.50'), 50);
    expect(CashierAmounts.parse('0.30'), 30);
    expect(CashierAmounts.parse('99999999.99'), CashierAmounts.max);
  });

  test(
    'fractional lines truncate exactly like Laravel and cash change is exact',
    () {
      final line = CashierAmounts.lineTotal(1999, 175);
      expect(line, 3498);
      expect(CashierAmounts.money(4001 - line), 'PHP 5.03');
      expect(CashierAmounts.money(150000 - 132500), 'PHP 175.00');
      expect(CashierAmounts.money(132500), 'PHP 1,325.00');
      expect(
        CashierAmounts.lineTotal(CashierAmounts.max, CashierAmounts.max),
        greaterThan(CashierAmounts.max),
      );
    },
  );

  test('sale date uses the Philippine business day across UTC midnight', () {
    final date = CashierAmounts.businessDate(
      DateTime.utc(2026, 11, 24, 16, 30),
    );
    expect(date.toIso8601String().split('T').first, '2026-11-25');
  });
}
