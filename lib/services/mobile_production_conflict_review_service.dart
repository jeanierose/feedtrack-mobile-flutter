import '../models/mobile_production_conflict_review.dart';
import '../models/mobile_production_status.dart';
import '../models/user.dart';
import '../offline/mobile_production_store.dart';
import '../offline/offline_lock.dart'
    if (dart.library.js_interop) '../offline/offline_lock_web.dart';
import '../offline/offline_reads.dart';
import 'mobile_production_api_service.dart';

class MobileProductionConflictReviewService {
  const MobileProductionConflictReviewService({
    required this.store,
    required this.api,
    required this.authorize,
    required this.online,
  });

  final MobileProductionStore store;
  final MobileProductionApiService api;

  final Future<String?> Function(User owner) authorize;

  final bool Function() online;

  Future<MobileProductionConflictReview?> saved(String operationUuid) =>
      store.conflictReview(operationUuid);

  Future<MobileProductionConflictReview> refresh(String operationUuid) async {
    final owner = store.currentUser();

    if (owner == null ||
        !owner.isApproved ||
        owner.id <= 0 ||
        owner.role != User.roleProductionStaff) {
      throw const MobileProductionException(
        'ineligible_account',
        'Only approved Production Staff can retrieve production reviews.',
      );
    }

    final reads = store.reads;
    final scope = OfflineReads.scopeFor(owner);
    final generation = reads.generation;

    void ensureAccount() {
      final current = store.currentUser();

      if (reads.scope != scope ||
          reads.generation != generation ||
          current == null ||
          !current.isApproved ||
          OfflineReads.scopeFor(current) != scope) {
        throw const MobileProductionException(
          'account_changed',
          'The active FeedTrack account changed.',
        );
      }
    }

    ensureAccount();

    late MobileProductionConflictReview result;

    await withOfflineLock('$scope/production-conflict-review', () async {
      ensureAccount();

      if (!online()) {
        throw const MobileProductionException(
          'review_requires_connection',
          'Connect to the FeedTrack server to retrieve the latest management review.',
        );
      }

      final operation = await store.operation(operationUuid);

      ensureAccount();

      if (operation == null ||
          operation.accountScope != scope ||
          operation.deliveryStatus !=
              MobileProductionOperationStatus.requiresReview ||
          operation.delivery.serverResponse == null ||
          !const {
            'insufficient_raw_material_stock',
            'lifecycle_validation_failed',
            'required_record_unavailable',
          }.contains(operation.delivery.conflictCode)) {
        throw const MobileProductionException(
          'review_unavailable',
          'This operation does not contain a recorded server conflict eligible for review retrieval.',
        );
      }

      final token = await authorize(owner);

      ensureAccount();

      if (token == null || token.isEmpty) {
        throw const MobileProductionException(
          'authorization_required',
          'Sign in to retrieve production reviews.',
        );
      }

      final review = await api.conflictReview(operation, token: token);

      ensureAccount();

      result = await store.saveConflictReview(
        operation,
        review,
        accountGeneration: generation,
      );

      ensureAccount();
    });

    ensureAccount();

    return result;
  }
}
