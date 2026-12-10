# FeedTrack Mobile Phase 3: Production Staff

## A. Existing Feature Audit

The starting point is the existing Flutter production dashboard, its role-scoped Provider stores, and the Laravel contracts documented in Phases 1 and 2.

| Area | Baseline finding |
| --- | --- |
| Home | Server-backed all-time output and delivery counts, stock preview, alerts bell, and lazy loading. No explicit daily production metric, recent batch list, or pending order count on Home. |
| Production Entry | Real catalog and formulation reads, validated kg/sack input, server-authoritative write, duplicate protection, and post-write refresh. Submission always used the current device date. |
| Raw material usage | Batch details and the web and mobile reports use actual deduction snapshots. No authorized standalone usage endpoint. Mobile reports do not separate daily usage or daily coverage gaps. |
| Inventory | Read-only stock, units, category, threshold, and filtering. Low-stock alerts use Laravel thresholds. Reports omit the overall inventory record counts by stock type. |
| Orders and deliveries | Real order list and persisted detail. Existing Laravel permissions allow Production Staff to approve pending orders and confirm physical delivery only after the order has a completed sale and payment. Cashier handles payment and sale; delivery does not deduct stock. |
| Reporting and history | Saved history is paginated and preserves status, quantities, and material snapshots. Summary totals exclude voided rows but unlike the web production report do not explicitly restrict totals and charts to completed statuses. |
| Custom production | Existing administrative web workflow. No mobile custom-production write permission. |
| Verification | Automated behavior is distinct from persistent MySQL record parity and physical Android acceptance. |

Implementation plan: extend the existing summary response with a server-dated daily snapshot; expose it in Home and Reports. Expose the production date already supported by the batch API. Reuse read-only inventory and existing batch/history widgets. Add targeted regression tests before changing the affected paths, then rerun the Flutter and isolated Laravel suites.

## B. Objective Alignment

| Objective | Requirement | Development status | Evidence |
| --- | --- | --- | --- |
| 3.2.1.1 | Daily raw material usage | Recorded with production; no standalone deduction. Reports show saved daily and all-time usage, with missing snapshots called out. | `ProductionBatchService`, `RawMaterialUsageReportService`, production summary API, `DashboardSummaryTest`. |
| 3.2.1.2 | Feed production | Existing categorized catalog and formulation preview now include an editable production date and ingredient stock balances. Saves use the same kg/50 kg sack contract. | `production_entry_form.dart`, `ProductionApiAuthorizationTest`, `ProductionFlowTest`, `dashboard_wiring_test.dart`. |
| 3.2.1.3 | Completed orders and deliveries | Staff can confirm delivery only after a completed sale/payment; approval is the separate, previously authorized handoff to payment. | `OrderWorkflowService`, `OrderSalesApiAuthorizationTest`, order detail widget tests. |
| 3.2.2.1 | Inventory records | Read-only Stock tab shows raw/finished records, quantities, units and reorder thresholds. Successful production refreshes stock. | `InventoryApiController`, `ProductionApiAuthorizationTest`, inventory widget and parser tests. |
| 3.2.2.2 | Received orders | Order Queue shows line quantities and saved statuses with refresh and detail navigation. No customer or payment operations added. | `OrderApiController`, `OrderSalesApiAuthorizationTest`, `dashboard_wiring_test.dart`. |
| 3.2.2.3 | Production and inventory summaries | Home shows daily output, batch count, pending orders and recent batch history. Reports show dated usage, 14-day output, category totals, and counts of raw/finished stock records. | `DashboardSummaryController`, `DashboardSummaryTest`, production report widget test. |
| 3.2.3 | Low-stock alerts | Existing stock bell and report alerts use configured Laravel thresholds, with empty and error states. Alerts refresh after production. | `InventoryApiController`, `ProductionApiAuthorizationTest`, stock bell widget tests. |

## C. Backend Integration

Paths below are relative to `/api`. Protected calls use Sanctum, the Phase 2 account eligibility middleware, and the existing endpoint roles. SA = Super Administrator, A = Administrator, P = Production Staff, C = Cashier, U = Customer.

| Method and path | Allowed roles | Input and response |
| --- | --- | --- |
| GET `/feeds` | Public catalog | Feed ID, name, category, selling unit, price and stock fields. |
| GET `/feed-formulas/{feed}` | P | Feed ID. Returns formula base quantity/unit and ingredients with `quantity_kg`, `current_stock`, `unit` and `reorder_level`; 404 when unavailable. |
| POST `/production-batches` | P | `feed_id`, `batch_date`, `target_quantity` or `sacks` and a submission UUID from Flutter. Laravel returns 201 with identifier, batch code and total kilograms, or a validation/error response. |
| GET `/production-batches` | SA/A/P | Optional page. Returns saved dates, feed, category, weight, status, deduction snapshots and available before/after balances; top-level `next_page`. |
| GET `/dashboard/production-summary` | SA/A/P | Existing totals, order/delivery counts, charts and material usage. Adds `data.today` with server `date`, `feed_produced`, `production_batches`, `raw_material_usage` and `missing_material_snapshots`. |
| GET `/inventory`, GET `/alerts/critical-inventory` | SA/A/P/C | Current inventory records or threshold-matching records with stock quantity, measurement unit, reorder threshold and derived status. |
| GET `/orders`, GET `/orders/{order}` | SA/A/P/C/U | Saved line quantities, order/payment/delivery state and authorized operational customer fields. U is restricted to its own orders. |
| PATCH `/orders/{order}/delivery-status` | SA/P | Existing legacy contract: `delivery_status: completed` approves a pending order; it does not record physical delivery. |
| PATCH `/orders/{order}/delivery` | SA/P | No request body. Confirms physical delivery once for a completed, paid order with a saved active sale. |
| POST `/orders/{order}/complete-sale` | SA/A/C | Existing sale/payment path. P cannot call it. No Phase 3 changes. |

## D. Files Modified

| Checkout | Path | Change |
| --- | --- | --- |
| Flutter | `lib/models/dashboard_summary.dart` | Parse the additive daily summary without inventing values when an older API does not return it. |
| Flutter | `lib/providers/dashboard_provider.dart` | Share concurrent summary reads and refresh again after a successful write if an older read was already in flight. |
| Flutter | `lib/screens/production/production_dashboard.dart` | Add daily metrics, recent batch preview, order line quantities and inventory snapshot to the existing views. |
| Flutter | `lib/screens/production/production_entry_form.dart` | Add production date selection and ingredient stock readouts; retain Laravel validation and the existing submission UUID. |
| Flutter | `test/dashboard_wiring_test.dart` | Cover the selected date, quantity validation, insufficient stock, saved confirmation, daily data, inventory summary and concurrent refreshes. |
| Flutter | `docs/PHASE_3_PRODUCTION_STAFF.md` | Baseline audit, verified contracts, implementation results and staging checklist. |
| Laravel | `app/Http/Controllers/Api/DashboardSummaryController.php` | Add a daily summary using the existing report service and align output aggregates with web completed-status filtering. |
| Laravel | `tests/Feature/DashboardSummaryTest.php` | Verify real zero/empty values, decimal weights, dated deductions, missing snapshots, and exclusion of pending and voided records. |

## E. Inventory And Production Rules

- Regular production is a Laravel transaction. It validates the formulation and input, locks and deducts material stock, writes the batch and deduction snapshot, increases finished stock, and records the audit entry. The on-device formulation preview is not authoritative.
- The existing submission UUID, producer scope, and server replay protection prevent a second stock movement for a repeated request. The current app submission guard and existing recoverable submission handling were kept.
- Corrected batches are represented by the current record and snapshot, not by adding old and new movements together. Voided batches remain visible in history but are excluded from aggregate output and usage. Mobile batch counts count records; the web report's legacy batch-count field is sack-derived, so those counters should not be compared as identical units.
- Customer-supplied custom production changes neither mill ingredient stock nor regular finished stock. MBRLC-supplied custom production deducts the saved mill ingredients only. Neither custom production path was opened to mobile staff.
- The existing checkout/sale flow owns payment and its stock effect. Delivery confirmation updates the delivery timestamp and actor under a database lock and records one audit entry. Repeating delivery confirmation does not deduct inventory.

## F. Automated Testing

| Check | Result |
| --- | --- |
| `flutter pub get` | Passed; no dependency changes. |
| `flutter analyze` | Passed; no issues found. |
| `flutter test --reporter expanded` | 114 passed, 0 failed. Includes the existing Phase 1/2 authentication and route checks. |
| Targeted Laravel feature tests | 113 passed, 0 failed, 0 skipped; 866 assertions. Included the production, custom production, inventory, formulation, summary, order/delivery authorization, and mobile auth/submission suites. |
| PHP syntax validation | Passed for the changed controller and feature test. |

Before implementation, the date and daily-summary regressions reproduced their missing behavior. All Laravel database tests used isolated in-memory SQLite with an empty DB URL and a separate config-cache path. No migrations or writes were made against operational MySQL.

## G. Physical Android And Record Parity

Pending. `adb devices -l` reported no attached devices. No live write was attempted.

1. Start the approved staging API with `php artisan serve --host=0.0.0.0 --port=8000`. On the same network, run `flutter run -d DEVICE_ID --dart-define=FEEDTRACK_API_BASE_URL=http://YOUR_LAN_IPV4:8000/api` with the actual device ID and reachable host IPv4.
2. Sign in with an approved Production Staff account. Compare Home, Stock (both types), Order Queue, Reports, and the low-stock bell to the same staging records in the web dashboard.
3. Submit a test production batch with a known formula and date. Compare the saved ID, date, weight, ingredient movement and finished feed increase in mobile history and the corresponding web records. Submit an insufficient-stock case and confirm no batch or stock change persists.
4. On a staging order with a saved completed sale, confirm physical delivery once and verify the timestamp and unchanged stock in both interfaces. An unpaid order must not be eligible for this action.
5. Sign out and confirm the Production Staff routes cannot be reopened. No live writes should use operational records without separate authorization.

## H. Outstanding Issues

- Physical Android testing and operational MySQL record parity are unverified in this phase.
- Legacy records without snapshots cannot show historical consumption or stock movement details. The app identifies unavailable data and does not reconstruct it.
- Standalone material deductions, administrative custom production, and cashier payment are outside the current Production Staff contracts. Daily usage is for the server's report date; historical dates can be inspected through batch history and existing web reports.

## I. Phase 4 Readiness

The cashier phase can build on the sale and delivery authorization boundaries verified above. Operational sign-off remains contingent on staging and device verification.
