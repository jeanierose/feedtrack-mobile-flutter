enum MobileProductionStatus {
  pending('pending'),
  inProgress('in_progress'),
  awaitingResults('awaiting_results'),
  completed('completed'),
  cancelled('cancelled');

  const MobileProductionStatus(this.apiValue);
  final String apiValue;

  static MobileProductionStatus parse(Object? value) => values.firstWhere(
    (status) => status.apiValue == value,
    orElse: () => throw const FormatException('Unsupported production status.'),
  );
}

enum MobileProductionAction {
  create('create', null, MobileProductionStatus.pending),
  start(
    'start',
    MobileProductionStatus.pending,
    MobileProductionStatus.inProgress,
  ),
  finish(
    'finish',
    MobileProductionStatus.inProgress,
    MobileProductionStatus.awaitingResults,
  ),
  complete(
    'complete',
    MobileProductionStatus.awaitingResults,
    MobileProductionStatus.completed,
  ),
  cancel(
    'cancel',
    MobileProductionStatus.pending,
    MobileProductionStatus.cancelled,
  );

  const MobileProductionAction(
    this.apiValue,
    this.previousStatus,
    this.resultStatus,
  );
  final String apiValue;
  final MobileProductionStatus? previousStatus;
  final MobileProductionStatus resultStatus;

  static MobileProductionAction parse(Object? value) => values.firstWhere(
    (action) => action.apiValue == value,
    orElse: () => throw const FormatException('Unsupported production action.'),
  );
}

enum MobileProductionSyncStatus {
  pending('pending'),
  synchronizing('synchronizing'),
  partiallyApplied('partially_applied'),
  applied('applied'),
  requiresReview('requires_review'),
  failed('failed');

  const MobileProductionSyncStatus(this.storedValue);
  final String storedValue;

  static MobileProductionSyncStatus parse(Object? value) => values.firstWhere(
    (status) => status.storedValue == value,
    orElse: () =>
        throw const FormatException('Unsupported production sync status.'),
  );
}

enum MobileProductionOperationStatus {
  pending('pending'),
  synchronizing('synchronizing'),
  applied('applied'),
  requiresReview('requires_review'),
  failed('failed');

  const MobileProductionOperationStatus(this.storedValue);
  final String storedValue;

  static MobileProductionOperationStatus parse(Object? value) =>
      values.firstWhere(
        (status) => status.storedValue == value,
        orElse: () =>
            throw const FormatException('Unsupported delivery status.'),
      );
}

class MobileProductionException implements Exception {
  const MobileProductionException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

final _uuid = RegExp(
  r'^[a-f0-9]{8}-[a-f0-9]{4}-[1-8][a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
);
final _revision = RegExp(r'^[a-f0-9]{64}$');

bool isMobileProductionUuid(String value) =>
    value.length == 36 && _uuid.hasMatch(value);
bool isMobileProductionRevision(String value) =>
    value.length == 64 && _revision.hasMatch(value);

const maxMobileProductionSequence = 1000000;
const maxMobileProductionTextLength = 2000;
