# FeedTrack Mobile Phase 4: Cashier

## A. Existing Feature Audit

| Area | Baseline |
| --- | --- |
| Home | Laravel summary and recent receipts; today revenue exists but no daily transaction count, delivery count, or complete Today report. |
| Walk-in sales | Existing product picker, cart, order preview, and confirmed-sale receipt. Missing prices become zero, quantities are whole units only, and arithmetic uses binary floating point. |
| Catalog | Each feed record provides one official price and one selling/inventory unit. The sale service uses that catalog price and deducts quantities in the inventory unit. No alternate kg/sack price pair exists for one product. |
| Payments | Laravel validates cash, changes stock and records the receipt atomically. The mobile order dialog has no change preview. The app uses existing scoped submission keys and the existing queue for uncertain or deferred writes. |
| Order and delivery | Cashier can pay approved orders and track paid orders, but not approve or confirm physical delivery. Delivery cards do not identify the linked active sale. |
| History and reports | Real active receipts and all-time/7/30-day summaries. No Today-only period, selected reporting periods do not filter displayed receipt history, and mobile daily totals use UTC rather than the web dashboard's Philippine business date. |
| Acceptance | Physical Android and operational MySQL parity have not been verified. |

Implementation: add precise cash and quantity previews without changing Laravel's pricing authority; extend the existing report and receipt payloads additively; reuse role boundaries and backend deduplication.

## B. Objective Alignment

| Objective | Requirement | Development status | Evidence |
| --- | --- | --- | --- |
| 3.3.1 | Process feed sales | Walk-in and approved order sales use the existing Laravel transaction. The cart uses official prices, stock and units, supports fractional quantities, and blocks missing prices. | Cashier dashboard and `OrderSalesApiAuthorizationTest`. |
| 3.3.2 | Cash payments and change | Integer-centavo previews, insufficient cash feedback, decimal validation, immutable direct retry, and authoritative receipts. | `cashier_amounts.dart`, cashier/widget tests, `SalesFlowTest`. |
| 3.3.3 | Deliveries and inventory updates | Cashier records sales and resulting stock updates and tracks deliveries with the linked sale reference. Physical confirmation is implemented for Production Staff, not Cashier. Thesis wording remains a discrepancy if it requires the Cashier to confirm delivery. | Order API, `OrderWorkflowService`, authorization and replay tests. |
| 3.3.4 | Daily sales summary | Today follows Laravel's Philippine business date. Unit totals, revenue by product, completed transaction counts, and matching receipts are shown. Other report periods remain available. | Summary API, `DashboardSummaryTest`, cashier Today widget test. |

## C. Sales And Payment Workflow

- Walk-in products come from the existing feed catalog. The UI shows its price and inventory selling unit and never computes a sack price from a kilogram price. The current API has one price and one unit per product; a second price or alternate unit is not selectable for the same SKU. The 50 kg sack convention used in production is unchanged.
- The cart and cash entry use scaled integers. Each line truncates to two decimals like Laravel's BCMath. For example, 1.75 at PHP 19.99 yields PHP 34.98, so PHP 40.01 received yields PHP 5.03 expected change. The success receipt is loaded from Laravel after a saved ID is returned.
- Sale and payment validation, stock locking and deduction, totals, change, line items and audit records remain in Laravel. Insufficient stock or cash rolls back the entire transaction. The order path uses the approved order's saved amounts. It links a single sale, deducts stock once and changes the order/payment state in the same transaction.
- The app guards confirmation and submissions against repeated taps. An unconfirmed direct sale is not automatically resent. The explicit retry uses the identical payload, business date and submission key; cart edits stay blocked while it is unconfirmed. The existing queue is retained for its established use and replays with the existing scoped key, not as a new sale. A validation response does not show a successful receipt.
- Laravel keeps the scoped submission ledger and the existing order-level uniqueness. Replays can return the original saved ID instead of creating a second sale. A protected 401/account denial still uses the Phase 2 session path.

## D. Delivery Responsibility

Cashier can review customer orders, receive payment for approved pending-payment orders, and read delivery status, quantities, and linked sale references. Cashier cannot approve orders or confirm physical delivery. Existing administrator web approval is unchanged. Production Staff confirms physical delivery only after the order is completed and paid with an active sale. The server stores the delivery actor/date and audit history; delivery confirmation performs no additional inventory deduction. This is the documented exception to interpreting Objective 3.3.3 as Cashier-owned physical confirmation.

## E. Files Modified

| Checkout | Path | Reason |
| --- | --- | --- |
| Flutter | `lib/models/cashier_amounts.dart` | Exact money/quantity previews and same-zone transaction dates. |
| Flutter | `lib/models/dashboard_summary.dart`, `lib/models/order_summary.dart`, `lib/models/sale_receipt.dart` | Parse additive dates, daily counters and linked references. |
| Flutter | `lib/providers/dashboard_provider.dart` | Share pending cashier summary reads and request a fresh read after a confirmed write. |
| Flutter | `lib/screens/cashier/cashier_dashboard.dart`, `lib/screens/cashier/sale_receipt_dialog.dart` | Stock and price UI, payment preview/retry, order/delivery tracking, report dates and receipt rendering. |
| Flutter | `test/cashier_amounts_test.dart`, `test/dashboard_wiring_test.dart`, `test/sale_receipt_test.dart` | Precision, price, validation, saved receipt, report and retry regressions. |
| Flutter | `docs/PHASE_4_CASHIER_MODULE.md` | Audit, implementation and verification report. |
| Laravel | `app/Http/Controllers/Api/DashboardSummaryController.php` | Today period, business dates, day transaction and awaiting-delivery counts. |
| Laravel | `app/Http/Controllers/Api/OrderApiController.php`, `app/Http/Controllers/Api/SaleApiController.php` | Linked order/sale references; order cash precision validation. |
| Laravel | `app/Http/Requests/Sales/StoreSaleRequest.php`, `app/Services/OrderSaleService.php` | Validate scale and range of walk-in quantities and cash, and use the business timezone for the existing fallback order-sale date. |
| Laravel | `tests/Feature/DashboardSummaryTest.php`, `tests/Feature/OrderSalesApiAuthorizationTest.php` | Midnight boundary, active sale links, precision and rollback regression tests. |

## F. Laravel API Integration

Paths are relative to `/api`. Protected routes continue to require Sanctum and account eligibility. SA = Super Administrator, A = Administrator, P = Production Staff, C = Cashier, U = Customer.

| Method and path | Roles | Request and result |
| --- | --- | --- |
| GET `/feeds` | Public | Catalog ID, official price, selling unit and current stock. |
| POST `/sales` | SA/A/C | Walk-in flag, sale date, cash method/amount, and feed IDs and quantities. The mobile request supplies a submission UUID and catalog price for existing contract compatibility; Laravel determines the authoritative price. 201 with `data.sale_id`. |
| POST `/orders/{order}/complete-sale` | SA/A/C | Sale date, cash amount and method, and mobile submission key. Existing saved order lines and totals determine the sale. 200 with `data.sale_id`. The same saved order is not charged twice. |
| GET `/sales`, GET `/sales/{id}` | SA/A/C | Active receipts. Each has sale reference/date, products/quantities, recorded amount, payment and change, plus nullable `order_number`. Existing list is not paginated. |
| GET `/orders`, GET `/orders/{id}` | SA/A/P/C/U | Existing authorized order lists/details and status. Staff receive nullable `sale_number` when an active sale exists; the Customer payload does not expose that addition. |
| GET `/dashboard/cashier-summary` | SA/A/C | No filter or `days=1\|7\|30`. Adds `business_date`, nullable `period_start`, `today_transactions` and `awaiting_delivery`. Server filters active sales; the receipt list is read and shown for the same returned dates. |
| PATCH `/orders/{order}/delivery` | SA/P | Existing physical delivery endpoint. Cashier cannot mutate the status. |

No endpoints or schema migrations were added. Mobile reporting uses the Philippine date used by the web dashboard. Compare web report exports with the same explicitly selected dates, since generic web date presets have their own defaults.

## G. Testing Results

| Check | Result |
| --- | --- |
| `flutter pub get` | Passed; no new dependencies. |
| `flutter analyze` | Passed; no issues. |
| `flutter test --reporter expanded` | 120 passed, 0 failed. Covers catalog price and stock validation, centavo arithmetic, saved receipts, identical-payload retry, Today date filtering and prior role checks. |
| Targeted Laravel feature tests | 107 passed, 0 failed, 0 skipped; 840 assertions. Covered sale creation, precision, atomic rollback, replay, linked orders, delivery authorization, summary parity and earlier phase regressions. |
| `php artisan route:list --path=api --except-vendor` | Passed; existing 29 API routes. |

The payment precision and Today contract tests reproduced their specific gaps before implementation. All PHP database tests used isolated in-memory SQLite, an empty DB URL, and a non-operational config-cache path. No operational MySQL writes, migrations, or resets were executed.

## H. Manual Testing

Pending. `adb devices -l` reported no attached devices; staging account and MySQL record parity were not exercised.

1. Use an approved staging API and launch Laravel with `php artisan serve --host=0.0.0.0 --port=8000`. On the same network, run `flutter run -d DEVICE_ID --dart-define=FEEDTRACK_API_BASE_URL=http://YOUR_LAN_IPV4:8000/api` from the Flutter checkout.
2. Sign in as Cashier. Compare catalog prices and both inventory selling units against staging. Record a fractional walk-in sale. Compare saved receipt, payment, change and stock against Web; verify a failed or replayed sale does not deduct again.
3. Process a staged approved order, compare its linked sale and paid/completed states, and replay once. Confirm Cashier sees the delivery reference but cannot confirm physical delivery. Verify Production Staff can confirm once with no stock change.
4. Compare Today report counts, revenue, feed lines and receipt history with the same server business date in Web. Repeat with an empty day, an expired session, and sign-out followed by Android Back.

## I. Outstanding Issues

- Physical Android, staged credentials and operational MySQL record parity remain unverified.
- One catalog price/unit is available per product record. A future alternate price for the same product would need an agreed Laravel catalog, order and stock-unit contract.
- Mobile reports show all active receipts returned by the existing unpaginated endpoint, filtered for display by Laravel's date range. No new PDF/export or offline synchronization work was introduced.
- The objective wording around who physically confirms delivery still needs stakeholder alignment.

## J. Phase 5 Readiness

The Customer Module can proceed against the tested contracts. Physical Android and staging record parity are still required for operational sign-off.
