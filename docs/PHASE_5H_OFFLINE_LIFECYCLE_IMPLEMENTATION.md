# FeedTrack Phase 5H offline lifecycle implementation

## Phase 5H.3C cached formulation validation

The Flutter workspace already had automatic production prefetch, account-scoped snapshots, and an offline production queue. Cached formulation details were served by URL without checking whether the latest approved options still listed the same revision. The open entry form could submit a formulation it had loaded before that revision changed. Prefetch inferred persistence from a shared status flag that other requests could reset.

The adjacent Laravel checkout already contained work in progress for mobile production lifecycle routes, controllers, requests, models, synchronization, tests, and two migrations. The changes below are in the Flutter checkout. Phase 5H.3C requires no API change, migration, or operational database access.

### Files

| Path | Change |
| --- | --- |
| `lib/api/api_client.dart` | Require a verified local write for validated reads inside production prefetch. Ordinary reads still deliver validated server data when local storage fails. |
| `lib/models/feed_formula.dart` | Match a formulation to its option by ID and revision hash. |
| `lib/offline/offline_reads.dart` | Validate cached options and recipe details against the latest known catalog and options. Check the account generation after storage reads and writes. |
| `lib/screens/production/production_entry_form.dart` | Revalidate the open recipe before preparing a new submission. Keep the draft visible and require an explicit reload when the revision changes. Retain measured amounts for ingredients still present when reloading the same recipe. |
| `lib/services/feed_formula_service.dart` | Validate identities and ingredients and compare the open recipe with the current options. |
| `lib/services/production_prefetch_service.dart` | Update the existing local prefetch implementation to check each write and revision before counting a download. Fetch the default detail for feeds with one usable option and explicit details for each approved option. |
| `test/production_formulation_cache_test.dart` | Add 13 tests using in-memory storage and a fake API adapter. |
| `test/dashboard_wiring_test.dart` | Exercise the stale revision warning, draft preservation, reload, and submission through the dashboard at phone width. Retain coverage for the server stock rejection and successful retry. |

The pre-existing local edits to `lib/offline/offline_runtime.dart` and `lib/offline/offline_sync.dart` supply the prefetch triggers, the single-flight download coordinator, and the existing synchronization queue.

### Cache, account, and inventory behavior

Production snapshots continue to use the existing `OfflineStore` tables and full request URIs. The formula endpoint without a query, the endpoint with an explicit `formula_id`, and the options endpoint have distinct keys. The cached detail must belong to the requested feed, match any explicit ID, have valid ingredient data and a revision hash, and match the latest valid options. An available feed catalog must also contain the feed. Missing options, empty options, removed IDs, malformed data, and changed revisions all prevent use of the cached detail for new production. Older details can remain on disk, and queue records and unrelated sales or order snapshots keep their existing behavior.

Validated server catalog and option responses invalidate obsolete details for the active account even when their local writes fail. If the latest evidence could only be kept in memory, terminating the process while storage remains unavailable can lose that evidence. A restart can verify only the snapshots it can read. A temporary transport failure preserves previously validated snapshots, and the interrupted prefetch produces no successful readiness result. Persistent readiness and freshness tracking belong to Phase 5H.3D.

Prefetch keeps the existing approved Production Staff and pinned bearer token checks. A scope or generation change invalidates in-flight results. The client checks each recipe revision against the downloaded option before storing it, then reads each required snapshot back from storage. A missing or failed write prevents full readiness. The server continues to authorize production and determine whether current stock is sufficient. Existing queued operations continue to use their original payloads and submission keys.

### Verification

| Command | Result |
| --- | --- |
| `dart format` on the eight changed Dart files | Passed. |
| `flutter --no-version-check test --no-pub --reporter expanded test/dashboard_wiring_test.dart --plain-name 'production entry preserves its draft after a revision change and handles stock rejection'` | One test passed. |
| `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2` | 192 tests passed, including all 13 new cache regressions. |
| `flutter --no-version-check analyze --no-pub` | Passed with no issues. |
| `git diff --check` | Passed. |

Flutter reported test counts. The suite emitted a non-failing hit-test warning from the existing checkout test on its second tap of Place Order.

### Local run and device verification

Start Laravel from its repository with `php artisan serve --host=127.0.0.1 --port=8000`. From this repository, start Flutter Web with `flutter run -d chrome --dart-define=FEEDTRACK_API_BASE_URL=http://127.0.0.1:8000/api`. Phase 5H.3C adds no migration command. Verification of the pre-existing Laravel lifecycle migrations belongs to the lifecycle phase.

Browser verification against a local Laravel fixture belongs to Phase 5H.3E. Physical Android verification remains pending, including offline use after restart, account switching, reconnect, and revalidation of an open form.

## Phase 5H.3D persistent production readiness

### Files

| Path | Change |
| --- | --- |
| `lib/models/production_offline_readiness.dart` | New versioned readiness record with account scope, status, counts, refresh timestamps, failure details, and the approved feed and formulation revision manifest. |
| `lib/providers/production_offline_provider.dart` | New account-scoped provider for restoration, download coordination, progress, manual refresh, and validation before offline creation. |
| `lib/widgets/production_offline_status_card.dart` | New shared status card for readiness, observed download counts, inventory snapshot status, progress, and refresh. |
| `lib/offline/offline_store.dart` | Add metadata operations for readiness and latest authority evidence. Invalidate readiness when account snapshots are cleared. |
| `lib/offline/offline_reads.dart` | Check durable authority evidence when reading cached formulas. Journal verified authority separately when the main snapshot write fails. |
| `lib/offline/offline_runtime.dart` | Wire the provider to the existing account and prefetch triggers and register it with the runtime providers. |
| `lib/offline/offline_sync.dart` | Require the verified feed, formulation, and revision before writing a new offline production draft. Existing queue entries retain their original payload and retry behavior. |
| `lib/offline/offline_widgets.dart` | Show the shared card in Sync Center for the selected Production Staff account. |
| `lib/screens/production/production_dashboard.dart` | Add the shared card to Production Home. |
| `lib/services/production_prefetch_service.dart` | Expose download progress and the verified formulation manifest. Recheck required snapshots before restoring readiness. |
| `test/production_offline_readiness_test.dart` | New tests for persistence, restoration, account isolation, transport and storage failures, offline draft validation, download coordination, and Sync Center. |
| `test/production_formulation_cache_test.dart` | Reuse the existing cache fixtures for readiness tests and retain all 13 Phase 5H.3C regressions. |
| `test/dashboard_wiring_test.dart` | Exercise a manual download from Production Home. |

### Persistence and synchronization

The existing `OfflineTable.metadata` table stores the version 1 record at `production_offline_readiness_v1` under the selected account scope. The manifest records every feed checked, using an empty option map for a feed with no usable formulation. The app derives required snapshot URLs from that manifest and the configured API base URL. It verifies the catalog, inventory, approved options, and each relevant detail, including the default detail when the server returns only one option. No SQLite version change is required.

The provider verifies a stale marker was written before downloading snapshots. A restart during a download restores the marker as Refresh required. The provider only restores Ready when the expected catalogue and formulation revisions still match the underlying snapshots. When a confirmed new catalog or options response cannot replace its snapshot, the app tries to store the new evidence in a separate scoped metadata entry. A later snapshot write can retire that evidence. If every persistent write fails, invalidation learned during that failure can be lost after process termination. On startup the app can only validate the evidence it can read. If the app can read a marker or finds incomplete or inconsistent snapshots, new offline production requires an online refresh.

The provider reuses the runtime API client, store, reads, pinned authentication, and existing triggers for login, reconnect, resume, and confirmed production. The five-minute routine throttle applies within the active account session. Manual refresh bypasses that throttle and repeated taps share the current download. In-flight results are checked against the account generation. Reference-data failures appear in the readiness card separately from the existing transaction queue, and successful offline creation still leaves stock confirmation to the server.

## Phase 5H.3E verification

| Command | Result |
| --- | --- |
| `dart format --output=none --set-exit-if-changed` on the 13 changed Dart files | Passed. |
| `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 test/production_offline_readiness_test.dart test/production_formulation_cache_test.dart test/offline_sync_test.dart test/offline_store_test.dart test/auth_api_test.dart test/dashboard_wiring_test.dart` | 111 tests passed, including the 13 Phase 5H.3C cache regressions. |
| `flutter --no-version-check analyze --no-pub` | Passed with no issues. |
| `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2` | All 214 tests passed. |
| `flutter --no-version-check build web --no-pub --no-web-resources-cdn --dart-define=FEEDTRACK_API_BASE_URL=http://127.0.0.1:38945/api --output=.dart_tool/phase5h3e/web` | Passed. |
| `git diff --check` | Passed. |

The existing checkout widget test still emits a non-failing warning on its second tap of Place Order.

### Browser and Android checks

At 390 px in headless Chrome, the production staff fixture signed in to the local Laravel API and reached Production Home. The readiness card and browser metadata both showed Ready with two feed products, one downloaded formulation, one feed without a usable formulation, and zero failures. The Laravel fixture used an isolated SQLite database.

The remaining Chrome sequence stopped at a navigation timeout. Live progress, manual refresh, opening a previously unopened formulation while offline, reconnect, restart restoration while offline, and missing-snapshot recovery still need a browser session. The automated suite covers the corresponding provider behavior and the Home refresh action.

For a manual check against an isolated Laravel fixture, start Laravel from its checkout with `php artisan serve --host=127.0.0.1 --port=8000`. Start Flutter from this checkout with `flutter run -d chrome --dart-define=FEEDTRACK_API_BASE_URL=http://127.0.0.1:8000/api`. Use a separate browser profile and an approved Production Staff fixture account with at least one usable formulation. For this phase the app only needs read access to the catalog, inventory, and formulations.

1. Sign in, open Home, and watch the Production Offline Data card. Compare the counts to the fixture catalog and verify the card shows Ready once its snapshots are saved.
2. Select Refresh production data and check the progress and last successful refresh. Open Sync Center and confirm the Production Offline Data card is present for Production Staff. Sign in as a Cashier separately and confirm that the card is absent.
3. Stop the fixture API while leaving Flutter running. Open a feed with a downloaded formulation from the Production tab. Return to Home and verify the offline stock message. Reload Chrome while the API is unavailable and confirm that readiness restores if its snapshots remain present.
4. In the fixture browser profile, remove the account's `/api/inventory` entry from the `feedtrack.offline.v1.snapshots` local storage keys. Keep the readiness metadata entry. Reload with the API still unavailable and verify Refresh required. Restart the fixture API, refresh production data, and confirm Ready returns.

Physical Android verification remains pending. Verify device SQLite storage, process restart with the API offline, account switching, and reconnect on the physical device.

### Continuation point

Phase 5H.4 builds on the account-scoped formulation manifest and the existing immutable queue.

## Phase 5H.4 persistent local production lifecycle

### Files

| Path | Change |
| --- | --- |
| `lib/models/mobile_production_status.dart` | Add explicit lifecycle action, local status, and delivery status mappings and controlled lifecycle errors. |
| `lib/models/mobile_production_timestamp.dart` | Validate calendar dates and preserve the explicit-offset timestamp format required by Laravel. |
| `lib/models/mobile_production_requests.dart` | Add a stable creation intent and typed, immutable formulation, ingredient, and stock evidence. |
| `lib/models/mobile_production_operation.dart` | Add versioned immutable requests and separate mutable delivery metadata. |
| `lib/models/mobile_production_batch.dart` | Reconstruct the batch from its journal and derive quantities, server confirmation state, and review details. |
| `lib/offline/mobile_production_store.dart` | Add scoped recovery, serialized append and delivery updates, read-back verification, and diagnostics for damaged records. |
| `lib/offline/offline_store.dart` | Upgrade SQLite to version 2 and add keyed journal reads and insert-only writes to SQLite and preferences storage. |
| `lib/services/mobile_production_lifecycle_service.dart` | Record create, start, finish, complete, and cancel locally using verified cached formulations and existing quantity math. |
| `lib/offline/offline_runtime.dart` | Register the local lifecycle service with the existing store, readiness check, and active account. |
| `test/mobile_production_models_test.dart` | Cover API shapes, timestamps, exact weights, immutable evidence, and batch projections. |
| `test/mobile_production_lifecycle_test.dart` | Cover valid and invalid transitions, concurrent recording, write failures, account changes, and journal recovery through preferences storage. |
| `test/mobile_production_storage_migration_test.dart` | Exercise schema creation and upgrade callbacks and optionally run their DDL in an isolated desktop SQLite engine. |
| `test/production_formulation_cache_test.dart` | Extend the shared storage fixture with keyed reads and insert-only semantics. |

### Journal and recovery

Version 2 adds `productionLifecycleOperations` to `feedtrack-offline.db`. Versions 1 and 2 share the same schemas for snapshots, operations, and metadata. The upgrade adds only the journal table. Browser persistence uses the existing Shared Preferences namespace with a separate account-scoped journal prefix.

Each journal row is keyed by account scope and `clientBatchUuid/sequenceNumber`. Its version 1 document stores the operation UUID, action, exact timestamp, original Laravel payload, creation evidence when applicable, and a separate delivery object. Create, start, finish, complete, and cancel each have one journal row. The app reads that row back before reporting success. Batch state is derived on demand, so losing a projection or failing to acknowledge an append cannot require the same operation to be written a second time. Delivery updates verify the original request and creation evidence before rewriting the row. Unreadable or inconsistent rows stay in storage and are identified for review. Unsupported versions have their own diagnostic.

Writes take the existing offline lock for the whole production journal of the account. This covers sequence allocation for each batch and UUID collision checks across batches. SQLite also enforces the scoped sequence key through its primary key. The native lock coordinates the application's Dart isolate. On the web, the existing Web Locks implementation coordinates participating tabs on the same origin and profile. Without that browser API, journal writes fail closed. Independent native processes or isolates and unrelated browser origins are outside these locking guarantees.

Phase 5H.5 should allocate one `MobileProductionCreationIntent` per new form and preserve both UUIDs until the write is confirmed or the form is abandoned. Retrying unchanged data with the same intent returns the already recorded batch. If an append cannot be acknowledged, reopen the batch before attempting another transition. Approved Production Staff are scoped by API URL, role, and user ID. An in-flight old-account write can remain in its original journal, and the old result cannot be returned to the new account. Logout keeps journal entries and follows the existing snapshot-clearing policy.

Creation scales ingredient requirements using the existing integer-gram utility and the verified cached formula. The journal preserves that formula and its stock evidence for subsequent recovery. Completion keeps zero output distinct from absent output and derives yield, full 50 kg sacks, remainder, and the formulated input minus actual output. The difference remains a measurement. Device timestamps use second precision with `+00:00`, preserve the original serialized value for retry, and reject an action if its timestamp precedes the previous action. Server time and stock posting remain Laravel responsibilities. The lifecycle actions leave the existing `OfflineKind.batch` queue and central inventory unchanged.

### Verification

| Command | Result |
| --- | --- |
| `dart format` on all 13 changed Dart files | Passed. |
| `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 --dart-define=FEEDTRACK_SQLITE_FIXTURE_PHP=php test/mobile_production_models_test.dart test/mobile_production_lifecycle_test.dart test/mobile_production_storage_migration_test.dart` | 22 tests passed. The opt-in desktop SQLite check ran the app's upgrade SQL and preserved the previous rows. |
| `flutter --no-version-check analyze --no-pub` | Passed with no issues. |

The installed Laravel `SyncMobileProductionOperationRequest` rules accepted the five lifecycle payload shapes with an explicit UTC offset. They rejected a fractional `Z` timestamp and a `null` finish payload. This contract check used Laravel's validator without calling the lifecycle routes or touching the operational database.

### Remaining device checks

The desktop migration test runs the app's schema callbacks and executes their DDL in an isolated SQLite engine. Physical Android still needs an upgrade test from an installed version 1 database through the sqflite Android plugin, including recovery after closing and reopening the app. The live Chrome refresh, offline restart, reconnect, and missing-snapshot checks from Phase 5H.3E remain pending. The app still depends on persistent storage to retain new formulation invalidation evidence after restart.

### Continuation point

**Phase 5H.5.1, Mobile Production Lifecycle Workspace.** Use the local lifecycle service and its recovery diagnostics for the production workspace. Provisional inventory and Laravel synchronization follow in their respective phases.

### Final Phase 5H.4 regression verification

Manual verification completed on December 13, 2026.

- Full Flutter regression suite: 236 tests passed.
- Failed tests: 0.
- Test duration: approximately 8 minutes.
- Git diff check: passed.
- Flutter Web build: passed.
- Web compilation duration: 238.9 seconds.
- The existing checkout tap warning remains non-failing.
- Physical Android SQLite migration and restart checks remain pending.

Phase 5H.4 implementation and automated verification are complete.

## Phase 5H.5.1A manual provider implementation

The manual changes added `lib/providers/mobile_production_provider.dart` and registered it in the existing `lib/offline/offline_runtime.dart` provider tree. It reads the existing lifecycle journal through `MobileProductionLifecycleService` and `MobileProductionStore`. It exposes account-scoped batches, status filters, counts, loading state, controlled errors, and recovery diagnostics. Account changes and superseded reads invalidate older results.

## Phase 5H.5.1B manual provider verification

The manual changes added `test/mobile_production_provider_test.dart`. The recorded manual runs passed 12 initial provider tests, four asynchronous provider tests, and 30 tests in the combined provider and lifecycle run. They covered journal recovery, status filters, logout and account switching, loading and failure recovery, overlapping refreshes, and disposal during a read. The expected full-suite count at that checkpoint was 252. Those targeted runs did not establish a new full-suite result.

## Phase 5H.5.1C.1 manual workspace implementation

The manual changes added `lib/screens/production/production_lifecycle_workspace.dart` and attached it to the existing Production tab in `lib/screens/production/production_dashboard.dart`. Opening that tab refreshes the local journal. The workspace displays lifecycle metrics, status filters, local and server confirmation states, quantities, and recovery notices. The user's manual check confirmed the Production tab, workspace, four metric cards, filters, refresh, empty state, feed categories, legacy history, mobile-width layout, and terminal output. This workspace uses the existing local journal and read-only provider.

## Phase 5H.5.1C.2 workspace widget verification

| Path | Change |
| --- | --- |
| `test/production_lifecycle_workspace_test.dart` | Added 25 widget tests that create records through the local lifecycle service and render the real provider. |
| `test/dashboard_wiring_test.dart` | Added Production tab integration coverage for journal refresh, feed category navigation, and the legacy history screen. The existing offline-data refresh test now waits for its fixture's terminal state and uses a synchronous JSON transformer. Its readiness assertions are retained. |
| `lib/screens/production/production_lifecycle_workspace.dart` | Gave the recovery details tile a transparent Material surface so its tap feedback paints above the notice background and Flutter renders damaged-record notices without an assertion. |
| `docs/PHASE_5H_OFFLINE_LIFECYCLE_IMPLEMENTATION.md` | Recorded the manual checkpoints, widget results, and continuation point. |

The widget cases cover all five lifecycle states, metrics and filters, refresh and delayed reads, failure and retry, previously loaded records after failure, recovery details, local completion and server confirmation, unconfirmed operation counts, and account switching. Layout checks cover 320, 360, and 390 px plus 2× accessibility text at 320 px. The workspace continues to read the existing account-scoped journal through the existing provider. It introduces no mutation controls, API contract changes, or database migrations.

| Command | Result |
| --- | --- |
| `dart format` on the three Dart files above | Passed. |
| `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 test/production_lifecycle_workspace_test.dart test/mobile_production_provider_test.dart test/mobile_production_lifecycle_test.dart test/dashboard_wiring_test.dart` | 94 targeted tests passed. The initial workspace run exposed the recovery tile assertion and a tooltip finder cast, both corrected before this passing run. |
| `flutter --no-version-check analyze --no-pub lib/screens/production/production_lifecycle_workspace.dart test/production_lifecycle_workspace_test.dart test/dashboard_wiring_test.dart` | Passed with no issues. |
| `git diff --check` | Passed. |

The existing checkout tap warning remains non-failing. The full Flutter suite, physical Android SQLite upgrade and restart, live Chrome refresh and offline recovery, and isolated MySQL concurrency checks remain pending at this checkpoint. The earlier manual verification of the workspace remains the recorded live check.

### Next implementation checkpoint

**Phase 5H.5.2, Create Production Batch form.** Extend the existing provider and use a stable creation intent and verified formulations. Keep lifecycle submission behind the development/test gate until provisional inventory and ordered synchronization safeguards are verified.
