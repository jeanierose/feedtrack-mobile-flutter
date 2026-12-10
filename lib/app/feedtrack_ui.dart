import 'package:flutter/material.dart';

import '../models/dashboard_summary.dart';
import '../models/order_summary.dart';
import 'theme.dart';

class FeedTrackSurface extends StatelessWidget {
  const FeedTrackSurface({
    required this.child,
    this.padding = const EdgeInsets.all(AppTheme.pageInset),
    this.color,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Padding(padding: padding, child: child),
  );
}

class FeedTrackAmountRow extends StatelessWidget {
  const FeedTrackAmountRow(
    this.label,
    this.amount, {
    this.emphasized = false,
    super.key,
  });

  final String label;
  final String amount;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        Text(label, style: emphasized ? text.titleMedium : text.bodyMedium),
        Text(
          amount,
          style: (emphasized ? text.titleLarge : text.bodyLarge)?.copyWith(
            color: AppTheme.blackForest,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

String feedTrackMoney(num amount) {
  final parts = amount.abs().toStringAsFixed(2).split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '${amount < 0 ? '-' : ''}₱$whole.${parts.last}';
}

String feedTrackStatusLabel(String value) {
  final words = value
      .trim()
      .split(RegExp(r'[_\s-]+'))
      .where((word) => word.isNotEmpty);
  if (words.isEmpty) return 'Unavailable';
  return words
      .map(
        (word) =>
            word == 'for' ? word : word[0].toUpperCase() + word.substring(1),
      )
      .join(' ');
}

class FeedTrackStatusBadge extends StatelessWidget {
  const FeedTrackStatusBadge(
    this.status, {
    this.label,
    this.displayText,
    super.key,
  });

  final String status;
  final String? label;
  final String? displayText;

  @override
  Widget build(BuildContext context) {
    final code = status.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
    final (foreground, background) = switch (code) {
      'pending' ||
      'low_stock' ||
      'review' => (const Color(0xFF854600), const Color(0xFFFFF1D7)),
      'approved' => (const Color(0xFF184B94), const Color(0xFFE8F1FF)),
      'processing' ||
      'preparing' => (const Color(0xFF41378D), const Color(0xFFEFEDFF)),
      'ready_for_dispatch' || 'awaiting_confirmation' => (
        const Color(0xFF005C61),
        const Color(0xFFE1F5F3),
      ),
      'paid' ||
      'in_stock' ||
      'available' => (const Color(0xFF185B26), const Color(0xFFE7F4E7)),
      'delivered' || 'completed' || 'completed_with_wastage' => (
        AppTheme.blackForest,
        const Color(0xFFDDF3E8),
      ),
      'rejected' ||
      'failed' ||
      'error' ||
      'out_of_stock' ||
      'no_stock' => (const Color(0xFF9F2020), const Color(0xFFFFE9E9)),
      _ => (const Color(0xFF454C55), AppTheme.mutedSurface),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          [?label, displayText ?? feedTrackStatusLabel(status)].join(' · '),
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

List<Widget> feedTrackOrderBadges(OrderSummary order) => [
  FeedTrackStatusBadge(order.orderStatus, label: 'Approval'),
  FeedTrackStatusBadge(
    order.isPaid ? 'paid' : order.effectivePaymentStatus,
    label: 'Payment',
    displayText: order.isPaid ? null : order.paymentStatusLabel,
  ),
  FeedTrackStatusBadge(order.deliveryLabel, label: 'Delivery'),
];

class FeedTrackRecordCard extends StatelessWidget {
  const FeedTrackRecordCard({
    required this.title,
    this.subtitle,
    this.value,
    this.statuses = const [],
    this.onDetails,
    this.onTap,
    this.detailsLabel = 'View Details',
    this.actions = const [],
    this.leading,
    super.key,
  });

  final String title;
  final String? subtitle;
  final String? value;
  final List<Widget> statuses;
  final VoidCallback? onDetails;
  final VoidCallback? onTap;
  final String detailsLabel;
  final List<Widget> actions;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final compact = onTap != null;
    final shape = RoundedRectangleBorder(
      side: BorderSide(color: theme.colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: AppTheme.cardGap),
      elevation: 0,
      shape: shape,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        child: Padding(
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
              : const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 10)],
                  Expanded(
                    child: Text(
                      title,
                      style:
                          (compact
                                  ? theme.textTheme.titleSmall
                                  : theme.textTheme.titleMedium)
                              ?.copyWith(
                                color: AppTheme.darkTeal,
                                fontWeight: compact
                                    ? FontWeight.w700
                                    : FontWeight.w800,
                              ),
                    ),
                  ),
                  if (onTap != null)
                    const Icon(Icons.chevron_right, color: AppTheme.darkTeal),
                ],
              ),
              if (subtitle != null) ...[
                SizedBox(height: compact ? 3 : 5),
                Text(
                  subtitle!,
                  style: compact
                      ? theme.textTheme.bodySmall
                      : theme.textTheme.bodyMedium,
                ),
              ],
              if (value != null) ...[
                SizedBox(height: compact ? 4 : 6),
                Text(
                  value!,
                  style:
                      (compact
                              ? theme.textTheme.titleSmall
                              : theme.textTheme.titleMedium)
                          ?.copyWith(
                            color: AppTheme.blackForest,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                ),
              ],
              if (statuses.isNotEmpty) ...[
                SizedBox(height: compact ? 6 : 10),
                Wrap(spacing: 6, runSpacing: 6, children: statuses),
              ],
              if (onDetails != null || actions.isNotEmpty)
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  children: [
                    ...actions,
                    if (onDetails != null)
                      TextButton(
                        onPressed: onDetails,
                        child: Text(detailsLabel),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class FeedTrackKpiGrid extends StatelessWidget {
  const FeedTrackKpiGrid({required this.values, super.key});
  final List<(String, String)> values;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns = constraints.maxWidth >= 700 * scale
          ? 4
          : constraints.maxWidth >= 300 * scale
          ? 2
          : 1;
      final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final (label, value) in values)
            SizedBox(
              width: width,
              child: FeedTrackKpiCard(label: label, value: value),
            ),
        ],
      );
    },
  );
}

class FeedTrackKpiCard extends StatelessWidget {
  const FeedTrackKpiCard({required this.label, required this.value, super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) =>
      FeedTrackRecordCard(title: label, value: value);
}

class FeedTrackMetrics extends StatelessWidget {
  const FeedTrackMetrics(
    this.title,
    this.rows, {
    required this.format,
    super.key,
  });
  final String title;
  final List<DashboardMetric> rows;
  final String Function(double) format;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: AppTheme.cardGap),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            const Text('No data for this period.')
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(row.label)),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(format(row.value), textAlign: TextAlign.end),
                    ),
                  ],
                ),
              ),
        ],
      ),
    ),
  );
}

class FeedTrackEmptyState extends StatelessWidget {
  const FeedTrackEmptyState(this.message, {this.retry, super.key});
  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => FeedTrackSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(message, textAlign: TextAlign.center),
        if (retry != null)
          TextButton(onPressed: retry, child: const Text('Retry')),
      ],
    ),
  );
}

class FeedTrackDetailDialog extends StatelessWidget {
  const FeedTrackDetailDialog({
    required this.title,
    required this.content,
    this.actions,
    super.key,
  });
  final Widget title;
  final Widget content;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(
      horizontal: AppTheme.pageInset,
      vertical: 24,
    ),
    backgroundColor: AppTheme.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
    ),
    actionsOverflowAlignment: OverflowBarAlignment.end,
    scrollable: true,
    title: DefaultTextStyle.merge(
      style: const TextStyle(
        color: AppTheme.darkTeal,
        fontWeight: FontWeight.w800,
      ),
      child: title,
    ),
    content: SizedBox(width: 420, child: content),
    actions:
        actions ??
        [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
  );
}

Future<bool> feedTrackConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => FeedTrackDetailDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<void> feedTrackResult(
  BuildContext context, {
  required String title,
  required String message,
  bool success = true,
}) => showDialog<void>(
  context: context,
  builder: (context) => FeedTrackDetailDialog(
    title: Text(title),
    content: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          success ? Icons.check_circle_outline : Icons.error_outline,
          color: success
              ? AppTheme.seaGreen
              : Theme.of(context).colorScheme.error,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('OK'),
      ),
    ],
  ),
);
