import 'package:flutter/material.dart';

import '../../app/feedtrack_ui.dart';
import '../../models/order_summary.dart';
import '../../models/sale_catalog_material.dart';
import '../../services/order_service.dart';
import '../../services/sale_service.dart';
import '../cashier/sale_receipt_dialog.dart';

class OrderDetailsScreen extends StatefulWidget {
  const OrderDetailsScreen({
    required this.orderId,
    required this.service,
    this.actions,
    this.customerView = false,
    super.key,
  });

  final int orderId;
  final OrderService service;
  final bool customerView;
  final Widget Function(OrderSummary order, Future<void> Function() reload)?
  actions;

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  late Future<OrderSummary> _order = widget.service.getOrder(widget.orderId);

  Future<void> _reload() async {
    if (!mounted) return;
    final request = widget.service.getOrder(widget.orderId);
    setState(() {
      _order = request;
    });
    try {
      await request;
    } catch (_) {
      // FutureBuilder presents the request error and offers Retry.
    }
  }

  String _price(double? value) =>
      value == null ? 'Unavailable' : feedTrackMoney(value);

  void _openReceipt() {
    final service = SaleService(apiClient: widget.service.apiClient);
    final orderId = widget.orderId;
    showDialog<void>(
      context: context,
      builder: (_) => SaleReceiptLoader(
        saleId: orderId,
        orderReceipt: true,
        load: () => service.getOrderReceipt(orderId),
        download: () => service.downloadOrderReceipt(orderId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Order Details'),
        actions: [
          IconButton(
            onPressed: _reload,
            tooltip: 'Refresh order details',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<OrderSummary>(
        future: _order,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      snapshot.error?.toString() ??
                          'Order details are unavailable.',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(onPressed: _reload, child: const Text('Retry')),
                  ],
                ),
              ),
            );
          }
          final order = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (widget.customerView && !order.isPaid)
                const Text('Order Summary'),
              Text(
                order.orderNumber,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(order.customerName),
              if (order.orderDate != null) Text(order.orderDate!),
              if (DateTime.tryParse(order.createdAt ?? '')?.toLocal()
                  case final DateTime recorded)
                Text(
                  'Recorded ${MaterialLocalizations.of(context).formatShortDate(recorded)} '
                  '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(recorded))}',
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: feedTrackOrderBadges(order),
              ),
              if (order.deliveredAt case final delivered?)
                Text('Delivered on ${DateTime.parse(delivered).toLocal()}'),
              const Divider(),
              for (final line in order.items)
                FeedTrackRecordCard(
                  title: line.feedName,
                  subtitle: [
                    if (line.rawMaterialId != null)
                      rawMaterialTypeLabel(line.processingType),
                    if (line.optionName case final option?
                        when option != line.feedName)
                      option,
                    '${line.quantity} ${line.unit ?? ''} × ${_price(line.unitPrice)}',
                    if (line.processingCharge case final charge?
                        when charge > 0)
                      'Processing Included: ${_price(charge)} per kg',
                    if (line.laborCharge case final labor? when labor > 0)
                      'Labor Charge: ${_price(labor)}',
                  ].join('\n'),
                  value: _price(line.lineTotal),
                ),
              if (order.items.isEmpty) const Text('No line items recorded.'),
              const Divider(),
              Text(
                'Total: ${_price(order.totalAmount)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (widget.actions case final actions?) actions(order, _reload),
              if (widget.customerView && order.isPaid && order.receiptAvailable)
                FilledButton.icon(
                  onPressed: _openReceipt,
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('View Receipt'),
                ),
            ],
          );
        },
      ),
    );
  }
}
