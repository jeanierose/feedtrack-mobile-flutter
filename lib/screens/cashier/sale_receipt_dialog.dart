import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../app/feedtrack_ui.dart';
import '../../app/theme.dart';
import '../../models/cashier_amounts.dart';
import '../../models/sale_catalog_material.dart';
import '../../models/sale_receipt.dart';

class SaleReceiptLoader extends StatefulWidget {
  const SaleReceiptLoader({
    required this.saleId,
    required this.load,
    this.newlyRecorded = false,
    this.orderReceipt = false,
    this.download,
    super.key,
  });

  final int saleId;
  final bool newlyRecorded;
  final bool orderReceipt;
  final Future<SaleReceipt> Function() load;
  final Future<Uint8List> Function()? download;

  @override
  State<SaleReceiptLoader> createState() => _SaleReceiptLoaderState();
}

class _SaleReceiptLoaderState extends State<SaleReceiptLoader> {
  late Future<SaleReceipt> _receipt = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SaleReceipt>(
      future: _receipt,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData) {
          return SaleReceiptDialog(
            receipt: snapshot.data!,
            newlyRecorded: widget.newlyRecorded,
            download: widget.download,
          );
        }
        final loading = snapshot.connectionState != ConnectionState.done;
        return FeedTrackDetailDialog(
          title: Text(
            widget.newlyRecorded
                ? 'Sale #${widget.saleId} saved'
                : widget.orderReceipt
                ? 'Order Receipt'
                : 'Receipt for sale #${widget.saleId}',
          ),
          content: loading
              ? const Row(
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 12),
                    Flexible(child: Text('Loading saved receipt…')),
                  ],
                )
              : Text(
                  snapshot.error?.toString() ??
                      'Unable to load the saved receipt.',
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            if (!loading)
              FilledButton(
                onPressed: () => setState(() => _receipt = widget.load()),
                child: const Text('Retry receipt'),
              ),
          ],
        );
      },
    );
  }
}

class SaleReceiptDialog extends StatefulWidget {
  const SaleReceiptDialog({
    required this.receipt,
    this.newlyRecorded = false,
    this.download,
    super.key,
  });

  final SaleReceipt receipt;
  final bool newlyRecorded;
  final Future<Uint8List> Function()? download;

  @override
  State<SaleReceiptDialog> createState() => _SaleReceiptDialogState();
}

class _SaleReceiptDialogState extends State<SaleReceiptDialog> {
  bool _downloading = false;
  String? _downloadError;

  Future<void> _download() async {
    setState(() {
      _downloading = true;
      _downloadError = null;
    });
    try {
      final bytes = await widget.download!();
      if (!mounted) return;
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'feedtrack-sale-${widget.receipt.id}.pdf',
      );
    } catch (error) {
      if (mounted) setState(() => _downloadError = error.toString());
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  String _money(double amount) {
    final minor = CashierAmounts.parse(amount);
    return minor == null
        ? 'PHP ${amount.toStringAsFixed(2)}'
        : CashierAmounts.money(minor);
  }

  @override
  Widget build(BuildContext context) {
    final receipt = widget.receipt;
    final recorded = receipt.recordedAt?.toUtc().add(const Duration(hours: 8));
    final localizations = MaterialLocalizations.of(context);
    return FeedTrackDetailDialog(
      title: widget.newlyRecorded
          ? const Row(
              children: [
                Icon(Icons.check_circle_outline, color: AppTheme.seaGreen),
                SizedBox(width: 10),
                Expanded(child: Text('Sale Saved')),
              ],
            )
          : const Text('FeedTrack · MBRLC Feed Mill'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(receipt.number, style: Theme.of(context).textTheme.titleLarge),
          const Text('Kinuskusan, Bansalan, Davao del Sur'),
          if (receipt.orderNumber case final order?) Text('Order: $order'),
          if (receipt.saleDate != null) Text('Sale date: ${receipt.saleDate}'),
          if (recorded != null)
            Text(
              'Recorded: ${localizations.formatShortDate(recorded)} '
              '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(recorded))} (PHT)',
            ),
          Text(
            'Customer: ${receipt.customer.isEmpty ? 'Unavailable' : receipt.customer}',
          ),
          Text(
            'Cashier: ${receipt.cashier.isEmpty ? 'Unavailable' : receipt.cashier}',
          ),
          const Divider(),
          Text('Receipt Items', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final line in receipt.lines) ...[
            Text(
              line.name ??
                  (line.rawMaterialId == null
                      ? 'Feed Product'
                      : 'Raw Material'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (line.rawMaterialId != null)
              Text(rawMaterialTypeLabel(line.processingType)),
            if (line.optionName case final option? when option != line.name)
              Text(option),
            Text(
              '${line.quantity} ${line.unit ?? ''} × ${_money(line.unitPrice)} = ${_money(line.subtotal)}',
            ),
            if (line.processingCharge > 0)
              Text(
                'Processing Included: ${_money(line.processingCharge)} per kg',
              ),
            if (line.laborCharge > 0)
              Text('Labor: ${_money(line.laborCharge)}'),
            const SizedBox(height: 8),
          ],
          const Divider(),
          if (receipt.laborCharge > 0)
            Text('Total labor: ${_money(receipt.laborCharge)}'),
          FeedTrackAmountRow('Total', _money(receipt.total), emphasized: true),
          Text(
            'Payment: ${receipt.paymentMethod?.replaceAll('_', ' ') ?? 'Unavailable'}',
          ),
          if (receipt.receiptAvailable) const Text('Payment status: Paid'),
          Text(
            '${receipt.paymentMethod == 'cash' ? 'Cash' : 'Payment'} received: ${_money(receipt.payment)}',
          ),
          if (receipt.paymentMethod == 'cash' || receipt.change != 0)
            Text('Change: ${_money(receipt.change)}'),
          if (_downloadError case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        if (receipt.receiptAvailable && widget.download != null)
          FilledButton(
            onPressed: _downloading ? null : _download,
            child: Text(
              _downloading ? 'Downloading PDF…' : 'Save or share PDF',
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
