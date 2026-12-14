import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_exception.dart';
import '../../app/feedtrack_ui.dart';
import '../../models/mobile_production_history_record.dart';
import '../../models/production_quantities.dart';
import '../../offline/offline_reads.dart';
import '../../offline/offline_sync.dart';
import '../../providers/auth_provider.dart';
import '../../providers/mobile_production_provider.dart';
import '../../services/mobile_production_api_service.dart';

class ProductionServerHistory extends StatefulWidget {
  const ProductionServerHistory({
    required this.api,
    required this.sync,
    super.key,
  });

  final MobileProductionApiService api;
  final OfflineSync sync;

  @override
  State<ProductionServerHistory> createState() =>
      _ProductionServerHistoryState();
}

class _ProductionServerHistoryState extends State<ProductionServerHistory> {
  late final String? _scope;
  late final int _generation;
  final _records = <String, MobileProductionHistoryRecord>{};
  int? _nextPage = 1;
  String? _error;
  bool _loading = false;

  bool get _current =>
      mounted &&
      _scope != null &&
      _scope == widget.sync.reads.scope &&
      _generation == widget.sync.reads.generation;

  @override
  void initState() {
    super.initState();
    _scope = widget.sync.reads.scope;
    _generation = widget.sync.reads.generation;
    widget.sync.addListener(_sessionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  void _sessionChanged() {
    if (mounted && !_current) setState(_records.clear);
  }

  Future<void> _load({bool refresh = false}) async {
    if (!_current || _loading) return;
    final page = refresh ? 1 : _nextPage;
    if (page == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final owner = context.read<AuthProvider?>()?.user;
      if (owner == null ||
          !owner.isApproved ||
          OfflineReads.scopeFor(owner) != _scope) {
        throw const ApiException('Sign in to load production history.');
      }
      final token = await widget.sync.authorize(owner);
      if (!_current) return;
      if (token == null) {
        throw const ApiException('Sign in to load production history.');
      }
      final result = await widget.api.history(page, token: token);
      if (!_current) return;
      final records = refresh
          ? <String, MobileProductionHistoryRecord>{}
          : Map.of(_records);
      final identities = {
        for (final record in records.values)
          if (record.production != null)
            record.production!.id: record.clientBatchUuid,
      };
      for (final record in result.items) {
        final id = record.production?.id;
        final prev = records[record.clientBatchUuid];
        if (id != null &&
                identities[id] != null &&
                identities[id] != record.clientBatchUuid ||
            prev?.production != null && prev!.production!.id != id) {
          throw ApiException.invalidResponse;
        }
        if (id != null) identities[id] = record.clientBatchUuid;
        records[record.clientBatchUuid] = record;
      }
      setState(() {
        _records
          ..clear()
          ..addAll(records);
        _nextPage = result.nextPage;
      });
    } on ApiException catch (failure) {
      if (_current) setState(() => _error = failure.message);
    } catch (_) {
      if (_current) {
        setState(() => _error = 'Production history could not be loaded.');
      }
    } finally {
      if (_current) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    widget.sync.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final production = context.watch<MobileProductionProvider?>();
    final local = {
      for (final batch in production?.batches ?? const [])
        batch.clientBatchUuid: batch,
    };
    final localOperations = widget.sync.lifecycle?.operations ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Server production history'),
        actions: [
          if (_current)
            IconButton(
              tooltip: 'Refresh server history',
              onPressed: _loading ? null : () => _load(refresh: true),
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: !_current
          ? const Center(child: Text('Sign in to view production history.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_loading) const LinearProgressIndicator(),
                if (_error case final message?) ...[
                  Text(message),
                  TextButton(
                    onPressed: () => _load(refresh: _nextPage == null),
                    child: const Text('Retry'),
                  ),
                ],
                if (!_loading && _error == null && _records.isEmpty)
                  const FeedTrackEmptyState(
                    'No lifecycle batches are available on the server.',
                  ),
                for (final record in _records.values) ...[
                  Builder(
                    builder: (context) {
                      final found = local[record.clientBatchUuid];
                      final matching =
                          found != null &&
                          record.matchesLocal(
                            found,
                            localOperations
                                .where(
                                  (op) =>
                                      op.clientBatchUuid ==
                                      record.clientBatchUuid,
                                )
                                .toList(),
                          );
                      final central = record.production;
                      return FeedTrackSurface(
                        child: ExpansionTile(
                          title: Text(central?.feedName ?? 'Production batch'),
                          subtitle: Text(
                            [
                              central?.batchCode ?? record.clientBatchUuid,
                              if (found != null && !matching) 'Requires review',
                              if (found == null) 'Server history · Read only',
                              if (matching) 'Also recorded on this device',
                            ].join(' · '),
                          ),
                          children: [
                            if (central != null)
                              Text(
                                '${central.batchDate} · ${central.status.apiValue.replaceAll('_', ' ')} · ${formatProductionKg(central.planned)} kg planned',
                              ),
                            if (central?.output case final output?)
                              Text(
                                '${formatProductionKg(output)} kg actual output',
                              ),
                            if (record.conflictMessage case final reason?)
                              Text(reason),
                            for (final operation in record.operations)
                              ListTile(
                                title: Text(
                                  '${operation.sequence}. ${operation.action.apiValue}',
                                ),
                                subtitle: Text(
                                  '${operation.status} · Device ${_stamp(context, operation.deviceTime)}${operation.appliedAt == null ? '' : '\nServer ${_stamp(context, operation.appliedAt!)}'}',
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                ],
                if (_nextPage != null && _records.isNotEmpty)
                  TextButton(
                    onPressed: _loading ? null : _load,
                    child: const Text('Load more'),
                  ),
              ],
            ),
    );
  }

  String _stamp(BuildContext context, DateTime time) {
    final local = time.toLocal();
    final strings = MaterialLocalizations.of(context);
    return '${strings.formatShortDate(local)} ${strings.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }
}
