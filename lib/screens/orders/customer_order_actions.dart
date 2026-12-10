import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/feedtrack_ui.dart';
import '../../models/order_summary.dart';
import '../../models/transaction_requests.dart';
import '../../offline/offline_sync.dart';
import '../../services/order_service.dart';

class CustomerOrderActions extends StatefulWidget {
  const CustomerOrderActions({
    required this.order,
    required this.service,
    required this.refresh,
    super.key,
  });

  final OrderSummary order;
  final OrderService service;
  final VoidCallback refresh;

  @override
  State<CustomerOrderActions> createState() => _CustomerOrderActionsState();
}

class _CustomerOrderActionsState extends State<CustomerOrderActions> {
  bool _saving = false;

  Future<void> _change(Future<OrderSummary> Function() request) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final saved = await request();
      if (!mounted) return;
      final cancelled = saved.orderStatus == 'cancelled';
      final result = feedTrackResult(
        context,
        title: cancelled ? 'Order Cancelled' : 'Order Updated',
        message: cancelled
            ? saved.orderNumber
            : '${saved.orderNumber} · ${feedTrackMoney(saved.totalAmount)}',
      );
      widget.refresh();
      await result;
    } catch (error) {
      if (mounted) {
        await feedTrackResult(
          context,
          title: 'Unable to Update Order',
          message: error.toString(),
          success: false,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit() async {
    final form = GlobalKey<FormState>();
    final quantities = widget.order.items.map((line) => line.quantity).toList();
    final included = List<bool>.filled(quantities.length, true);
    var empty = false;
    final result = await showDialog<List<OrderLineItemRequest>>(
      context: context,
      builder: (dialogContext) => FeedTrackDetailDialog(
        title: Text('Edit ${widget.order.orderNumber} quantities'),
        content: SizedBox(
          width: 360,
          child: StatefulBuilder(
            builder: (context, update) => Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (empty) const Text('Keep at least one order item.'),
                  for (final (index, item) in widget.order.items.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        children: [
                          if (included.length > 1)
                            CheckboxListTile(
                              title: Text('Keep ${item.feedName}'),
                              contentPadding: EdgeInsets.zero,
                              value: included[index],
                              onChanged: (value) => update(() {
                                included[index] = value == true;
                                empty = included.every((keep) => !keep);
                              }),
                            ),
                          TextFormField(
                            initialValue: item.quantity.toString(),
                            enabled: included[index],
                            decoration: InputDecoration(
                              labelText: '${item.feedName} quantity',
                              suffixText: item.unit,
                            ),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            validator: (value) {
                              if (!included[index]) return null;
                              final input = value?.trim() ?? '';
                              final quantity = double.tryParse(input) ?? 0;
                              if (!RegExp(r'^\d+(\.\d{1,2})?$')
                                      .hasMatch(input) ||
                                  quantity < 0.01 ||
                                  quantity > 99999999.99) {
                                return 'Enter a positive quantity with up to two decimals.';
                              }
                              return null;
                            },
                            onSaved: (value) {
                              if (included[index]) {
                                quantities[index] = double.parse(value!.trim());
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              if (included.every((keep) => !keep) ||
                  !form.currentState!.validate()) {
                return;
              }
              form.currentState!.save();
              Navigator.pop(dialogContext, [
                for (final (index, item) in widget.order.items.indexed)
                  if (included[index])
                    OrderLineItemRequest(
                      feedId: item.feedId,
                      rawMaterialId: item.rawMaterialId,
                      sellingOptionId: item.sellingOptionId,
                      quantity: quantities[index],
                    ),
              ]);
            },
            child: const Text('Save changes'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    await _change(() => widget.service.updateOrder(widget.order.id, result));
  }

  Future<void> _cancel() async {
    final form = GlobalKey<FormState>();
    var reason = '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => FeedTrackDetailDialog(
        title: Text('Cancel ${widget.order.orderNumber}?'),
        content: Form(
          key: form,
          child: TextFormField(
            decoration: const InputDecoration(labelText: 'Cancellation reason'),
            maxLength: 1000,
            validator: (_) =>
                reason.length < 5 ? 'Enter at least five characters.' : null,
            onChanged: (value) => reason = value.trim(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Keep order'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialogContext, reason);
              }
            },
            child: const Text('Confirm cancellation'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    await _change(() => widget.service.cancelOrder(widget.order.id, result));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.order.canCustomerEdit) return const SizedBox.shrink();
    if (context.watch<OfflineSync?>()?.isOffline == true) {
      return const Text('Connect to FeedTrack to edit or cancel this order.');
    }
    final editableItems =
        widget.order.items.isNotEmpty &&
        widget.order.items.every(
          (item) => (item.feedId == null) != (item.rawMaterialId == null),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_saving) const LinearProgressIndicator(),
        Wrap(
          spacing: 12,
          children: [
            FilledButton(
              onPressed: _saving || !editableItems ? null : _edit,
              child: const Text('Edit quantities'),
            ),
            TextButton(
              onPressed: _saving ? null : _cancel,
              child: const Text('Cancel order'),
            ),
          ],
        ),
      ],
    );
  }
}
