import 'package:flutter/material.dart';

import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/app/feedtrack_ui.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_conflict_review.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/services/mobile_production_conflict_review_service.dart';

class ProductionConflictReviewPanel extends StatefulWidget {
  const ProductionConflictReviewPanel({
    required this.operation,
    required this.service,
    required this.isCurrent,
    required this.onRefreshed,
    super.key,
  });

  final MobileProductionOperation operation;
  final MobileProductionConflictReviewService service;
  final bool Function() isCurrent;
  final Future<void> Function(MobileProductionConflictReview review)
  onRefreshed;

  @override
  State<ProductionConflictReviewPanel> createState() =>
      _ProductionConflictReviewPanelState();
}

class _ProductionConflictReviewPanelState
    extends State<ProductionConflictReviewPanel> {
  MobileProductionConflictReview? _review;

  bool _loading = true;
  String? _error;
  String? _feedback;

  bool get _active => mounted && widget.isCurrent();

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    try {
      final review = await widget.service.saved(widget.operation.operationUuid);

      if (!_active) return;

      setState(() {
        _review = review;
        _error = null;
      });
    } catch (_) {
      if (!_active) return;

      setState(() {
        _error = 'Saved management review evidence could not be verified.';
      });
    } finally {
      if (_active) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _refresh() async {
    if (!_active || _loading) return;

    setState(() {
      _loading = true;
      _error = null;
      _feedback = null;
    });

    try {
      final review = await widget.service.refresh(
        widget.operation.operationUuid,
      );

      if (!_active) return;

      setState(() => _review = review);

      await widget.onRefreshed(review);

      if (!_active) return;

      setState(() {
        _feedback = 'Management review updated.';
      });
    } on ApiException catch (failure) {
      if (_active) {
        setState(() => _error = failure.message);
      }
    } on MobileProductionException catch (failure) {
      if (_active) {
        setState(() => _error = failure.message);
      }
    } catch (_) {
      if (_active) {
        setState(() {
          _error = 'The management review could not be refreshed.';
        });
      }
    } finally {
      if (_active) {
        setState(() => _loading = false);
      }
    }
  }

  String _statusLabel(MobileProductionReviewState? state) => switch (state) {
    MobileProductionReviewState.open => 'Open',
    MobileProductionReviewState.underReview => 'Under review',
    MobileProductionReviewState.awaitingInformation => 'Awaiting information',
    MobileProductionReviewState.resolved => 'Resolved',
    MobileProductionReviewState.rejected => 'Rejected',
    null => 'Not yet retrieved',
  };

  String _description(MobileProductionConflictReview? review) {
    return switch (review?.state) {
      MobileProductionReviewState.open =>
        'The recorded conflict is awaiting management review.',

      MobileProductionReviewState.underReview =>
        'Management is reviewing the production request.',

      MobileProductionReviewState.awaitingInformation => 'Additional information is needed before management can resolve this conflict.',

      MobileProductionReviewState.resolved => 'Management has confirmed an effective server application. Dependent production actions remain restricted until rollout is authorized.',

      MobileProductionReviewState.rejected => 'Management rejected this production request. The original journal is preserved and dependent operations remain blocked.',

      null =>
        'Connect to FeedTrack to retrieve the latest management decision.',
    };
  }

  Color _statusColor(BuildContext context, MobileProductionReviewState? state) {
    return switch (state) {
      MobileProductionReviewState.resolved => Colors.green.shade800,

      MobileProductionReviewState.rejected => Theme.of(
        context,
      ).colorScheme.error,

      MobileProductionReviewState.open ||
      MobileProductionReviewState.underReview ||
      MobileProductionReviewState.awaitingInformation => Colors.orange.shade900,

      null => Theme.of(context).colorScheme.onSurfaceVariant,
    };
  }

  String _formatDate(DateTime value) {
    final local = value.toLocal();

    String two(int value) => value.toString().padLeft(2, '0');

    return '${two(local.day)}/${two(local.month)}/${local.year}'
        ' ${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) {
      return const SizedBox.shrink();
    }

    final review = _review;
    final receipt = review?.effectiveReceipt;

    final color = _statusColor(context, review?.state);

    return FeedTrackSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              Icon(Icons.assignment_outlined, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Management Review',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),

          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  _statusLabel(review?.state),
                  style: TextStyle(
                    color: color,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(_description(review)),
              ],
            ),
          ),

          if (_loading)
            const LinearProgressIndicator(
              semanticsLabel: 'Retrieving management review',
            ),

          if (review != null) ...[
            Text('Review revision: ${review.revision}'),

            if (review.reviewedAt case final date?)
              Text('Reviewed: ${_formatDate(date)}'),

            const Text(
              'Last verified management decision. '
              'Refresh to check for updates.',
            ),
          ],

          const Divider(),

          Text(
            'Original conflict',
            style: Theme.of(context).textTheme.titleSmall,
          ),

          Text(
            widget.operation.delivery.errorMessage ??
                'The production request requires management review.',
          ),

          if (widget.operation.delivery.conflictCode case final code?)
            Text('Conflict code: ${code.replaceAll('_', ' ')}'),

          const Text('Original server response: HTTP 409'),

          if (receipt != null) ...[
            const Divider(),

            Text(
              'Effective application',
              style: Theme.of(context).textTheme.titleSmall,
            ),

            const Text('Effective server response: HTTP 201'),

            Text('Production ID: ${receipt.productionId}'),

            Text('Batch code: ${receipt.batchCode}'),

            Text('Applied: ${_formatDate(receipt.appliedAt)}'),

            const Text(
              'The original conflict remains preserved '
              'in the production journal.',
            ),
          ],

          if (_error case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),

          if (_feedback case final feedback?)
            Semantics(liveRegion: true, child: Text(feedback)),

          OutlinedButton.icon(
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Check Review Status'),
          ),
        ],
      ),
    );
  }
}
