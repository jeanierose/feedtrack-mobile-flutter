# FeedTrack Phase 4 offline operation and synchronization

## Delivery status

| Feature | Status | Behavior |
| --- | --- | --- |
| Account-scoped caching and durable drafts | Implemented and tested | Flutter stores timestamped snapshots, draft payloads, and synchronization metadata. The app scopes all records by backend, role, and account, and clears the previous account's snapshots on switch or sign-out. |
| Connectivity and synchronization | Implemented and tested | `connectivity_plus` signals network changes. Laravel's existing health endpoint confirms reachability. A single worker checks the session, sends the original payload and key, saves Laravel's confirmation, and refreshes affected records. |
| Production Staff | Implemented and tested | Cached catalog, formulations, inventory, and batch history are available when previously fetched. Staff can save batch drafts. Laravel validates the current formulation and stock and applies inventory movements when it records the batch. |
| Cashier | Implemented and tested | Cashiers can view cached confirmed sales and receipts and prepare cash drafts. Laravel checks current price, selling unit, stock, and payment. A conflict requires review. Receipt access uses a confirmed sale ID. |
| Customer | Implemented and tested | Cached feed catalog, order statuses, and request history remain available. Customer drafts synchronize as feed orders or special-service requests and display the resulting Laravel reference. Changed price or stock requires confirmation before a replacement order is sent. |
| Mobile submission protection | Implemented and tested | Laravel compares request fingerprints under a unique account, operation, and key. Business writes and the final confirmation share a transaction. Concurrent tests used two Laravel workers against disposable MySQL. |
| Android device acceptance | Implemented but awaiting live verification | The Android path uses `sqflite` and Flutter Secure Storage. Install and test on a device before rollout. |

Order edits, cancellations, order-linked payments, and physical delivery remain online actions. Order-linked payments use the replay ledger when a token is supplied. Existing delivery confirmation remains idempotent.

## Local schema

Android uses `feedtrack-offline.db` schema version 1. Each table contains `scope TEXT`, `record_key TEXT`, `value TEXT`, and `updated_at TEXT`. The composite key is `(scope, record_key)`.

| Table | Record key | JSON value |
| --- | --- | --- |
| `snapshots` | API URL, including query parameters | API response and UTC capture timestamp |
| `operations` | Locally generated UUID | Type, original serialized request and submission key, created and attempted times, next attempt, status, attempts, error, and optional server ID, label, total, and status |
| `metadata` | `last_sync` | Last server confirmation timestamp in UTC |

Chrome stores the same rows in persistent, origin-scoped browser storage through the existing preferences plugin. Browser Web Locks prevent two tabs from draining the same account's queue together. The native app serializes work within its running synchronization manager. The application shares its existing Dio client and a single health probe across sign-in, dashboard requests, and synchronization. Flutter Secure Storage holds the existing Sanctum token and the last approved profile used for offline startup. Snapshot and draft storage holds neither passwords nor access tokens.

## Queue and server behavior

- The queue saves the draft before sending it. It restores Pending and Synchronizing entries after a restart and retries with the same exact payload and key. Only a valid Laravel record ID changes the status to Synced.
- Transport and server failures use bounded exponential backoff. The automatic write limit is five attempts. A pending queue continues low-frequency reachability checks while the app is active. Authorization, validation, and business conflicts stop automatic writes.
- If the server outcome is uncertain, the UI says it is awaiting confirmation. A timed-out transaction stays eligible for a replay with the same key. The UI prevents discarding an unresolved attempted write.
- Sale and order expectations include the price, selling unit, and stock seen at entry. Laravel locks and compares current records before writing. The review dialog shows current stock, price, and total. Accepting a verified conflict creates a new submission key because the replacement has different reviewed conditions.
- Laravel's `mobile_submissions` ledger stores the authenticated actor, operation, UUID, request fingerprint, response, and creation time. Production tokens are unique by producer. The API preserves the existing production token and scopes new sale and order keys before using existing service constraints.
- A matching replay returns the original reference. Order replays also return the current state of the saved order. Changing the payload under an accepted key or a recorded offline conflict returns HTTP 409. Ordinary form validation failures may still be corrected under the prior online client contract.
- Pre-ledger sale, order, and service-request tokens that cannot be reliably fingerprinted require review if they match an existing record. Legacy production batches can be checked against their recorded effective details.
- The shared Sync center shows Online, Offline, or Checking, pending and failed operations, conflict review, retry, synchronized references, and the last confirmation time. Stale inventory and prices are labeled when shown offline.

## Files created and modified

**Flutter**

- Created `lib/offline/offline_store.dart`, `offline_reads.dart`, `offline_operation.dart`, `offline_sync.dart`, `offline_runtime.dart`, `offline_gateway.dart`, `offline_lock.dart`, `offline_lock_web.dart`, and `offline_widgets.dart`.
- Updated `lib/main.dart`, `lib/app/app.dart`, `lib/app/feedtrack_ui.dart`, `lib/api/api_client.dart`, and `lib/api/api_exception.dart`.
- Added `lib/providers/account_notifier.dart` and updated `lib/providers/{auth,feed,inventory,production_batch,dashboard,sale}_provider.dart`, `lib/models/transaction_requests.dart`, and `lib/services/{api_health,auth,storage,order,production_batch,sale}_service.dart`.
- Updated `lib/screens/{cashier/cashier,customer/customer,production/production}_dashboard.dart` and `lib/screens/orders/customer_order_actions.dart`.
- Added `test/offline_store_test.dart` and `test/offline_sync_test.dart`, and extended `test/auth_api_test.dart`.

**Laravel**

- Added `app/Http/Middleware/RememberMobileSubmission.php` and `app/Services/OfflineCatalogGuard.php`.
- Added `database/migrations/2026_11_26_000001_create_mobile_submissions_table.php` and `2026_11_26_000002_scope_production_submission_tokens.php`.
- Updated `routes/api.php` and added regressions in `tests/Feature/OfflineSubmissionTest.php` and `ProductionApiAuthorizationTest.php`.
- The middleware extends the existing POST routes for batches, walk-in sales, orders, service requests, and order-linked sales. The API route listing still contains 29 routes.

## Verification and deployment limits

- Flutter formatting and analysis passed, all 71 Flutter tests passed, and the Flutter web build completed.
- Focused Laravel regression testing passed 45 tests and 439 assertions. The full isolated Laravel suite recorded 322 passes, 11 skips, and the same six existing SVG chart and PDF layout failures reported in Phase 3.
- Two Laravel workers used a fresh, disposable MySQL database to replay all four supported writes and an order-linked sale concurrently. Each replay returned one saved reference. Raw material and finished stock reconciled. Repeated physical delivery left stock unchanged.
- Four Chrome scenarios passed with zero browser runtime exceptions. The customer service draft and its local ID survived a page reload with Laravel blocked. The customer order stayed local until reconnection returned its authoritative total. A cashier draft at ₱37.50 required explicit review when the price rose to ₱45.00, then produced one saved receipt and one stock deduction. A 5 kg production draft left inventory unchanged while offline, then consumed 5 kg of raw material and added 5 kg of finished stock after Laravel confirmed it.
- Chrome used a separately isolated SQLite database. The Flutter app was served from localhost while API access was blocked and restored. Browser persistence is scoped to the same browser profile and origin. The browser needs a secure context with Web Locks, and the app shell must be available to start a new web session.
- Apply the two Laravel migrations before enabling the new mobile build. Both migrations were exercised on disposable SQLite and MySQL databases. Android acceptance should cover offline cold start, SQLite and secure-storage survival across process termination, reconnect and resume, and a fresh login after the account has been disabled.
