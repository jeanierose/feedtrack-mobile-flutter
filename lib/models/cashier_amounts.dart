/// Minor units for cashier previews. Laravel owns the final totals and stock.
abstract final class CashierAmounts {
  static const max = 9999999999; // DECIMAL(10, 2).
  static final _decimal = RegExp(r'^(\d*)(?:\.(\d{0,2}))?$');

  static int? parse(Object? value) {
    final input = value?.toString().trim() ?? '';
    final match = _decimal.firstMatch(input);
    if (match == null || input.isEmpty || input == '.') return null;
    final whole = (match[1] ?? '').replaceFirst(RegExp(r'^0+'), '');
    if (whole.length > 8) return null;
    final units = whole.isEmpty ? 0 : int.parse(whole);
    return units * 100 + int.parse((match[2] ?? '').padRight(2, '0'));
  }

  static int lineTotal(int price, int quantity) {
    // Match Laravel bcmul(..., 2): truncate each line to a centavo.
    final total =
        BigInt.from(price) * BigInt.from(quantity) ~/ BigInt.from(100);
    return total > BigInt.from(max) ? max + 1 : total.toInt();
  }

  static String decimal(int amount) =>
      '${amount ~/ 100}.${(amount % 100).toString().padLeft(2, '0')}';

  static String money(int amount) {
    final fixed = decimal(amount);
    final grouped = fixed
        .split('.')
        .first
        .replaceAllMapped(RegExp(r'\B(?=(?:\d{3})+$)'), (_) => ',');
    return 'PHP $grouped.${fixed.split('.').last}';
  }

  static String quantity(int amount) =>
      amount % 100 == 0 ? '${amount ~/ 100}' : decimal(amount);

  // Asia/Manila is UTC+08:00. Serialize the business date, not the phone zone.
  static DateTime businessDate(DateTime instant) =>
      instant.toUtc().add(const Duration(hours: 8));
}
