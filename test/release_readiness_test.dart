import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('README documents FeedTrack API configuration', () {
    final readme = File('README.md').readAsStringSync();

    expect(readme, contains('FeedTrack Mobile'));
    expect(readme, contains('FEEDTRACK_API_BASE_URL'));
    expect(readme, contains('flutter run --dart-define'));
  });

  test('mobile handoff documents working flows and remaining limitations', () {
    final handoff = File('MOBILE_HANDOFF.md').readAsStringSync();

    expect(handoff, contains('Working Flows'));
    expect(handoff, contains('Known Limitations'));
    expect(handoff, contains('flutter analyze'));
    expect(handoff, contains('flutter test'));
  });

  test('mobile screens do not ship obvious sample customer placeholders', () {
    final screenFiles = Directory('lib/screens')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    final source = screenFiles
        .map((file) => file.readAsStringSync())
        .join('\n');

    expect(source, isNot(contains('AgriFarm Co.')));
    expect(source, isNot(contains('Juan Dela Cruz')));
    expect(source, isNot(contains('Maria Clara')));
    expect(source, isNot(contains('ORD-2054')));
  });
}
