# FeedTrack Phase 5G production handoff

## Current API contract

Production Staff signs in through the existing mobile authentication flow and sends its Bearer token on the protected endpoints. Download `GET /api/feeds` for feed identifiers and `GET /api/inventory` for authorized balances. The feed-formulation endpoints provide the recipe, raw material identifiers and availability, and the revision token. These responses are separate reads. Inventory may change between them.

| Endpoint | Purpose |
| --- | --- |
| `GET /api/feed-formulas/{feed}/options` | Usable formulation IDs, names, reference weights, versions, and opaque `formula_version` hashes |
| `GET /api/feed-formulas/{feed}` | Recipe, category, density, reference weight, optional expected loss, and raw material quantities and stock. Supply `formula_id` to select a record explicitly. |
| `GET /api/feed-formulas/{feed}?formula_id=…&planned_quantity=…` | Server-calculated ingredient requirements, rounded total input, physical and reserved stock, remaining available stock, and shortage indicators |
| `POST /api/production-batches` | Existing one-step measured posting. Includes the feed and recipe identifiers, recipe revision, business date, intended quantity, actual ingredient use and output, and loss information. |
| `GET /api/production-batches` | Existing paginated mobile history for one-step and legacy work. |

Weight fields in the preview use decimal strings. `current_stock` is physical stock. Capacity checks use `available_stock`, which subtracts reservations. A feed without a usable recipe returns 404. An explicit mismatched recipe or an invalid planned quantity returns 422. A stale recipe on the existing mobile submission path returns 409 with `formula_changed`. Client requests cannot override the server's recipe calculations or current stock.

## What the mobile app stores

| Capability | Existing implementation |
| --- | --- |
| Formulation cache | `lib/services/feed_formula_service.dart` loads formulation options and details through `ApiClient.getValidated`. `lib/offline/offline_reads.dart` stores validated responses by API base URL, account role, user ID, and full request URI, including `formula_id` when supplied. An offline device can open a previously loaded recipe or the cached default if its options list was unavailable. |
| Inventory cache | The same `snapshots` store holds validated `/inventory` responses and stock values embedded in formulation details. These are separate, timestamped reads. They are inventory snapshots and do not track local reservations or predict the results of queued submissions. |
| Local calculation | `lib/models/production_quantities.dart` scales cached recipe quantities in integer grams using largest remainders and raw material ID as the tie-breaker. `lib/screens/production/production_entry_form.dart` recomputes planned production, total formulated input, allowance, and ingredient requirements locally. It marks the preview when offline. `lib/models/feed_formula.dart` preserves physical, reserved, and available stock. When reservation data is missing, the form shows physical stock and labels availability unverified. The server checks current availability at posting. |
| Authentication | `lib/services/storage_service.dart` stores the Bearer token and saved profile using secure storage. `AuthService.getCurrentUser` checks `/api/mobile/auth/me` and can restore an approved Production Staff profile on transport failure when the same saved token still exists. Synchronization requires a validated server session. |
| Pending measured production | `OfflineSync.submitProduction` in `lib/offline/offline_sync.dart` persists saved one-step measurements to the account-scoped `operations` store. `lib/offline/offline_operation.dart` records the payload, submission identifiers, status, attempts, and any server receipt. Queued records survive application restart and reload for the same account. Unsaved form measurements exist only in memory. |
| Synchronization | `OfflineSync` checks server reachability, restores the account queue, validates the session before replay, and records confirmation or errors for Sync center. `OfflineGateway.send` delegates batch submissions to `ProductionBatchService.createBatchReceipt`. Its refresh path reloads batch history, inventory, critical inventory alerts, and feed data after server confirmation. |

`lib/offline/offline_store.dart` keeps `snapshots`, `operations`, and `metadata` in `feedtrack-offline.db` on Android, iOS, and macOS. Each SQLite table uses `(scope, record_key)` and stores JSON values with timestamps. Other targets use persistent SharedPreferences keys for the same records. Local storage has no lifecycle batch or per-batch sequence records.

For current mobile submissions send one UUID through `submission_token` or `Idempotency-Key`. If sending both, send matching values. Save the key and exact payload before the first attempt. Retry with that same key and payload after interruption. The server scopes the key to the account and operation, rejects changed payloads with 409, and adds `Idempotent-Replay: true` when replaying a saved response. Measured posting saves the deductions and finished stock in a single transaction. Recipe edits invalidate the old recipe revision for new postings, while saved deduction snapshots preserve the posting history.

## Lifecycle synchronization design

`app/Http/Controllers/Production/ProductionController.php` exposes the web lifecycle through session-authenticated routes. Every lifecycle transition currently requires server connectivity.

| Operation | Existing route | Laravel service method |
| --- | --- | --- |
| Create and reserve ingredients | `POST /production/batches` | `ProductionLifecycleService.createBatch` |
| Start and consume reserved ingredients | `PATCH /production/batches/{production}/start` | `ProductionLifecycleService.startProduction` |
| Finish and await results | `PATCH /production/batches/{production}/finish` | `ProductionLifecycleService.finishProduction` |
| Complete and post actual output | `PATCH /production/batches/{production}/complete` | `ProductionLifecycleService.completeProduction` |
| Cancel a pending batch and release reservations | `PATCH /production/batches/{production}/cancel` | `ProductionLifecycleService.cancelPendingBatch` |

The lifecycle uses server-side state and locked inventory, and create saves an immutable formulation snapshot with the recipe revision, calculated quantities, and the available stock observed by the server. Mobile history excludes these lifecycle records. Flutter can save fully measured one-step entries offline, then post them through the existing mobile endpoint when the server is reachable. Laravel's `ProductionBatchApiController.store` posts those entries through `app/Services/ProductionBatchService.php` and its `create` method. Pending lifecycle batches cannot currently be created or managed from the Flutter queue.

Phase 5H needs authenticated lifecycle routes in Laravel `routes/api.php`, backed by `app/Services/ProductionLifecycleService.php`. Extend `lib/offline/offline_store.dart` with persistent local batch and ordered operation records, migrate existing storage, and extend `offline_operation.dart`, `offline_sync.dart`, and `offline_gateway.dart` to persist and replay transitions. Connect `lib/services/production_batch_service.dart`, `lib/providers/production_batch_provider.dart`, and the production entry and history screens to that lifecycle flow. Keep using the existing formulation and inventory snapshots for local previews.

On the server, add durable device-batch mapping and ordered operation/replay records linked to the `production` row. The `production` table already stores lifecycle state and the immutable deduction snapshot. `mobile_submissions` stores current mobile replay outcomes, and `inventory` holds physical stock and reservations. Preserve the one-step endpoint for already-queued entries. The lifecycle API needs the following contract.

1. The device assigns one batch UUID when it records the local batch. It assigns a separate operation UUID and monotonic sequence to each create, start, finish, complete, or cancel record. The backend associates the batch UUID with the authorized producer and canonical batch ID. A replay with the same operation UUID returns the original outcome, and reuse with different content returns 409.
2. On create, validate the submitted formula revision and recompute requirements from the canonical recipe. Store the server-built immutable snapshot. Apply each next operation in sequence through the existing lifecycle and reject missing predecessors or invalid transitions. An operation and any inventory movements commit together. A retry of one operation must never repeat a reservation, deduction, release, or finished-stock addition.
3. Retain the device-reported time as a separate claimed event time with an explicit timezone offset. Validate format, ordering, and the allowed clock-skew policy. Persist server receipt or application timestamps independently. The device time never determines stock availability or authorizes a lifecycle transition.
4. Preserve the original device records through a conflict. A recipe revision change, insufficient usable stock, or incompatible server state should return a structured conflict with the rejected operation, expected revision or state, and applicable shortages. Flutter keeps the payload, identifiers, and sequence pending review and pauses only that batch. A future server-side reconciliation record should retain the original payload and a separate authorized decision, actor, and reason. Approved reconciliation must still use the same locked inventory services and reject negative stock.
5. Before rollout, test concurrent and offline replay with two clients competing for ingredients, interrupted responses, out-of-order transitions, repeated completion or cancellation, recipe edits after download, expired sessions, and the conflict review path. Update Flutter to load and display lifecycle records separately from pending local events, send operations in order per batch, and refresh stock after confirmation.

The ordered mobile lifecycle endpoints, conflict review workflow, and separate offline event timestamps are follow-on work.
