import 'package:flutter/material.dart';

import 'cashier_amounts.dart';

enum ReportPeriod {
  daily('Daily'),
  weekly('Weekly'),
  monthly('Monthly'),
  quarterly('Quarterly'),
  yearly('Yearly'),
  custom('Custom Date Range');

  const ReportPeriod(this.label);

  final String label;

  Map<String, String> query(DateTime date, [DateTime? end]) {
    String day(DateTime value) => value.toIso8601String().substring(0, 10);

    return {
      'period': name,
      ...switch (this) {
        daily => {'date': day(date)},
        weekly => {
          'week_start': day(date.subtract(Duration(days: date.weekday - 1))),
        },
        monthly => {'month': day(date).substring(0, 7)},
        quarterly => {'quarter': '${date.year}-Q${(date.month - 1) ~/ 3 + 1}'},
        yearly => {'year': date.year.toString()},
        custom => {'start_date': day(date), 'end_date': day(end!)},
      },
    };
  }

  Future<Map<String, String>?> select(BuildContext context) async {
    final businessDate = CashierAmounts.businessDate(DateTime.now());
    final today = DateUtils.dateOnly(businessDate);
    final first = DateTime(1900);
    final last = DateTime(today.year + 5, 12, 31);
    if (this == custom) {
      final range = await showDateRangePicker(
        context: context,
        currentDate: today,
        firstDate: first,
        lastDate: last,
        helpText: 'Select inclusive report dates (PHT)',
      );
      return range == null ? null : query(range.start, range.end);
    }
    final anchor = await showDatePicker(
      context: context,
      initialDate: today,
      currentDate: today,
      firstDate: first,
      lastDate: last,
      helpText: 'Select a date in the ${label.toLowerCase()} period (PHT)',
    );
    return anchor == null ? null : query(anchor);
  }
}
