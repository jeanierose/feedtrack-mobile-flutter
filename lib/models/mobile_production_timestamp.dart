final _timestamp = RegExp(
  r'^(\d{4}-\d{2}-\d{2})T(\d{2}):(\d{2}):(\d{2})([+-])(\d{2}):(\d{2})$',
);
final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');

String _two(int value) => value.toString().padLeft(2, '0');

String formatProductionDate(DateTime date) {
  if (date.year < 1 || date.year > 9999) {
    throw const FormatException('Invalid production date.');
  }
  return '${date.year.toString().padLeft(4, '0')}-${_two(date.month)}-${_two(date.day)}';
}

DateTime parseProductionDate(String value) {
  final date = DateTime.tryParse('${value}T00:00:00Z');
  if (!_date.hasMatch(value) ||
      date == null ||
      formatProductionDate(date) != value) {
    throw const FormatException('Invalid production date.');
  }
  return date;
}

String formatProductionDeviceTimestamp(DateTime value) {
  final time = value.toUtc();
  return '${formatProductionDate(time)}T${_two(time.hour)}:${_two(time.minute)}:${_two(time.second)}+00:00';
}

DateTime parseProductionDeviceTimestamp(String value) {
  final match = _timestamp.firstMatch(value);
  if (match == null || value.length != 25) {
    throw const FormatException('Invalid production device timestamp.');
  }
  parseProductionDate(match[1]!);
  if (int.parse(match[2]!) >= 24 ||
      int.parse(match[3]!) >= 60 ||
      int.parse(match[4]!) >= 60 ||
      int.parse(match[6]!) >= 24 ||
      int.parse(match[7]!) >= 60) {
    throw const FormatException('Invalid production device timestamp.');
  }
  return DateTime.parse(value).toUtc();
}
