import 'package:flutter/material.dart';

import 'theme.dart';

class FeedProductCard extends StatelessWidget {
  const FeedProductCard({
    required this.name,
    required this.image,
    required this.metadata,
    required this.prices,
    required this.stock,
    this.status,
    this.onOpen,
    this.actionLabel = 'View Product',
    this.trailingAction,
    super.key,
  });

  final String name;
  final Widget image;
  final String metadata;
  final List<String> prices;
  final String stock;
  final Widget? status;
  final VoidCallback? onOpen;
  final String actionLabel;
  final Widget? trailingAction;

  static int columns(double width, TextScaler scaler) {
    final scale = scaler.scale(14) / 14;
    if (width >= 660 * scale) return 3;
    if (width >= 324 * scale) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shape = RoundedRectangleBorder(
      side: BorderSide(color: theme.colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
    );
    return Card(
      color: AppTheme.platinum,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 92,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppTheme.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: image,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (metadata.isNotEmpty)
                    Text(metadata, style: theme.textTheme.bodySmall),
                  Text(
                    name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: AppTheme.darkTeal,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final (index, price) in prices.indexed)
                    Text(
                      price,
                      style:
                          (index == 0
                                  ? theme.textTheme.titleSmall
                                  : theme.textTheme.bodySmall)
                              ?.copyWith(color: AppTheme.blackForest),
                    ),
                  const SizedBox(height: 8),
                  Text(stock, style: theme.textTheme.bodySmall),
                  if (status case final badge?) ...[
                    const SizedBox(height: 4),
                    Align(alignment: Alignment.centerLeft, child: badge),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Divider(height: 1),
          TextButton(onPressed: onOpen, child: Text(actionLabel)),
          ?trailingAction,
        ],
      ),
    );
  }
}
