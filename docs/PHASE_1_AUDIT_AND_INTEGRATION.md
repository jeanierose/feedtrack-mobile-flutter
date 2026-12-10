# FeedTrack Mobile Phase 1 Audit And API Integration

Audit date: 2026-12-01 (Asia/Singapore). Scope: the existing `feedtrack_fluttermobile` Flutter checkout and the adjacent `feedtrack` Laravel checkout. Both contained existing later-phase work before the audit. Status labels below distinguish implemented behavior, isolated test evidence, and live acceptance.

## A. Project Structure

- `lib/main.dart` creates one shared Dio `ApiClient`, secure storage, authentication repository, and root `AuthProvider`. `lib/app/app.dart` installs role-scoped providers per account and owns the GoRouter instance.
- `lib/app/routes.dart` defines `/`, `/login`, `/register`, `/production`, `/cashier`, and `/customer`. Tabs are state inside role dashboards. Native pages and dialogs handle feed details, order details/actions, production history and inventory, and sale receipts.
- `lib/api/` configures requests, bearer injection, timeouts, response parsing, and user-facing failures. `lib/config/app_config.dart` owns `FEEDTRACK_API_BASE_URL`; the default is `http://127.0.0.1:8000/api`. Dio provides JSON and supports GET, POST, PATCH, PUT, and DELETE; the verified mobile flows currently use GET, POST, and PATCH.
- `lib/services/` connects auth, health, feeds, inventory, summaries, formulas, production batches, orders, sales, service requests, and storage. `lib/repositories/auth_repository.dart` is the auth facade. `lib/models/` contains users/sessions, catalog/inventory, formulas, summaries, orders, batch history, receipts, service requests, and transaction payloads.
- `lib/providers/` uses Provider/ChangeNotifier and explicit request states. `lib/screens/` consumes those providers. `lib/app/feedtrack_ui.dart`, `dashboard_page_chrome.dart`, and `theme.dart` provide shared chrome and feedback. The audit found API fixtures under `test/`, not hardcoded business-record lists in the audited runtime screens. POS terminal text is a static label without a backend assignment.
- `lib/offline/` already contains account-scoped snapshots, an operation queue, and a connectivity monitor. Existing SQLite/local-cache behavior remains separate from the authoritative Laravel database. `flutter_secure_storage` stores session credentials, `shared_preferences` supports the existing browser cache, and `connectivity_plus` supplies network-interface state.
- Relevant dependencies in `pubspec.yaml`: Dio 5.x, GoRouter 18.x, Provider 6.x, Flutter Secure Storage 11.x, sqflite 2.x, connectivity_plus 7.x, shared_preferences 2.x, path, and Flutter test/lints. Android declares Internet access. Its debug manifest permits local HTTP. Flutter never opens a MySQL connection.
- Role pages share the current visual system. Existing widget tests cover record actions and dashboard layouts at 360, 415, and 430 logical pixels. Native visual review on hardware, accessibility at large text scales, and broad theme changes remain Phase 7 work.

## B. Feature Implementation Matrix

Working below means the linked wiring or backend behavior was exercised in automated tests. It does not certify live production accounts or records.

| Role | Feature / screen | Current status | API connected | Issues or evidence | Target phase |
| --- | --- | --- | --- | --- | --- |
| All | Splash, login, logout and session restore | Implemented, tested | Yes | Backend authenticates and returns role/status. GoRouter gates startup and account dashboards. Real accounts and Android system Back remain acceptance checks. | 2, 8 |
| Customer | Registration and approval | Implemented, tested | Yes | Flutter submits a customer request. Laravel creates a pending account. The app displays the response and returns to login. Approval is handled on the web. | 2 |
| Customer | Email verification | Web workflow exists; mobile screen missing | No | Current mobile API policy gates on approval; verification requirements for web access are separate. No mobile resend or verify screen was found. | 2 |
| Customer | Profile | Partially API connected | Yes, read | Secure session exposes user data; profile is read-only. No mobile update contract was found in API routes. | 5 |
| Customer | Home, catalog, product detail, cart | Implemented, tested | Yes, catalog | Catalog comes from Laravel. Product detail uses selected catalog row. Cart state is local and sends items at checkout. | 5 |
| Customer | Order checkout | Implemented, tested | Yes | Saved order is shown only after server confirmation. Laravel determines saved prices, eligibility and lifecycle. | 5 |
| Customer | Order history, detail, tracking, pending edit/cancel | Implemented, tested | Yes | Owner scoping and pending-edit rules are backend-controlled. Delivery status comes from saved orders. | 5 |
| Customer | Custom feed formulation request | Implemented, tested as a request | Yes | Service request is recorded and tracked; quotation and fulfillment are beyond the submission screen. | 5 |
| Customer | Corn cracking/milling request | Implemented as a request | Yes | Same validated history/submission contract; live service fulfillment not verified. | 5 |
| Customer | Copra milling request | Implemented as a request | Yes | Same validated history/submission contract; live service fulfillment not verified. | 5 |
| Production Staff | Home and dashboard | Implemented, tested | Yes | Summary, recent batches, inventory preview and alerts use providers; missing metrics and errors have explicit feedback. | 3 |
| Production Staff | Feed production and recipe preview | Implemented, tested | Yes | Lists feeds, reads formula, submits batch. Laravel calculates the authoritative deduction, output, and ledger state. | 3 |
| Production Staff | Raw material usage | Implemented, snapshot coverage partial | Yes | Details/report use saved usage and movements. Older batches can have no snapshot; the app marks unavailable data. | 3 |
| Production Staff | Inventory and low-stock alerts | Implemented, tested | Yes | Stock, units, density, reorder thresholds and alert status are server reads. No direct mobile stock editing. | 3 |
| Production Staff | Received orders and order approval | Implemented, tested | Yes | Legacy delivery-status endpoint approves an order. This differs from later physical delivery confirmation. | 3 |
| Production Staff | Delivery records / confirmation | Implemented from orders; dedicated logistics report missing | Yes | Paid and fulfilled orders can be confirmed. Tracking uses stored timestamp and state. No separate delivery-record list API found. | 3 |
| Production Staff | Production and inventory reports | Partially API connected | Yes | Production totals, charts, material usage and inventory alerts are connected. Standalone inventory export was not found in mobile routes. | 3 |
| Production Staff | Profile | Implemented, read-only | Yes, session | Displays identity and role. | 2, 3 |
| Cashier | Home and daily sales summary | Implemented, tested | Yes | Server counts and revenue, including today's revenue when provided. | 4 |
| Cashier | Walk-in and order-based sales | Implemented, tested | Yes | Sale ID/receipt returned after save. Laravel owns stock, prices, change, and payment status. | 4 |
| Cashier | Cash payments and change | Implemented, tested | Yes | On-device estimates precede submission; persisted receipt is authoritative. | 4 |
| Cashier | Sales history, receipt and reports | Implemented, tested | Yes | Saved receipts, 7/30-day summaries, category/product/unit chart rows. No mobile PDF/export endpoint found. | 4 |
| Cashier | Orders and delivery status | Partially API connected | Yes, read and complete-sale | Reads status and completes eligible sales. Physical delivery confirmation is reserved for production staff and superadmin. | 4 |
| Cashier | Profile and POS label | Partially API connected | Yes, session | Name from session; terminal label is static. Backend terminal assignment is unverified. | 4 |
| All | Existing offline cache and queue | Implemented, automated coverage | Yes, when syncing | Existing queue paths were preserved. Device lifecycle, real network transitions and conflict handling require acceptance. | 6 |

## C. Laravel API Integration Matrix

Inventory based on `php artisan route:list --path=api`, `routes/api.php`, controllers, validators, models, and feature tests. Paths below are relative to the `/api` base. Protected routes use Sanctum plus `EnsureApiAccountIsEligible`. Roles: SA = `superadmin`, A = `admin`, P = `production_staff`, C = `cashier`, U = `customer`. Role checks and ownership are enforced server-side. An envelope below means `{success: true, data: ...}`, unless otherwise noted.

| Method | Path | Auth / roles | Request | Response | Flutter connection / verification |
| --- | --- | --- | --- | --- | --- |
| GET | `/test` | Public | None | 200 `{message}` | ApiHealthService; live local HTTP verified. |
| GET | `/feeds`, `/feed-products` | Public | None | 200 list of ID, `feed_name`, category, density, description, price, unit, nullable `stock_quantity` | FeedService uses `/feeds`; alias retained on Laravel. Tested with Laravel fixtures and Dart parsing. |
| POST | `/mobile/auth/login` | Public; approved P/C/U | `email`, `password` | 200 `{token,user}`; 422 for invalid credentials, unsupported role or ineligible account | AuthService, isolated tests. No live account credentials used. |
| GET | `/mobile/auth/me` | Bearer; approved P/C/U | None | 200 `{user}`; 401 without token, 403 for disallowed/ineligible account | AuthService restore; 401 verified live, approved and forbidden cases covered in isolation. |
| POST | `/mobile/auth/logout` | Bearer; approved account, controller revokes current token | None | 204 | AuthService; revocation covered by Laravel tests. |
| POST | `/mobile/customers/register` | Public | First/last name, email, password + confirmation, phone, address; optional business name | 201 `{message}`; 422 validation | AuthService; pending account and dialog tested. Flutter does not submit the optional business name. |
| GET | `/user` | Bearer; approved account | None | 200 serialized User | Unused by Flutter; it uses `/mobile/auth/me`. Source and eligibility tests verified. |
| GET | `/inventory` | Bearer; SA/A/P/C | None | 200 rows with ID, type, name, category/density, unit, stock, reorder, status, last update | InventoryService; isolated tests. |
| GET | `/alerts/critical-inventory` | Bearer; SA/A/P/C | None | 200 low/out-of-stock rows, current stock and threshold | InventoryService; isolated tests. |
| GET | `/dashboard/production-summary` | Bearer; SA/A/P | None | 200 aggregate feed, batch/order/delivery counts, material usage, snapshot gaps, chart rows | DashboardService; isolated tests. |
| GET | `/dashboard/cashier-summary` | Bearer; SA/A/C | Optional `days=7\|30` | 200 transactions, pending orders, total/today revenue and sales breakdowns | DashboardService; isolated tests. |
| GET | `/feed-formulas/{feed}` | Bearer; P | Feed ID | 200 formula, base quantity/unit and material rows with quantity and stock; 404 if absent | FeedFormulaService; isolated tests. |
| GET | `/production-batches` | Bearer; SA/A/P | Optional page | 200 list of saved batch summaries, quantities, status and available snapshots; top-level nullable `next_page` | ProductionBatchService; isolated tests and pagination validation. |
| POST | `/production-batches` | Bearer; P | Feed ID, batch date, positive target quantity and/or sacks; optional status, remarks, submission UUID | 201 ID, batch code, feed ID, total weight | ProductionBatchService; isolated validation, persistence, and duplicate protection tests. |
| GET | `/orders` | Bearer; SA/A/P/C/U | None; U limited to own orders | 200 list with status, payment, delivery, total and `items_summary` | OrderService; isolated tests. |
| GET | `/orders/{order}` | Bearer; SA/A/P/C/U | Order ID; U limited to own order | 200 order detail, edit/delivery flags, timestamps and priced `items` | OrderService; isolated tests. |
| POST | `/orders` | Bearer; SA/U | Order date, items of feed ID and quantity; optional prices/token; SA selects customer ID or walk-in name | 201 saved order detail | OrderService sends customer checkout; Laravel prices/validates. Isolated tests. |
| PATCH | `/orders/{order}` | Bearer; U owner | Items with distinct feed IDs and quantities | 200 saved order detail, subject to pending/transaction rules | OrderService; isolated tests. |
| PATCH | `/orders/{order}/cancel` | Bearer; U owner | Reason (5 to 1000 chars) | 200 updated order detail | OrderService; isolated tests. |
| PATCH | `/orders/{order}/delivery-status` | Bearer; SA/P | `delivery_status: completed` to approve | 200 data with `order_status`; unsupported pending request returns 422 | OrderService; legacy name documented, isolated tests. |
| PATCH | `/orders/{order}/delivery` | Bearer; SA/P | Order ID; no body required | 200 saved order detail with delivery fields | OrderService; isolated tests. |
| POST | `/orders/{order}/complete-sale` | Bearer; SA/A/C | Order ID; optional sale date, amount, method and submission token at middleware | 200 `data.sale_id` | OrderService; isolated tests. |
| GET | `/sales` | Bearer; SA/A/C | None | 200 saved receipt list, with priced line items and payment fields | SaleService; isolated tests. |
| GET | `/sales/{sale}` | Bearer; SA/A/C | Numeric sale ID | 200 saved receipt with payment, change, recorded date, cashier and line items | SaleService; isolated tests. |
| POST | `/sales` | Bearer; SA/A/C | Sale date, payment amount, order ID or walk-in with item list; optional method and submission UUID | 201 `data.sale_id` | SaleService sends walk-in; order-based Flutter path uses complete-sale. Isolated tests. |
| POST | `/sale-items` | Bearer; SA/A/C | Legacy direct mutation | 410 `{success:false,message}` | Retired; no Flutter caller. Source verified. |
| GET | `/service-requests` | Bearer; U | None | 200 own requests with ID/number, type/label, quantity, unit, instructions, status and creation time | ServiceRequestService; isolated tests. |
| POST | `/service-requests` | Bearer; U | Supported service type, numeric quantity, kg/sack, UUID; optional instructions | 201 saved request summary | ServiceRequestService; isolated tests. |

`user` includes ID, first/last names, optional business name, email, role, status, phone and address. Date-only fields remain separate from ISO timestamps. Laravel returns money and quantities mainly as decimal strings. Flutter preserves server-formatted production usage/quantity strings and uses finite numbers for existing numeric displays and estimates. PHP FormRequests/services retain all authorization and transactional stock/price/payment logic. Existing submission tokens and Laravel middleware handle duplicate-safe operations; Phase 1 added no transaction retries.

## D. Problems Identified

| Priority | Affected paths | Root cause and impact |
| --- | --- | --- |
| High | `lib/api/api_response.dart`, data services | A missing/wrong `data` array was coerced to empty; non-object rows were silently dropped. Invalid responses could appear as zero records. |
| High | `lib/config/app_config.dart`, `lib/api/api_client.dart` | Invalid build-time API URLs could fail inside Dio initialization or send requests without the API prefix. |
| Medium | `lib/api/api_exception.dart`, health and connectivity | Conflict and throttling shared a generic failure. Malformed JSON could be described as an unreachable server. Device connectivity information was available but not used in the request error message. |
| Medium | Feed, inventory, order and sale models; production history service | Malformed or non-finite numbers could become zero or reach the UI; pagination assumed `next_page` was a usable int. |
| Medium | `lib/providers/feed_provider.dart`, dashboards | Concurrent catalog refreshes issued duplicate GET requests. Post-save call sites need a refresh after any in-flight pre-save read. |
| Medium | `lib/app/app.dart`, `lib/screens/auth/login.dart` | Startup splash dropped registration deep links; replacing login with registration removed Back history. |
| Low | `README.md` | Older instructions conflated web email verification with current mobile account approval. |

## E. Fixes Implemented

- `lib/config/app_config.dart`, `lib/api/api_client.dart`: validate HTTP(S) API configuration before dispatch (including the /api suffix); keep configurable request deadlines and the existing bearer attachment. Regression checks assert invalid configuration never reaches the adapter and normal URLs preserve /api.
- `lib/api/api_exception.dart`, `lib/services/api_health_service.dart`, `lib/offline/offline_reads.dart`, `lib/offline/offline_sync.dart`: use existing connectivity observations to distinguish a known offline device from an unavailable API, retain Laravel validation fields and supplied error codes, and use actionable fallback text for 409, 429, timeouts and malformed responses. Existing cache/retry behavior is retained.
- `lib/api/api_response.dart`, `lib/services/{feed,inventory,order,sale,service_request,production_batch,dashboard}_service.dart`: recognize actual collection/object forms, reject structurally invalid payloads, and turn model conversion errors into user-safe API failures. Production history rejects non-advancing or malformed pagination values. True empty lists remain empty.
- `lib/models/feed_product.dart`, `lib/models/inventory_item.dart`, `lib/models/order_summary.dart`, `lib/models/sale_receipt.dart`: distinguish real zeros, nullable fields and invalid decimals. Required order amounts and line quantities can no longer silently become zero. Dart tests cover valid decimal/nullable data, invalid catalog data and invalid order totals.
- `lib/providers/feed_provider.dart`, `lib/screens/cashier/cashier_dashboard.dart`, `lib/screens/customer/customer_dashboard.dart`, `lib/screens/production/production_dashboard.dart`: share in-flight catalog reads and explicitly refresh after a transaction or reconnect through the existing hooks.
- `lib/app/app.dart`, `lib/screens/auth/login.dart`: preserve the registration destination during session restoration, retain login beneath the registration page, and redirect unmatched routes to the allowed landing page. Widget tests exercise startup registration and platform Back.
- `test/auth_api_test.dart`, `test/core_data_parsing_test.dart`, `test/widget_test.dart`: added eight regression tests. `test/order_delivery_test.dart` now includes the required order total in its fixture. `README.md` and `docs/PHASE_1_AUDIT_AND_INTEGRATION.md` document the observed route contracts, current approval policy and device configuration. No Laravel source or database schema was changed by this audit.

## F. Testing Results

| Check | Result |
| --- | --- |
| Baseline `flutter pub get`, `flutter analyze`, `flutter test --reporter expanded` | Dependency resolution succeeded and the original 99 Flutter tests passed. |
| Regression runs before fixes | Six expected failures reproduced for malformed collections, duplicate refresh, invalid API base, error mapping, startup registration and Back. A later focused test also reproduced the missing-order-total fallback. |
| Focused Flutter API, parsing and routing tests | Passed, 30 tests. |
| Final `flutter analyze` | Passed, no issues. |
| Final `flutter test --reporter expanded` | Passed, 107 tests. The intermediate full run identified the older delivery fixture that omitted `total_amount`; the fixture now matches Laravel. |
| `php artisan route:list --path=api` | Passed; 29 routes. |
| Laravel PHPUnit isolated groups | Passed; 60 auth, eligibility, formula, order/sales, production, receipt and submission tests (407 assertions), plus 8 catalog, dashboard and correction tests (95 assertions). `DB_CONNECTION=sqlite`, `DB_DATABASE=:memory:`, blank DB URL and an isolated config-cache path were forced. |
| Laravel temporary Artisan server | Passed. On loopback port 18081, HTTP returned the expected 200 health JSON and 401 for `/mobile/auth/me` without a token. The temporary server and its child process were stopped afterward. |
| Operational MySQL records and real account credentials | Not run. No operational writes, schema migrations or synthetic user creation were performed. Isolated fixture records exercise backend behavior; current operational record parity is unverified. |
| Physical Android / release smoke | Requires manual verification. ADB initially had no connected device. System Back was exercised via Flutter's widget harness. |
| Impeccable native context launcher | Engine cache was unavailable. Functional native review used existing Flutter source and widget evidence. Hardware visual acceptance remains open. |

## G. Outstanding Requirements

| Phase | Remaining work |
| --- | --- |
| 2 - Authentication and role access | Confirm actual accounts across roles, invalid/expired session handling, revocation, current email-verification policy, and profile/password recovery expectations against the deployed backend. |
| 3 - Production Staff | Validate formula and inventory reconciliation on approved test records, missing historical snapshots, delivery reconciliation, and reporting/export needs. |
| 4 - Cashier | Validate real receipts, paid-order settlement, stock/payment reconciliation, and daily reporting/terminal assignment requirements. |
| 5 - Customer | Validate production catalog and own-order tracking, profile editing requirements, and service-request approval/fulfillment handoffs. |
| 6 - Offline | Acceptance-test existing queue and cache under process death, switching accounts, reconnection, conflicts, and response loss on devices. |
| 7 - UI and notifications | Complete native layout, text scaling, keyboard and app theme checks. Apply consistent titles and status/notification UX under the existing design. |
| 8 - Final validation | Run signed/device builds, approved staging acceptance, and record-parity checks against agreed backend fixtures. |

## H. Recommended Next Actions

The automated baseline is ready for Phase 2. Physical Android connectivity, approved account acceptance, and operational record parity remain open.

1. Confirm the target staging API and approved test accounts for P, C and U, then verify sign-in, relaunch, logout and data isolation against that environment.
2. Compare selected catalog, saved order, inventory and receipt values with the same records in the Laravel web app. Use approved fixtures for any transaction and confirm one saved record per submission.
3. Confirm with the backend owner whether any separate mobile email-verification or profile management flow is intended before implementing it.

### Physical Android Connectivity

1. In the Laravel checkout, for same-network testing, start `php artisan serve --host=0.0.0.0 --port=8000`. Use `ipconfig` on Windows and select the reachable LAN IPv4 of the interface shared by the phone; allow the port on the development network if required.
2. On the Flutter checkout, connect the phone with USB debugging enabled, verify `adb devices -l` / `flutter devices`, and run `flutter run -d DEVICE_ID --dart-define=FEEDTRACK_API_BASE_URL=http://YOUR_LAN_IPV4:8000/api`. Substitute the actual device ID and host address.
3. Alternatively, for USB forwarding, start Laravel with `php artisan serve --host=127.0.0.1 --port=8000`, run `adb -s DEVICE_SERIAL reverse tcp:8000 tcp:8000`, and launch `flutter run -d DEVICE_ID --dart-define=FEEDTRACK_API_BASE_URL=http://127.0.0.1:8000/api`. On a standard Android Studio emulator without USB forwarding, use `http://10.0.2.2:8000/api`.
4. In the debug app, use **Check server connection** on login. Verify the expected success, then retry after disabling the phone's relevant network connection (LAN) or stopping the test server. Re-enable it before auth checks. Use an HTTPS API for release deployments.
5. On an approved staging server, test wrong credentials, then sign in separately with each approved role. Confirm the correct dashboard and a known record, relaunch with a valid session, sign out, and use Android Back to verify authenticated screens are inaccessible. From login open registration and use Android Back to return to login.
