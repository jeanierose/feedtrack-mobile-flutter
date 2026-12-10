import 'package:feedtrack_fluttermobile/offline/offline_operation.dart';
import 'package:feedtrack_fluttermobile/offline/offline_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (kind, message) in [
    (
      OfflineKind.sale,
      'Sale draft saved locally. Payment and stock are not yet confirmed.',
    ),
    (
      OfflineKind.customerOrder,
      'Order saved locally. It will receive an official reference after server confirmation.',
    ),
    (
      OfflineKind.batch,
      'Production entry saved locally. Pending server confirmation.',
    ),
  ]) {
    testWidgets(
      '${kind.name} shows local draft feedback without a server reference',
      (tester) async {
        final draft = OfflineOperation(
          id: 'local-only',
          kind: kind,
          payload: const {},
          createdAt: DateTime.utc(2026),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showLocalOperation(context, draft),
                  child: const Text('Show draft'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Show draft'));
        await tester.pumpAndSettle();
        expect(find.text(pendingSyncText), findsOneWidget);
        expect(find.text(message), findsOneWidget);
        expect(find.text('View Receipt'), findsNothing);
        expect(draft.serverId, isNull);
      },
    );
  }
}
