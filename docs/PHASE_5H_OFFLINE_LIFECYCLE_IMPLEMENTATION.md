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

## Phase 5H.5.2 batch preparation and controlled recording

| Path | Change |
| --- | --- |
| `lib/models/production_lifecycle_capabilities.dart` | Added immutable rollout settings for browsing, preparation, local mutation, provisional inventory, and synchronization. |
| `lib/providers/mobile_production_provider.dart` | Added guarded journal recording, account-scoped mutation and failure state, recovery by UUID, and retry with the original request. |
| `lib/offline/offline_runtime.dart` | Keeps default mutation capabilities disabled and exposes the gated provider to the widget tree. |
| `lib/models/feed_formula.dart`, `lib/services/mobile_production_lifecycle_service.dart` | Share the downloaded stock evidence check. The provider requests an additional shortage check against the verified cached formula inside the journal's write path. |
| `lib/screens/production/production_feed_category.dart`, `lib/screens/production/production_dashboard.dart` | Share the existing production category matching and identify the legacy workflow. |
| `lib/screens/production/production_lifecycle_workspace.dart` | Opens the form with the current account's existing providers. A confirmed local write refreshes the workspace and produces a local recording notice. |
| `lib/screens/production/create_production_batch_form.dart` | Added category, density, feed, formulation, production date, planned quantity, and remarks inputs. Handles explicit recipe reload, confirmation, and interrupted local writes. |
| `lib/screens/production/widgets/lifecycle_quantity_input.dart`, `lib/screens/production/widgets/lifecycle_ingredient_requirements.dart` | Added exact kg and 50 kg sack entry and an ingredient preview with planned production, reference amounts, formulated input, allowance, stock, reservations, availability, and shortages. |
| `test/create_production_batch_form_test.dart`, `test/mobile_production_provider_test.dart`, `test/production_lifecycle_workspace_test.dart`, `test/dashboard_wiring_test.dart` | Added fixture coverage for journal writes, uncertain outcomes, account changes, recipe and stock checks, workspace entry, and layout. |
| `docs/PHASE_5H_OFFLINE_LIFECYCLE_IMPLEMENTATION.md` | Recorded this implementation and its verification. |

The form reuses `FeedProvider`, `FeedFormulaService`, downloaded readiness, the local journal, and the existing integer-gram ingredient calculation. One sack is 50 kg. Entry and unit conversion use three decimal places and exact integer grams. A conversion that cannot be represented at the target precision asks staff to enter a new amount. The production date uses the existing Philippine business date. The preview uses the selected approved formulation and only displays stock as verified when its saved physical, reserved, and available values agree. Missing or insufficient evidence blocks recording.

The form checks the selected formulation revision again before confirmation. Changes in feed invalidate dependent selections and late responses. A superseded formulation requires an explicit reload while keeping the date, quantity, and remarks. The recording path checks the account and the current cached revision and stock again. It returns the journal's Pending batch only after persistence is confirmed. Each form allocates one creation intent. A lost acknowledgment freezes the original payload and brings the journal recovery controls into view. A matching operation resolves the write. A healthy read that finds no matching batch permits retrying with the same UUIDs. Concurrent or old-account results cannot replace a new account's state.

The default app allows browsing and preparation. Recording requires all three mutation safeguards through the provider, including on debug builds. Isolated tests inject those capabilities. The gate governs rollout and operates alongside Laravel authorization and inventory validation. Provisional stock projection, Laravel lifecycle synchronization, and physical Android confirmation remain pending. There are no Laravel or schema changes. Feed Category and legacy Batch History remain accessible.

### Automated verification

| Command or check | Result |
| --- | --- |
| `dart format` and `flutter --no-version-check analyze --no-pub` on the 15 changed Dart files | Passed with no analyzer issues. |
| `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 test/create_production_batch_form_test.dart test/mobile_production_provider_test.dart test/mobile_production_lifecycle_test.dart test/production_lifecycle_workspace_test.dart` | 82 passed. |
| The same test options with `test/production_formulation_cache_test.dart test/production_offline_readiness_test.dart` | 34 passed. |
| The same test options with `test/dashboard_wiring_test.dart` | 39 passed. The existing checkout tap warning remains non-failing. |
| `git diff --check` | Passed. |

The full Flutter suite and physical Android verification were deferred. No emulator or operational inventory was used.

### Browser verification steps

The isolated Laravel fixture answered its health check. The first headless Chrome run timed out before requesting the app. A retry outside the sandbox rendered the 390 px Flutter sign-in screen against a copy of the isolated SQLite fixture. The sign-in request timed out before opening the Production tab. These steps cover the remaining live checks.

Use a separate Chrome profile and an isolated Laravel SQLite fixture with an approved Production Staff user, one feed with an approved formula and known stock, and one feed without a usable formula.

1. Sign in against the fixture. From Home, refresh production data and wait for the readiness result.
2. Open the Production tab and select **Create Production Batch**. Select a feed category, choose a matching feed and its formulation, then enter 500 kg. Check the requirement and stock rows against the fixture. Switch to Sacks and check that 10.000 sacks preserves the preview.
3. Select the feed with no usable formula and inspect the empty-state warning. Return to the valid feed. In the isolated fixture, publish a newer revision and refresh production data. Check that an open draft reports the changed formulation and preserves the date, quantity, and remarks during **Reload Formulation**.
4. Confirm the submission button stays disabled. Return to the Production tab and open a Feed Category and **Batch History**. Check at 320 and 390 px for horizontal overflow and inspect the browser console for Flutter runtime errors. Repeat at increased text size.

## Phase 5H.5.3 Pending batch details and controlled actions

| Path | Change |
| --- | --- |
| `lib/screens/production/production_lifecycle_details.dart` | Added a journal-backed details screen with the saved formulation, quantities, remarks, timestamps, server confirmation and conflict information, plus Pending-only Start and Cancel controls. |
| `lib/screens/production/widgets/production_lifecycle_timeline.dart`, `lib/screens/production/widgets/production_sync_status_badge.dart` | Added local and server lifecycle timestamps and a synchronization badge shared with the workspace. |
| `lib/screens/production/production_lifecycle_workspace.dart` | Added a details action to each lifecycle card. The route receives the existing provider and the batch UUID. |
| `lib/providers/mobile_production_provider.dart` | Routes Start and Cancel through the same rollout gate and existing lifecycle service. Guards overlapping mutations and requires a fresh journal read after an unacknowledged transition. |
| `test/production_lifecycle_details_test.dart`, `test/production_lifecycle_workspace_test.dart` | Added details navigation, layout, authorization gate, confirmation, validation, real journal transitions, recovery, and account switching tests. |

Opening a batch displays its latest recoverable status and original production evidence. Start requires explicit confirmation. Cancel requires a nonblank reason within the server's existing 2,000-character limit. The service checks the latest status under the journal write lock. Confirmed local appends update the shared provider to In Progress or Cancelled. Server confirmation remains separate, and the default runtime keeps both actions disabled. Provisional inventory projection and ordered Laravel synchronization remain prerequisites for operational rollout.

The combined run passed **163 tests** with zero failures. It used `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2` with `test/production_lifecycle_details_test.dart`, `test/create_production_batch_form_test.dart`, `test/mobile_production_provider_test.dart`, `test/mobile_production_lifecycle_test.dart`, `test/production_lifecycle_workspace_test.dart`, `test/dashboard_wiring_test.dart`, `test/production_formulation_cache_test.dart`, and `test/production_offline_readiness_test.dart`.

Formatting completed, targeted analysis of all 19 changed Dart files found no issues, and `git diff --check` passed.

The Flutter Web debug build passed with the API URL pointing to the isolated fixture. It used `flutter --no-version-check build web --debug --no-pub --no-web-resources-cdn --dart-define=FEEDTRACK_API_BASE_URL=http://127.0.0.1:38945/api --output=.dart_tool/phase5h52/web`.

The next checkpoint is **Phase 5H.5.4, In Progress batch details and controlled Finish Production**.

## Phase 5H.5.4 In Progress batch details and controlled Finish Production

`lib/providers/mobile_production_provider.dart` extends the existing account-scoped recording coordinator to Finish. The provider delegates to `MobileProductionLifecycleService.finishProduction`, which checks the recovered In Progress state under the journal lock and appends the empty sequence-three payload. The earlier start and formulation evidence remain intact. Journal refresh resolves interrupted acknowledgment before retry. The default runtime still gates all mutations.

`lib/screens/production/production_lifecycle_details.dart` shows Finish as the only ordinary In Progress action, uses the shared confirmation dialog, and describes the server confirmation state separately from material inventory. `test/mobile_production_provider_test.dart` and `test/production_lifecycle_details_test.dart` cover the gate, confirmation, sequence and payload, duplicate prevention, acknowledgment recovery, and inventory preservation.

`flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 test/production_lifecycle_details_test.dart test/mobile_production_provider_test.dart` passed 34 tests. Live browser verification is tracked with the completed interface checks. The next implementation checkpoint is **Phase 5H.5.5, Awaiting Results and controlled completion**.

## Phase 5H.5.5 Awaiting Results and controlled completion

`lib/screens/production/production_results_form.dart` adds `ProductionResultsForm` using the provider and batch UUID passed by `ProductionLifecycleDetails` in `lib/screens/production/production_lifecycle_details.dart`. The default app permits preparation and keeps submission gated. The form refreshes the batch before confirmation, validates the recorded state again inside the service, retains drafts through read errors, and hides the old account's information after a switch. An interrupted write freezes the submitted draft until recovery finds the saved result or confirms that a retry is safe.

`lib/providers/mobile_production_provider.dart` adds `completeProduction` using the existing account guard and `MobileProductionLifecycleService.completeProduction`. Only actual output and optional remarks enter the immutable sequence-four payload. `lib/models/production_quantities.dart`, `lib/models/mobile_production_batch.dart`, and `lib/screens/production/widgets/production_output_summary.dart` share exact gram calculations for the preview and saved results. Zero is valid, empty output is unavailable, and the measured difference is based on formulated input. `lib/screens/production/widgets/production_lifecycle_timeline.dart` supplies the Philippine timestamp display to both screens.

`flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 test/production_results_form_test.dart test/production_lifecycle_details_test.dart test/mobile_production_provider_test.dart` passed 39 tests. The new results tests cover the default gate, validation, derived amounts, confirmation, immutable records, a late result, uncertain writes, and account isolation. Live browser actions remain for isolated verification. The next implementation checkpoint is **Phase 5H.5.6, Completed Batch Details**.

## Phase 5H.5.6 Completed batch details and recorded timeline

`lib/screens/production/production_lifecycle_details.dart` extends the existing `ProductionLifecycleDetails` with read-only output, yield, difference and sack quantities via `ProductionOutputSummary`. Historical ingredients show the saved reference, required quantity, revision, and availability at download. Creation and completion remarks remain separate. A local completion leaves finished feed availability unconfirmed.

`lib/offline/mobile_production_store.dart` includes the already validated operations with each recovery snapshot. `lib/providers/mobile_production_provider.dart` publishes that history under the same account and refresh generation as the batch. The timeline in `lib/screens/production/widgets/production_lifecycle_timeline.dart` reads actual recorded operations and their individual delivery status. It uses Philippine time for device and server timestamps. Refresh preserves a mutation block if damaged journal records prevent reliable recovery.

`test/production_lifecycle_details_test.dart` covers completed output, historical formulation evidence, applied operation prefixes, zero, and terminal controls. The terminal regression run below passed. The next checkpoint was **Phase 5H.5.7, Cancelled Batch Details**.

## Phase 5H.5.7 Cancelled batch details

`lib/screens/production/production_lifecycle_details.dart` presents the saved reason and known server cancellation state. The shared timeline shows the recorded Create and Cancel stages. The existing guarded mutation service and the original journal entries are preserved. Phase 5H.6 will provide provisional reservation evidence.

`test/production_lifecycle_details_test.dart` checks a long cancellation reason at 320 px with 2× text, the original formulation, the local and server timestamps, and the two-operation terminal history. The targeted run passed **56 tests** using `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 test/production_lifecycle_details_test.dart test/production_results_form_test.dart test/mobile_production_provider_test.dart test/mobile_production_lifecycle_test.dart`. Live verification is tracked with the combined checks. The next checkpoint is **Phase 5H.5.8, Responsive Interface and UI Consistency**.

## Phase 5H.5.8 Responsive and bounded lifecycle workspace

`lib/screens/production/production_lifecycle_workspace.dart` adds ten-record pages inside the existing Production scroll view. Counts and navigation preserve access to older batches and reset pages when the active account or filter changes. `lib/offline/mobile_production_store.dart` and `lib/providers/mobile_production_provider.dart` keep equal-timestamp records in a deterministic order using the existing batch UUID. Refresh uses the same journal read, and the existing recovery panel remains accessible.

`lib/screens/production/widgets/production_sync_status_badge.dart` uses the shared neutral badge for local-only records. `lib/screens/production/widgets/production_lifecycle_timeline.dart` pairs saved stage labels with icons and continues to show delivery status in text. `test/production_lifecycle_workspace_test.dart` checks pagination, the filter reset, older record navigation, and widths of 320, 360, 390, 414, and 430 px including 2× text. These checks passed in the Phase 5H.5.9 targeted run.

## Phase 5H.5.9 Lifecycle interface verification

`test/create_production_batch_form_test.dart` exercises preparation, Start, Finish and Complete with the same scoped provider and reads all four original operations through a recreated journal store. `test/mobile_production_provider_test.dart` checks overlapping completion attempts, disposal and account switching during a write, and an unresolved write with damaged journal evidence. The controlled fixture enables the rollout checks only for tests. All application mutation entry points still depend on the same gate.

Formatting ran on all 25 changed Dart files. Targeted analysis found one missing-braces lint in the new end-to-end test harness, which was corrected. The targeted run passed **181 tests** using `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2` with `test/mobile_production_provider_test.dart`, `test/mobile_production_lifecycle_test.dart`, `test/production_lifecycle_workspace_test.dart`, `test/create_production_batch_form_test.dart`, `test/production_lifecycle_details_test.dart`, `test/production_results_form_test.dart`, `test/dashboard_wiring_test.dart`, `test/production_formulation_cache_test.dart`, and `test/production_offline_readiness_test.dart`. The existing checkout tap warning remains non-failing.

`flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 --dart-define=FEEDTRACK_SQLITE_FIXTURE_PHP=php` passed **331 tests** with zero failures. The run enabled the opt-in desktop SQLite upgrade fixture and checked that all four operation UUIDs survive journal recovery. Full `flutter --no-version-check analyze --no-pub` found no issues. The final format check found zero changes across 25 Dart files, and `git diff --check` passed.

The release Web build passed in 609.0 seconds with `flutter --no-version-check build web --no-pub --no-web-resources-cdn --no-wasm-dry-run --dart-define=FEEDTRACK_API_BASE_URL=http://127.0.0.1:38945/api --output=.dart_tool/phase5h5/web`. The build targets JavaScript and uses the isolated fixture address.

### Isolated Chrome and device verification

The Windows fixture uses a copied SQLite database and a Laravel process bound to loopback port 38945. A read-only SQLite check confirmed that the fixture account is approved Production Staff and that its fixture credentials verify. The browser API URL matches the fixture address. Both health probes returned HTTP 500. The PHP server log recorded its 30-second execution limit in Composer's class loader before a response from Laravel, including on the approved retry outside the sandbox. Laravel's local configuration uses the framework's default API CORS policy. Preflight and sign-in could not be measured after the failed health check. The previous Chrome run reached the sign-in screen and timed out before opening Production. The diagnostic used the existing authentication, CORS, and app timeout settings. The Phase 5H.5.2 manual steps above remain applicable once the fixture responds.

Physical Android verification, SQLite upgrade and process restart on a device, isolated MySQL concurrency, and the remaining Phase 5H.3E offline Chrome checks are pending.

When the fixture is healthy, use the Production status filters to open batches already recorded in an isolated journal. Check the Finish gate on an In Progress batch and the submission gate in Record Results. Check the original formulation, quantities, timestamps, and individual server acknowledgments on terminal batches. With more than ten records, use Next page and Previous page and open an older batch. Keep the standard rollout capabilities while checking these screens.

### Continuation checkpoint

Phase 5H.5 is implemented and automatically verified. The standard app keeps Create, Start, Finish, Complete, and Cancel gated until the provisional inventory and ordered Laravel synchronization safeguards are in place. Work stops at **Phase 5H.6.1, Provisional Inventory Architecture and Authoritative Snapshot Contract**.

## Phase 5H.6.1 Authoritative snapshot contract

Laravel adds `GET /api/production-lifecycle/inventory-snapshot` to the approved Production Staff API group. The new `app/Services/MobileProductionInventorySnapshotService.php` and changes to `app/Http/Controllers/Api/MobileProductionLifecycleApiController.php` and `routes/api.php` return inventory quantities and exact operation receipt identities for at most 80 requested batch UUIDs. Receipts contain batch, sequence, operation UUID, action, and status. Coverage describes the requested batch set. The endpoint uses the existing inventory and receipt tables and requires no migration.

One writer-side SQL statement reads both inventory and receipts. InnoDB consistent reads at READ COMMITTED or REPEATABLE READ provide one statement view, and SQLite reads a statement snapshot. The endpoint requires a supported isolation mode. The lifecycle synchronization transaction already commits inventory and applied receipts together. The UUID identifies this response and carries no ordering semantics. A two-connection MySQL 8.4.6 fixture check at READ COMMITTED observed the old stock and receipt prefix before commit, then the new stock and matching operation UUID together after commit.

## Phase 5H.6.2 Snapshot validation and persistence

`lib/models/production_inventory_snapshot.dart` validates versioned inventory rows, exact three-place kilogram strings, signed availability, receipt identity and order, and account scope. The model uses integer grams for calculations. `ProductionInventorySnapshotService.download` in `lib/services/production_inventory_snapshot_service.dart` uses the existing pinned API token. `ProductionInventorySnapshotStore.replace` in `lib/offline/production_inventory_snapshot_store.dart` stores the complete response and legacy receipt witnesses together in the existing scoped snapshot table. Replacement checks read-back. A failed persistent write blocks the active scope in memory and attempts to preserve a durable block.

## Phase 5H.6.3 Provisional inventory projection

`lib/models/provisional_inventory.dart` and `ProvisionalInventoryService.project` in `lib/services/provisional_inventory_service.dart` reconstruct reservations, deductions, releases, and separate provisional output from the immutable journal. An exact applied receipt suppresses that delta. An unsent local action contributes a delta. A mismatched or potentially in-flight operation leaves its affected materials unresolved. An unconfirmed release of a server reservation remains excluded from safe allocatable stock.

## Phase 5H.6.4 Atomic allocation

`MobileProductionLifecycleService.createProduction` in `lib/services/mobile_production_lifecycle_service.dart` checks projected availability inside the per-account journal lock in `lib/offline/mobile_production_store.dart` before appending a new Create. It reads the legacy queue under the same account lock used by its writers. Snapshot replacement uses the journal lock. A retry with the same durable creation intent returns the existing operation ahead of another allocation check.

## Phase 5H.6.5 Lifecycle effects

Start verifies the existing reservation and stock using the same locked projection. Finish records the physical milestone without a material effect. Complete contributes actual output to the provisional display only. Cancel releases only the saved batch requirements, with an additional hold for any central reservation not yet released in the authoritative view.

## Phase 5H.6.6 Legacy compatibility

Known unsent measured legacy batches contribute only their actual saved ingredient use. An ambiguous delivery blocks its identified materials. An unreadable batch or older payload without reliable measurements blocks allocation for the account. `ProvisionalInventoryService.observedLegacyReceipts` captures synchronized legacy receipts before the writer-side snapshot read. The original queue and payloads are preserved. Before enabling lifecycle mutations alongside the legacy workflow, either enforce the same allocation check on legacy writes under the shared lock or transition off that write path.

## Phase 5H.6.7 Runtime and readiness

`ProvisionalInventoryProvider` in `lib/providers/provisional_inventory_provider.dart` reloads on account selection, journal and legacy queue changes, snapshot replacement, and cache clearing. `lib/offline/offline_runtime.dart` uses the existing OfflineReads, API client, authorization, journal, and connectivity path. `lib/providers/production_offline_provider.dart` passes its already authorized token to the snapshot refresh after reference-data refresh. The two providers expose separate results. The application retains the existing disabled mutation policy.

## Phase 5H.6.8 Production interface

`create_production_batch_form.dart` uses safe allocatable stock from the same projection used under the allocation lock. `widgets/lifecycle_ingredient_requirements.dart` shows requirements, shortages, and expandable server and projected stock values. `production_lifecycle_details.dart` labels reservation, deduction, output, and release using each operation’s inclusion evidence. `production_dashboard.dart`, `production_lifecycle_workspace.dart`, and `widgets/production_allocation_status.dart` show allocation readiness separately from reference data. The Inventory tab and selling workflows continue to use authoritative stock.

## Phase 5H.6.9 Verification checkpoint

Tests in `test/provisional_inventory_test.dart`, `test/provisional_inventory_allocation_test.dart`, and `test/production_inventory_reconciliation_test.dart` cover the snapshot contract, inclusion cases, scope isolation, legacy records, interrupted evidence, concurrent allocation, and responsive previews. The targeted Flutter run passed **208 tests**, including lifecycle, formulation, readiness, offline sync, and dashboard regressions. `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 --dart-define=FEEDTRACK_SQLITE_FIXTURE_PHP=php` passed **350 tests**. `flutter --no-version-check analyze --no-pub` found no issues. Dart formatting and `git diff --check` passed.

The JavaScript Web release build passed in 405.4 seconds. `flutter --no-version-check build web --no-pub --no-web-resources-cdn --no-wasm-dry-run --dart-define=FEEDTRACK_API_BASE_URL=http://127.0.0.1:38945/api --output=.dart_tool/phase5h6/web` produced `index.html`, `main.dart.js`, and the asset manifest. The main JavaScript bundle contains the isolated loopback API URL.

The isolated Laravel run passed **47 tests and 758 assertions** across the new `tests/Feature/MobileProductionInventorySnapshotTest.php` and the existing `MobileProductionLifecycleSyncTest.php`, `ProductionLifecycleTest.php`, and `ProductionLifecycleWebTest.php`. PHP syntax checks and Pint passed for the four changed backend files. The configuration check confirmed `testing / sqlite / :memory:` before executing PHPUnit. The MySQL check used the Flutter workspace fixture script `.dart_tool/phase5h6/backend/mysql-snapshot.php`, the Laravel checkout, and the disposable server on loopback port 33317. The server was shut down afterward. The check covers snapshot visibility across one concurrent writer and reader. Broader lifecycle contention and other-device verification remain pending.

The prior browser fixture log recorded PHP's 30-second execution limit expiring in Composer's autoloader. The isolated probe used PHP 8.4.13 at `C:/Program Files/php/php.exe`, with `php.ini` in the same directory and CLI `max_execution_time=0`. Composer's installed metadata was present and PHP booted Laravel in the isolated tests. The browser fixture used a copied SQLite database and enabled CLI OPcache for its own PHP process. It returned HTTP 200 for health, HTTP 204 for CORS, HTTP 200 for approved Production Staff sign-in, and HTTP 200 for the snapshot with two inventory rows. One sign-in took 22.59 seconds. A second probe measured 5.29 seconds on its first sign-in and 13.50 seconds after warming routes. Flutter's existing sign-in deadline is 15 seconds. No observed evidence identified antivirus or OneDrive as a cause.

The final warm-up returned HTTP 200 for sign-in in 5.57 seconds and the earlier snapshot request in that run returned HTTP 200 in 6.49 seconds. The release app loaded in headless Chrome at 390 px. Its login preflight returned HTTP 204, but the UI displayed `The request timed out` before opening Production. The PHP server logged 26 seconds from accepting to closing the subsequent connection. Live allocation readiness, reference-data download, batch preparation, shortage, legacy entry, and projection recovery remain pending, as do the Phase 5H.3E manual refresh, offline formulation, offline restart, reconnect, and missing-snapshot checks.

For manual browser verification, use the isolated Laravel fixture and a fresh Chrome profile. Sign in as the fixture Production Staff account. Use **Refresh production data** on Production Home and check allocation readiness in the Production workspace. Prepare a batch with Pig, Fixture Starter Feed, and Production browser reference. For 10 kg, compare ingredient requirements with the reference and expand **Stock details** to compare server stock with safe allocatable stock. Increase the plan to 100 kg and verify the shortage and disabled action. Open the legacy entry from Production without posting a batch. After a verified refresh, disconnect the API, reopen the app in the same profile, and check the saved inventory and formulation before reconnecting. In a separate disposable profile or fixture, remove the scoped inventory snapshot, confirm that allocation is marked unverified, and refresh to restore it. Use a fixture with previously saved journal operations to verify provisional recovery and inspect the included and unresolved effects on individual batch details.

Actual Android checks remain pending for SQLite v1-to-v2 upgrade, legacy record preservation, secure token restoration, offline process restart, account switching, aged snapshot and journal recovery, and physical-device responsiveness.

The allocation lock protects cooperating writers in one supported device or same-origin browser profile and account. Other devices, profiles, accounts, central transactions, and physical use can change material availability. Laravel remains authoritative. Guaranteed authorization to consume materials offline requires a separate server-confirmed allocation policy.

### Continuation checkpoint

Phase 5H.6 implementation and automated verification are complete. The existing standard policy keeps Create, Start, Finish, Complete, and Cancel disabled. The next implementation checkpoint is **Phase 5H.7.1, Flutter Lifecycle API Service and Strict Synchronization Response Models**.

## Phase 5H.7.1 Lifecycle API and receipt validation

`lib/services/mobile_production_api_service.dart` sends `MobileProductionOperation.toApiPayload()` to `POST /api/production-lifecycle/sync` through the shared Dio client with the pinned session. `lib/models/mobile_production_sync_response.dart` validates the exact operation identity, historical action status, sequence, timestamps, central production identity, immutable formulation and integer-gram quantities. It distinguishes proved conflict envelopes from incomplete or ambiguous responses. `test/mobile_production_api_service_test.dart` passed 11 targeted tests with `flutter --no-version-check test --no-pub --reporter expanded test/mobile_production_api_service_test.dart`.

## Phase 5H.7.2 Persistent delivery and recovery

`lib/models/mobile_production_operation.dart` stores optional uncertainty and error metadata in the existing journal row. `MobileProductionStore.updateOperationSyncState` in `lib/offline/mobile_production_store.dart` checks the expected previous delivery state and account generation when supplied. The existing journal lock and write read-back protect each update. Delivery records preserve original payloads and timestamps. The coordinator persists the attempt before transmission and advances only after the receipt is saved. HTTP and local persistence remain separate boundaries, so interrupted requests can replay the same immutable operation.

## Phase 5H.7.3 Ordered delivery

`lib/offline/mobile_production_sync.dart` introduces `MobileProductionSync.run`, which revalidates the account, preserves scoped recovery diagnostics, and picks only the earliest unresolved operation in each intact batch. It revalidates stored predecessor receipts before sending a dependent operation. It uses a separate per-account delivery lock across the network request. The journal lock is held only while reading or persisting local state. Focused verification covered unverified predecessors, lost acknowledgments, restart recovery, write failures, and account switching.

## Phase 5H.7.4 Retry, replay, and conflict classification

The coordinator persists retries with exponential backoff and honors `Retry-After`. An interrupted attempt keeps its original identity. A malformed receipt, HTTP 500 or timeout leaves the outcome uncertain. Authorization failures pause delivery. A sequence discrepancy or durable conflict keeps the affected batch for review and prevents delivery of its dependent operations. Unrelated intact batches remain eligible. No action generates replacement identifiers. Laravel `app/Services/MobileProductionSyncService.php` now catches unique-constraint errors from a strict insert and verifies the actual conflicting operation or sequence. Other insert failures roll back instead of yielding a false sequence conflict.

## Phase 5H.7.5 Authoritative inventory reconciliation

`lib/providers/provisional_inventory_provider.dart` coalesces refreshes and prioritizes touched batches during post-delivery refresh. The coordinator keeps a valid business receipt when the inventory refresh fails and schedules another inventory read. A matching writer-side snapshot proves inclusion separately from receipt delivery. An older snapshot or incomplete evidence keeps affected allocation blocked. This phase reuses the snapshot and projection models introduced in Phase 5H.6.

## Phase 5H.7.6 Authorized server history

`MobileProductionApiService.history` reuses the authenticated `GET /api/production-lifecycle/batches` endpoint. `lib/models/mobile_production_history_record.dart` validates page identity, operation lineage, exact quantities, timestamps, and stable IDs. `lib/screens/production/production_server_history.dart` loads pages and links server evidence to local entries by batch UUID, central production ID, and original operation content where both exist. Imported entries are read-only, and server history cannot prove that an uncertain operation failed to commit. Local and legacy history remain accessible. `app/Http/Controllers/Api/MobileProductionLifecycleApiController.php` adds private no-store history responses and exposes the synchronization replay metadata to authorized cross-origin clients. `tests/Feature/MobileProductionLifecycleSyncTest.php` covers the response headers.

## Phase 5H.7.7 Runtime integration

`lib/offline/offline_runtime.dart` registers the coordinator and transport on the existing account, storage, and API client. `lib/offline/offline_sync.dart` runs lifecycle delivery after the legacy queue releases its lock and before refreshing reference data. It schedules lifecycle retries with its existing timer and invokes the same flow on login, reconnect, resume, and manual sync. The `onRecorded` callback in `lib/providers/mobile_production_provider.dart` checks for delivery after a successfully persisted local action. Journal or snapshot refresh alone does not trigger another synchronization run.

## Phase 5H.7.8 Sync Center and production presentation

`lib/offline/offline_widgets.dart` adds a paginated, account-scoped lifecycle queue alongside existing transactions. It displays sequence, attempts, confirmation, retry, and review states. `production_dashboard.dart`, `production_lifecycle_workspace.dart`, and `widgets/production_lifecycle_timeline.dart` surface actual delivery outcomes and read-only server history. The standard runtime still disables all five ordinary lifecycle recording actions.

## Phase 5H.7.9 Integration and regression verification

The isolated SQLite Laravel suite passed **48 tests and 767 assertions**. Pint passed for the three Phase 5H.7 backend files. A separate fresh SQLite copy produced six real Laravel receipts for the completed and cancelled workflows, an exact Create replay, account-scoped history, and authoritative stock receipts. Flutter parsed those actual Laravel responses and verified operation identities, zero output, and stock receipt coverage. The broader targeted Flutter run passed **158 tests** and targeted analysis found no issues. The follow-up run passed **26 focused tests**, including the predecessor revalidation and Sync Center at 320 px. The full regression command `flutter --no-version-check test --no-pub --reporter expanded --concurrency=2 --dart-define=FEEDTRACK_SQLITE_FIXTURE_PHP=php` passed **375 tests**. `flutter --no-version-check analyze --no-pub` found no issues.

The focused suite uses `test/mobile_production_api_service_test.dart`, `test/mobile_production_sync_test.dart`, and `test/mobile_production_history_test.dart`, plus the disposable `.dart_tool/phase5h7/contract_test.dart` generated for live Laravel contract validation. Dart formatting and both repositories' `git diff --check` passed.

The JavaScript Web release built in 107.1 seconds with `flutter --no-version-check build web --no-pub --no-web-resources-cdn --no-wasm-dry-run --dart-define=FEEDTRACK_API_BASE_URL=http://127.0.0.1:38945/api --output=.dart_tool/phase5h7/web`. The generated HTML, JavaScript, and asset manifest were checked. The bundle contains the isolated loopback API address.

The disposable MySQL 8.4.6 fixture used independent PHP workers and connections. It passed concurrent Create reservation contention, atomic conflict rollback, replay, Start deduction, Complete stock posting, batch code allocation, cancellation release, and cross-account UUID collision checks. A deliberately blocked lifecycle transaction demonstrated an actual InnoDB deadlock retry. The snapshot showed the 30.000 kg reservation and no receipt before commit, then 37.000 kg and the corresponding operation UUID after commit. This verification covers server concurrency under the tested fixture. Physical multi-device and Android verification remain pending.

The live Chrome check used a fresh browser profile, a copied SQLite database, and the built Flutter app and Laravel API on the same loopback origin. A separate cross-origin preflight returned HTTP 204. The initial browser automation entered a partial email and stopped at form validation before a request. After correcting input and inspecting the rendered controls, Chrome signed in as Production Staff with HTTP 200 in 3.881 seconds. The authoritative snapshot returned HTTP 200 in 0.411 seconds and server history returned HTTP 200 in 3.613 seconds. The earlier cross-origin sign-in timeout was not reproduced by this same-origin test. App timeouts and authentication settings were preserved.

At 390 px, Chrome showed saved allocation readiness, the accessible server-history view and its empty fixture state, the lifecycle section of Sync Center, and the legacy Pig feed navigation. The verified formulation required 100.000 kg of corn. The stock detail displayed 100.000 kg physical, 40.000 kg reserved, 60.000 kg safe, and a 40.000 kg shortage. Batch submission stayed disabled. The session ended with no horizontal overflow, no runtime exceptions, and no stock-changing requests.

Remaining checks include browser offline restart, reconnect, missing-snapshot recovery, and physical Android SQLite migration, secure-session restoration, interrupted delivery recovery, and account switching. For browser follow-up, use an isolated profile, refresh Production Offline Data, disconnect the fixture, restart the browser in that profile, and check saved formulation and allocation readiness. Reconnect and verify an authoritative refresh. In a disposable fixture, remove only the scoped inventory snapshot and verify that allocation is unverified until a successful download. Use controlled capabilities and a fixture journal to test in-flight operations without engaging operational stock.

### Continuation checkpoint

Phase 5H.7 implementation and automated verification are complete. Standard Create, Start, Finish, Complete, and Cancel remain gated. Authorized conflict reconciliation, physical production policy, and the transition from legacy entry remain rollout requirements. The next implementation checkpoint is **Phase 5H.8.1, Authorized Production Conflict Reconciliation Architecture and Audit Contract**.

## Phase 5H.8.1–5H.8.2 — Recovered conflict review foundation

Recovered seven unfinished backend and React files from the Codex temporary workspace `.dart_tool/phase5h8/backend` and integrated them manually into the Laravel application.

Implemented the append-only `mobile_production_conflict_reviews` audit table, MobileProductionConflictReview model, MobileProductionConflictReviewService, ProductionConflictReviewController, management review pages, and account-scoped mobile review endpoint.

Added conflictReviews and currentConflictReview relationships to MobileProductionOperation.

The original synchronization conflict receipt, operation payload, operation identity, and production inventory effects remain unchanged by review decisions.

Supported review states are Open, Under Review, and Awaiting Information. Review revision checking prevents stale decisions. Review reasons and reviewer identities are preserved.

Verification:

- ProductionConflictReviewTest: 2 passed, 63 assertions.
- UnifiedWebAuthenticationTest: 14 passed, 240 assertions.
- Lifecycle and authoritative inventory regression: 48 passed, 767 assertions.
- Combined verification: 64 tests, 1,070 assertions.

Corrected the authorization test to follow existing FeedTrack platform restrictions. Mobile-only accounts are logged out of web sessions and redirected to login.

The underlying HTTP 403 authorization behavior is verified directly. The previously observed forbidden-response rendering exception remains a separate diagnostic limitation.

Operational database migration has not been executed. Standard mobile lifecycle mutations remain gated.

Authorized rejection, stable resolution identifiers, effective business application, and Flutter review retrieval remain pending.

## Phase 5H.8.3A — Business Office Head read-only authorization

Implemented separate canView and canReview authorization methods in MobileProductionConflictReviewService.

Approved Department Head and Business Office Head accounts can access conflict listings, original operation evidence, conflict details, and review history.

Only the Department Head can record review decisions. Business Office Head receives an empty allowedStates array and cannot submit review mutations through either the web endpoint or direct service invocation.

Production Staff retains account-scoped mobile review access. Cashier and other unauthorized accounts remain restricted.

Updated web route middleware, controller authorization, React review presentation, and regression tests.

Verification:

- ProductionConflictReviewTest: 3 passed, 92 assertions.
- TypeScript verification: passed.
- Previous UnifiedWebAuthenticationTest: 14 passed, 240 assertions.
- Previous production lifecycle and inventory regression: 48 passed, 767 assertions.

The initial Git diff check identified trailing whitespace at routes/web.php line 201.

No operational database migration or Flutter source modification was required. Standard lifecycle mutations remain gated.

Next checkpoint: Phase 5H.8.3B — Authorized Conflict Rejection.

## Phase 5H.8.3D.1 — Shared Production Execution Logic

Extracted the existing mobile production lifecycle execution logic into a private executeOperation method within MobileProductionSyncService.

The extracted method uses the persisted original operation action and payload and delegates authoritative business operations to ProductionLifecycleService.

Preserved device timestamp validation, deterministic production submission tokens, production ownership restrictions, lifecycle state validation, and transaction rollback boundaries.

Ordinary synchronization continues to record its original operation receipts and applied sequence through the existing workflow.

No authorized reevaluation endpoint or additional inventory-affecting operation was introduced.

Verification:

- MobileProductionLifecycleSyncTest: 22 passed, 269 assertions.
- Combined production, inventory, synchronization, and conflict review regression: 58 passed, 991 assertions.
- Git diff inspected for shared execution refactoring.

Standard mobile lifecycle mutations remain gated. Operational database migrations remain pending.

Next checkpoint: Phase 5H.8.3D.2 — Effective Application Audit Fields.

## Phase 5H.8.3D.3B — Reevaluation Eligibility Checks

Implemented MobileProductionReevaluationEligibility as a read-only eligibility validation service for authorized production conflict reevaluation.

Restricted the initial reevaluation scope to original Create operations with the structured insufficient_raw_material_stock conflict code.

Required approved Department Head authorization, approved original Production Staff ownership, matching operation and batch identities, sequence 1, unapplied batch mapping, eligible management review state, valid original conflict receipt, and absence of an existing effective application.

Rejected historical generic conflicts, unsupported lifecycle actions, invalid sequences, inactive owners, rejected reviews, missing receipts, and mismatched operation identities.

Added 14 eligibility tests, including verification that eligibility checking does not modify original operations, batch mappings, review records, production records, or inventory.

Verification:

- ProductionReevaluationEligibilityTest: 14 passed, 19 assertions.
- Combined Laravel regression: 75 passed, 1,035 assertions.
- Git diff check: passed with exit code 0.

No production execution or effective application was enabled.

Next checkpoint: Phase 5H.8.3D.3C.1 — Transactional Reevaluation Preparation and Integrity Checks.

## Phase 5H.8.3D.3C.1 — Transactional Reevaluation Preparation

Implemented transactional reevaluation preparation and a read-only preflight method within MobileProductionSyncService.

Added fresh reviewer and original owner authorization checks, deterministic account locking order, batch mapping locks, original operation locks, current review revision validation, original request hash integrity verification, device timestamp validation, and deterministic central submission identity collision protection.

Reused the existing production reevaluation eligibility service and extracted the deterministic production submission token into a reusable method.

Added six feature tests using actual synchronization-generated insufficient-stock conflicts.

Verification, as confirmed by local testing:

- Transactional preflight tests: 6 passed.
- Complete mobile production synchronization suite: 28 passed.
- Combined Laravel regression: 81 passed.

Preflight does not execute production, reserve inventory, modify original conflict evidence, or advance the effective applied sequence.

No operational reevaluation endpoint has been enabled.

Next checkpoint: Phase 5H.8.3D.3C.2 — Atomic Production Application.

## Milestone 1 — Backend Conflict Resolution

**Coverage:** Phases 5H.8.3D.3C.2 through 5H.8.3D.6
**Verification date:** December 15, 2026
**Status:** Implemented and verified in isolated SQLite testing; operational activation pending.

### Completed implementations

- Atomic application of eligible insufficient-stock production creation conflicts.
- Preservation of original operation payloads and conflict receipts.
- Separate effective application receipts.
- Durable failed reevaluation audit events.
- Transactional rollback of unsuccessful production applications.
- Idempotent replay of successful and unsuccessful reevaluation requests.
- Subsequent reevaluation using a new resolution UUID and current review revision.
- Cross-operation and cross-reviewer resolution identity protection.
- Authorized Department Head reevaluation endpoint restricted to the testing environment.
- Preservation of the temporary dependent-operation reconciliation gate.

### Verification results

- Atomic application checkpoint: 7 tests passed, 104 assertions.
- Combined regression: 91 tests passed, 1,233 assertions.
- Failed tests: 0.
- Regression execution time: 81.12 seconds.
- Git diff verification: exit code 0.

### Remaining limitations

- MySQL concurrency verification remains pending.
- Comprehensive endpoint authorization verification remains pending.
- Effective receipt and inventory snapshot integration is not yet complete.
- Flutter effective receipt reconciliation is not yet implemented.
- Operational endpoint activation and dependent-operation gate removal remain prohibited until integration requirements are satisfied.
- Existing general activity logging remains best-effort; conflict review events provide durable audit evidence.

### Next milestone

Milestone 2 — Effective Receipt and Inventory Integration (Phase 5H.8.4).

## Milestone 2 — Effective Receipt and Inventory Integration

**Coverage:** Phase 5H.8.4
**Verification date:** December 15, 2026
**Status:** Implemented and verified in isolated SQLite testing.

### Completed implementations

- Effective operation status recognition.
- Separate effective receipt serialization.
- Account-scoped effective receipt retrieval.
- Effective application recognition in mobile production history.
- Effective application integration with authoritative inventory snapshots.
- Applied sequence consistency validation.
- Effective predecessor timestamp validation implementation.
- Original conflict receipt and replay preservation.
- Continued protection of dependent operations pending mobile reconciliation.

### Verification results

- Combined regression: 94 tests passed.
- Assertions: 1,292.
- Failed tests: 0.
- Regression execution time: 101.82 seconds.
- Git diff verification: exit code 0.

### Remaining limitations

- Flutter effective receipt reconciliation remains pending.
- Dependent synchronization gate remains active.
- Management reevaluation endpoint remains restricted to testing.
- Effective predecessor behavior following gate removal requires verification.
- MySQL concurrency and physical Android integration testing remain pending.

### Next milestone

Milestone 3 — Management Web Interface (Phases 5H.8.5–5H.8.6).

## Milestone 3 — Management Web Interface

**Verification date:** December 16, 2026

**Status:** Backend implementation and regression verification completed. Final frontend verification pending.

### Implemented functionality

- Production Conflict Review navigation.
- Database-backed conflict summary counts.
- Search and latest review state filtering.
- Responsive conflict history listing.
- Enhanced original production request and conflict response presentation.
- Separate effective application evidence.
- Management review audit timeline.
- Failed reevaluation error presentation.
- Department Head review authorization.
- Business Office Head read-only access.
- Preservation of original operation identity and review submission retry protection.

### Database implementation

The three conflict review migrations were applied to the local MySQL database, and the conflict management page was confirmed accessible.

### Verification results

- Automated regression tests: 96 passed.
- Assertions: 1,412.
- Failed tests: 0.
- Execution duration: 115.35 seconds.
- Testing environment: SQLite in-memory.
- Git diff check: Exit code 0.

### Remaining restrictions

- Operational reevaluation remains disabled.
- Dependent synchronization safety restrictions remain active.
- Flutter effective receipt reconciliation is not yet implemented.
- Full MySQL concurrency and mobile integration testing remain pending.
- Final TypeScript and populated conflict detail browser verification remain pending.

### Next milestone

Milestone 4 — Flutter Conflict Review and Effective Receipt Reconciliation.

## Milestone 4-A — Mobile Conflict Review API and Local Persistence

**Verification date:** December 16, 2026

**Status:** Implemented; initial targeted automated verification passed.

### Implemented functionality

- Mobile production conflict review response model.
- Management review state and outcome validation.
- Original conflict receipt identity verification.
- Separate effective application receipt validation.
- Authenticated, live-only conflict review retrieval.
- Account-scoped persistent review metadata.
- Review revision ordering and stale response protection.
- Same-revision evidence consistency validation.
- Terminal review state protection.
- Original production journal preservation.

### Verification results

- Targeted Flutter tests: 10 passed.
- Failed tests: 0.
- Execution duration: approximately 38 seconds.
- Existing local database schema preserved.
- No additional dependencies introduced.

### Remaining restrictions

Management review retrieval does not yet modify the effective applied sequence of the local production journal. Dependent production operations remain blocked, and operational reevaluation remains disabled.

Live API integration, account-switching behavior, storage failure recovery, inventory reconciliation, and consolidated Flutter regression remain subject to further verification.

### Next implementation

Milestone 4-B — Effective Receipt, Journal, and Inventory Reconciliation.

## Milestone 4-A — Mobile Conflict Review API and Local Persistence

**Verification date:** December 16, 2026

**Status:** Implemented; initial targeted automated verification passed.

### Implemented functionality

- Mobile production conflict review response model.
- Management review state and outcome validation.
- Original conflict receipt identity verification.
- Separate effective application receipt validation.
- Authenticated, live-only conflict review retrieval.
- Account-scoped persistent review metadata.
- Review revision ordering and stale response protection.
- Same-revision evidence consistency validation.
- Terminal review state protection.
- Original production journal preservation.

### Verification results

- Targeted Flutter tests: 10 passed.
- Failed tests: 0.
- Execution duration: approximately 38 seconds.
- Existing local database schema preserved.
- No additional dependencies introduced.

### Remaining restrictions

Management review retrieval does not yet modify the effective applied sequence of the local production journal. Dependent production operations remain blocked, and operational reevaluation remains disabled.

Live API integration, account-switching behavior, storage failure recovery, inventory reconciliation, and consolidated Flutter regression remain subject to further verification.

### Next implementation

Milestone 4-B — Effective Receipt, Journal, and Inventory Reconciliation.

## Milestone 4-B — Effective Receipt, Journal, and Inventory Reconciliation

**Verification date:** December 16, 2026

**Status:** Implemented; targeted and consolidated automated regression verification passed.

### Implemented functionality

- Effective application recognition from persisted management review metadata.
- Preservation of original operation requests and conflict responses.
- Separate recognition of effective server responses and application timestamps.
- Reconstruction of the effective applied production sequence.
- Recovery of verified effective application evidence.
- Protection against duplicate journal operations.
- Repeated management review retrieval support.
- Rejection and terminal decision protection.
- Effective predecessor receipt verification.
- Inventory snapshot evidence validation for management-effective production creation.
- Temporary restrictions on dependent production actions and synchronization.
- Conflict review service registration in the Flutter runtime.

### Verification results

- Targeted conflict review tests: 16 passed.
- Consolidated Flutter regression: 116 passed.
- Regression test suites: 11.
- Failed tests: 0.
- Targeted execution duration: approximately 10 seconds.
- Consolidated execution duration: approximately 80 seconds.
- Git diff check: Exit code 0.
- Existing local database schema preserved.
- No additional dependencies introduced.

### Remaining restrictions

Operational reevaluation and dependent operation release remain restricted until integration and rollout verification is completed.

Dedicated effective-receipt inventory scenarios, live API compatibility, account-switching protection, persistence failure recovery, and physical Android device verification remain pending.

### Next implementation

Milestone 4-C — Mobile Conflict Review Interface and Consolidated Testing.

## Milestone 4-C — Mobile Conflict Review Interface and Consolidated Testing

**Verification date:** December 16, 2026

**Status:** Implemented; targeted and consolidated automated regression verification passed.

### Implemented functionality

- Management review panel within the production lifecycle details screen.
- Display of previously persisted management review evidence.
- Authenticated retrieval of updated management review decisions.
- Management review state and revision presentation.
- Separate presentation of original conflict and effective application receipts.
- Local production journal refresh following management review retrieval.
- Inventory reconciliation refresh following effective application.
- Continued restrictions on dependent production lifecycle actions.
- Review retrieval progress and error feedback.

### Inventory safety verification

- Prevention of duplicate reservations following effective application.
- Protection against snapshots missing effective application evidence.
- Protection against mismatched central production identity.
- Protection against inventory snapshots predating effective application.

### Verification results

- Targeted conflict review tests: 20 passed.
- Consolidated Flutter regression: 167 passed.
- Regression test suites: 14.
- Failed tests: 0.
- Consolidated execution duration: approximately 223 seconds.
- Existing local database schema preserved.
- No additional dependencies introduced.

### Remaining verification

Standalone interface static analysis, dedicated conflict review panel interaction tests, live API compatibility, account-switching protection, persistence failure recovery, MySQL concurrency, and physical Android integration remain subject to verification.

Operational reevaluation and dependent synchronization restrictions remain enabled.

### Next implementation

Milestone 5 — End-to-End Integration, Safety Verification, and Operational Rollout.
