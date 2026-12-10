# FeedTrack Mobile Phase 6: Offline Synchronization

## A. Offline Architecture And Audit

The existing runtime uses `OfflineReads`, `OfflineStore`, `OfflineSync`, and `OfflineGateway` with Dio and Provider. It already separates cached reads, queue state, and Laravel writes. Android/iOS/macOS use sqflite. The browser/development fallback uses SharedPreferences and a cross-tab browser lock. Auth tokens already live in secure storage, outside the queue.

| Area | Baseline finding |
| --- | --- |
| Cache | The Dio interceptor saves successful envelopes before endpoint parsing. A malformed payload can replace a valid snapshot. |
| Queue | Production reuses an existing local record by key; general submission makes a new local record for every call, even with the same server key. Operation payloads were not versioned. |
| Concurrency | Account-scoped synchronization guards and pinned bearer tokens already exist. Native locking is in-process; the server ledger remains required for final deduplication. |
| Conflicts | Catalog snapshots protect price, stock and selling unit; a changed production recipe has no corresponding precondition. The UI sometimes offers to discard uncertain outcomes. |
| Security | Scope includes API origin, role, and user ID. Logout hides the queue and clears read snapshots but retains unresolved operations. Native storage should explicitly exclude offline records from Android backups. |
| Verification | Prior tests use fake API clients and preferences storage. Native device storage and concurrent staging MySQL behavior still need independent validation. |

Implementation order: pin regressions, persist only parsed snapshots, deduplicate and version queue entries, tighten retry/discard policy, protect new production drafts from recipe changes, then run the prior phase regressions.

The follow-up audit found four gaps in the existing implementation. A malformed write response could leave an operation unretryable. Background production treated a temporary server error as a manual failure. An unreadable JSON record could block unrelated queue entries. Production used a temporary connection notice even while cached data remained visible. The audit also found that a partial order confirmation could delay recording a valid saved ID and that a pre-ledger production token could not prove its original recipe.

## B. Offline Eligibility Matrix

| Workflow | View cached | Prepare/queue | Server rule |
| --- | --- | --- | --- |
| Production catalog, formulation, raw inventory, batch history, orders and summaries | Yes, after validated reads | Read only | Inventory displayed offline is not current stock. |
| Regular production batch | Existing saved batch history | Yes, with a recipe version | Laravel locks the recipe and inventory, verifies the version, validates the deduction and confirms the batch. |
| Cashier catalog, stock, receipts, order queue and summaries | Yes, after validated reads | Read only | A cached receipt is a previously saved record, not a new receipt. |
| Walk-in sale | Saved sale/receipt | Yes, with price, unit, and stock expectations | No confirmed payment or stock movement until Laravel accepts. |
| Customer catalog, own orders and service requests | Yes, once an approved session is open and a snapshot exists | Read only | Phase 2 continues to require a live account check on customer cold-start. |
| Customer feed order | Own saved order | Yes, with catalog expectations | Laravel sets the confirmed reference, price and status; order creation does not deduct stock. |
| Custom feed, corn cracking/milling, copra milling | Own saved requests | Yes | Requests start pending and do not create production, sales or stock deductions. |
| Profile update, registration/login, account/role approval, correction/void, price changes, inventory adjustments, linked-order payment, order edits/cancel and physical delivery | Private reads where existing | No | All these mutations remain online-only. |

## C. Local Database Structure

Native storage uses the existing sqflite `feedtrack-offline.db`, schema version 1. No new tables or migration are required. It has `snapshots`, `operations`, and `metadata`. Each table stores JSON `value` and `updated_at`, keyed by the composite `(scope, record_key)`. Scope is the configured API base, authenticated role, and user ID. Snapshot keys use the full read URI, including valid query parameters; operation keys are local UUIDs; metadata uses `last_sync`.

Operation metadata includes kind, immutable submission key/payload, `payload_version`, creation time, attempt count, last/next attempt, state, error code, server ID and reference, optional status and integer centavo total, and refresh flag. Existing missing versions decode as version 1 and old decimal totals remain readable. Unknown versions and unreadable rows are retained, not executed. Explicit catalog review preserves superseded payloads, creates a new server submission key, and updates the same local record for traceability. Browser/development preferences use the same logical records.

## D. Synchronization Workflow

1. Dio associates validated GETs with the current account and scope generation. The endpoint parser must succeed before the raw server JSON replaces the snapshot. An offline response never rewrites the cache timestamp. Read-cache failure leaves the successful live data usable and surfaces a cache warning.
2. Connectivity events, launch, resume and Check and Sync reach the same coordinator. It probes Laravel, then revalidates the account before draining and pins that bearer token to the work. Selecting another account invalidates the old generation.
3. A scoped lock deduplicates enqueue by kind and submission key, compares canonical payloads, and prevents overlapping drains. Ready entries are taken in creation order, without passing an older queued entry in backoff. Approved operations are independent creates; no offline action can reference a local-only transaction as if it were a server record. Foreground production uses the existing per-key lock.
4. The coordinator saves Syncing before HTTP. On restart, it can recover that record with the same key. Retryable failures, malformed confirmations and queued production 5xx responses use bounded exponential backoff, including numeric `Retry-After` if longer. After five attempts the write requires an explicit retry. Authorization failure stops the drain. Interactive production server errors retain their explicit retry flow.
5. A valid server ID confirms the write. A partial order response can confirm the ID before its details load. Synced state is saved before receipt, history, or cache refresh. The persisted refresh flag lets a later sync retry the reads. Sync Center shows reachability, pending/failed/review counts, and the last snapshot or synchronization time. Production keeps the cached-data warning visible while offline, including during a reconnect check, and distinguishes pending retries from failures.

## E. Laravel Idempotency

| Eligible write | Existing authoritative protection |
| --- | --- |
| POST `/api/production-batches` | Submission ledger, actor-scoped production constraint and atomic inventory transaction. The optional recipe fingerprint uses current locking reads of both the formulation and ingredient rows. A recipe-bound token for a pre-ledger batch requires review when its original recipe cannot be verified. |
| POST `/api/sales` | Ledger, scoped sale submission token, catalog guard, locked inventory and payment transaction. Only walk-in sales are queued. |
| POST `/api/orders` | Ledger and customer-scoped submission token; replay returns the same order ID under the same owner. |
| POST `/api/service-requests` | Ledger and unique customer/submission-token pair. No production or inventory side effects. |

The existing `mobile_submissions` ledger keys by actor, route and submission UUID, stores a canonical request hash and known response under a database transaction, and returns 409 if that key is reused with materially different data. Auth and role middleware run first. A confirmed replay is resolved from the ledger before checking current catalog or recipe values, so a response lost after commit does not create another stock movement or payment. The optional recipe field and response metadata are backward-compatible; no Laravel routes or migrations were added.

## F. Conflict Handling

- Pricing, stock and selling-unit expectations are evaluated under Laravel locks. Confirmed catalog conflicts can be reviewed against live values. A changed selling unit or inadequate payment requires a new correctly prepared draft. Review never silently changes cash received.
- The recipe fingerprint covers formula identity, base quantity/unit, and ingredient IDs/quantities. A stale fingerprint produces `formula_changed` before inventory writes. Prepare a new batch against the current recipe.
- Legacy app queue entries missing the required recipe or catalog snapshot, unsupported payload versions, key mismatches and validation failures are retained for review. Corrupt stored queue rows remain on disk and are reported without preventing valid rows from syncing. A previously attempted ambiguous entry cannot be discarded merely because a later response is unavailable. Clean unsent drafts or known pre-write rejections can be explicitly discarded.
- An ambiguous timeout or invalid confirmation is not a rejection or a success. Replay uses the original payload and key. Confirmed stock, prices, payments and references are only sourced from Laravel.

## G. Security And Retention

- Secure storage continues to hold the token and authorized cached staff profile. SQLite does not contain passwords or bearer tokens. Runtime requires current Laravel eligibility before replay. Protected account denial keeps the Phase 2 sign-out behavior.
- When logout clears the authenticated account, the app removes the active local scope and clears the prior read snapshots. It retains scoped queue/history records so uncertain or unsent operations are preserved. Each account can access only its own data. Only the matching approved account can resume its queue.
- Android uses app-private storage with cloud backup and device-transfer exclusions for the database and preferences. The native database is not independently encrypted by FeedTrack beyond platform protections; no confidentiality claim is made for a rooted/unlocked compromised device. Browser preferences are a development fallback, not a substitute for native app-private storage.
- Pending or uncertain data is not automatically purged. Confirmed local history is retained with its server reference; future organization-wide retention or encrypted database requirements require device-policy review.

## H. Files Modified

| Checkout | Files | Change |
| --- | --- | --- |
| Flutter | `lib/api/api_client.dart`, `lib/api/api_exception.dart` | Post-parse cache writes and retry hints. |
| Flutter | `lib/services/feed_service.dart`, `lib/services/feed_formula_service.dart`, `lib/services/inventory_service.dart`, `lib/services/order_service.dart`, `lib/services/sale_service.dart`, `lib/services/service_request_service.dart`, `lib/services/production_batch_service.dart`, `lib/services/dashboard_service.dart` | Use the existing endpoint parsers before caching. |
| Flutter | `lib/offline/offline_operation.dart`, `lib/offline/offline_reads.dart`, `lib/offline/offline_sync.dart`, `lib/offline/offline_runtime.dart` | Versioned scoped queue, deduplication, ordering, eligibility and recovery. |
| Flutter | `lib/offline/offline_gateway.dart`, `lib/offline/offline_widgets.dart` | Exact conflict previews, safe actions, sync counts, and unconfirmed feedback. |
| Flutter | `lib/models/feed_formula.dart`, `lib/models/transaction_requests.dart`, `lib/screens/production/production_entry_form.dart` | Validate the recipe, carry its fingerprint, and require it for new offline recipe drafts. |
| Flutter | `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/res/xml/offline_data_extraction_rules.xml` | Exclude local queue and related data from Android backup/transfer. |
| Flutter | `test/auth_api_test.dart`, `test/offline_sync_test.dart`, `test/offline_feedback_test.dart`, `docs/PHASE_6_OFFLINE_SYNCHRONIZATION.md` | Regressions, UI feedback and audit report. |
| Laravel | `app/Models/FeedFormula.php`, `app/Http/Controllers/Api/FeedFormulaApiController.php`, `app/Http/Requests/Production/StoreProductionRequest.php`, `app/Services/ProductionBatchService.php`, `tests/Feature/ProductionApiAuthorizationTest.php` | Recipe fingerprint, validation under lock, and conflict/replay tests. |

The follow-up changed `lib/offline/offline_sync.dart`, `lib/offline/offline_store.dart`, `lib/offline/offline_gateway.dart`, `lib/offline/offline_widgets.dart`, `lib/services/order_service.dart`, and `lib/screens/production/production_dashboard.dart`. Flutter regressions are in `test/offline_sync_test.dart`, `test/offline_store_test.dart`, and `test/dashboard_wiring_test.dart`. Laravel follow-up changes are limited to `app/Services/ProductionBatchService.php` and `tests/Feature/ProductionApiAuthorizationTest.php`.

## I. Automated Testing

| Check | Result |
| --- | --- |
| `flutter pub get` | Passed; no new packages. |
| `flutter analyze` | Passed; no issues found. |
| `flutter test --no-pub --reporter expanded` | 144 passed, 0 failed. The follow-up reproductions covered malformed confirmations, production retry, order confirmation before detail refresh, corrupt queue data, and the persistent Production warning. |
| Targeted Laravel feature tests | 122 passed, 0 failed, 0 skipped, with 883 assertions. Includes all four replay paths, changed payload, price and recipe, the pre-ledger production conflict, role and account gates, ownership, and stock and payment effects. |
| Disposable local MySQL 8.4.6 recipe isolation | Two connections reproduced an older read snapshot under REPEATABLE READ. The production endpoint returned 409 `formula_changed` after the other connection committed an ingredient edit. Raw stock remained 500.00 kg and no batch or finished stock was created. |
| Disposable local MySQL 8.4.6 submission concurrency | Independent authenticated workers released together replayed identical production, sale, order and service-request submissions. Each pair returned one confirmed ID and one replay. Production deducted stock once. The sale recorded one payment and reduced stock from 10 to 8. Orders and requests kept stock unchanged. Two distinct sales competing for the last two units yielded one confirmation, one HTTP 409, one payment and zero remaining stock. |
| `php artisan route:list --path=api --except-vendor` | Passed; the existing 30 routes remain. |
| Android manifest and backup-rule XML parsing | Passed on the host. Native installation, backup and storage were not exercised. |

Laravel tests used a new SQLite file, an empty DB URL, a separate config-cache path, and forward-only migrations. Test transactions rolled back against that fixture. MySQL checks used disposable loopback fixtures. Host Flutter tests used fake HTTP clients and the preferences test double. Native sqflite installation and upgrade behavior remain device verification items.

## J. Physical Android And Staging Checks

Pending: ADB found no attached Android device. No operational data was used. On an approved staging backend, run `php artisan serve --host=0.0.0.0 --port=8000` and launch Flutter with `flutter run -d DEVICE_ID --dart-define=FEEDTRACK_API_BASE_URL=http://YOUR_LAN_IPV4:8000/api`. Load the catalog and relevant screens as each role, disconnect, inspect cache timestamps, save safe drafts, force-stop, reconnect and verify server references, one stock deduction, one payment, and unchanged unrelated stock. Repeat with a revoked token and with another signed-in account. Confirm Android backup/restore does not export offline data.

For staging MySQL concurrency validation, use disposable fixture accounts, recipes and stock only. From independent clients, simultaneously send identical UUIDs and bodies for a production batch, walk-in sale, customer order and service request. Repeat with the same UUID and changed data. Assert one confirmed ID, one inventory movement or payment where applicable, and a 409 for changed payload. Separately submit two different sale keys competing for stock sufficient for only one. Assert one confirmation, one rejection and nonnegative stock. Kill the client after request acceptance and verify an identical retry returns the same confirmation. Local MySQL verification used forward-only migrations and the isolated harness in `.dart_tool/mobile-phase6/mysql/`. Staging remains a separate release check.

## K. Outstanding Issues

- Native SQLite lifecycle, Android backup behavior, offline airplane-mode workflow, staged Android/Laravel parity and MySQL locking under simultaneous requests are not yet operationally verified.
- The queue does not implement arbitrary dependent writes, background OS scheduling while the app is terminated, or offline staff delivery/linked-order payment.
- A pre-version draft with an uncertain prior outcome may require a manual server-history check. If an order was confirmed with an ID-only response, Sync Center retains the confirmed server ID and the official order number is available from order history or View Order.

## L. Phase 7 Readiness

Phase 7 can proceed against the verified APIs and sync states. Physical-device and concurrent staging MySQL checks remain release gates.
