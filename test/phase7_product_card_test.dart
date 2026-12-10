import 'package:feedtrack_fluttermobile/app/feed_product_card.dart';
import 'package:feedtrack_fluttermobile/app/feedtrack_ui.dart';
import 'package:feedtrack_fluttermobile/app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const product = 'High-Density Lactating Cow and Goat Ration for Farm Use';
  const rate = '₱98,765,432.10 per 50 kg sack';
  const configurations = [
    (Size(320, 568), 1.0, 1),
    (Size(360, 800), 1.0, 2),
    (Size(393, 852), 1.0, 2),
    (Size(414, 896), 1.0, 2),
    (Size(800, 1100), 1.0, 3),
    (Size(320, 568), 2.0, 1),
    (Size(740, 360), 1.6, 2),
  ];

  for (final (size, scale, expectedColumns) in configurations) {
    testWidgets('product prices and actions fit $size at $scale text scale', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var selections = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: LayoutBuilder(
              builder: (context, constraints) {
                final columns = FeedProductCard.columns(
                  constraints.maxWidth - 32,
                  MediaQuery.textScalerOf(context),
                );
                expect(columns, expectedColumns);
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      spacing: 12,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (int i = 0; i < columns; i++)
                          Expanded(
                            child: FeedProductCard(
                              name: product,
                              image: const Icon(Icons.inventory_2_outlined),
                              metadata: 'Cow and Goat · High Density',
                              prices: const ['₱985.75 per kg', rate],
                              stock: '12.50 sacks in stock',
                              status: const FeedTrackStatusBadge('in_stock'),
                              onOpen: () => selections++,
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(product), findsNWidgets(expectedColumns));
      expect(find.text(rate), findsNWidgets(expectedColumns));
      final button = find.widgetWithText(TextButton, 'View Product').first;
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.tap(button);
      expect(selections, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
