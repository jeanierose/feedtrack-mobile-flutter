import 'package:feedtrack_fluttermobile/models/report_period.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('creates canonical period queries from Philippine calendar dates', () {
    final anchor = DateTime(2026, 10, 4);
    expect(ReportPeriod.daily.query(anchor), {
      'period': 'daily',
      'date': '2026-10-04',
    });
    expect(ReportPeriod.weekly.query(anchor), {
      'period': 'weekly',
      'week_start': '2026-09-28',
    });
    expect(ReportPeriod.monthly.query(anchor), {
      'period': 'monthly',
      'month': '2026-10',
    });
    expect(ReportPeriod.quarterly.query(anchor), {
      'period': 'quarterly',
      'quarter': '2026-Q4',
    });
    expect(ReportPeriod.yearly.query(anchor), {
      'period': 'yearly',
      'year': '2026',
    });
    expect(ReportPeriod.custom.query(anchor, DateTime(2026, 11, 1)), {
      'period': 'custom',
      'start_date': '2026-10-04',
      'end_date': '2026-11-01',
    });
  });
}
