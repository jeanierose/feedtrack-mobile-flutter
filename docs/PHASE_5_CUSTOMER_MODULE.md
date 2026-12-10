# FeedTrack Mobile Phase 5: Customer

## A. Existing Customer Module Audit

| Area | Baseline |
| --- | --- |
| Account | Registration and approved sign-in were implemented. The session profile was read-only; no mobile profile write route existed. |
| Dashboard | Shows catalog previews and shortcuts. Saved order and service-request activity is only visible on separate tabs. |
| Catalog and cart | API-backed category grouping and details; one official selling price/unit per product. The cart retains old catalog values and sends immediately from the cart. |
| Orders | Backend already enforces ownership and validates stock without deducting it on order creation. History, detail, pending quantity updates and cancellation are wired. Mobile editing cannot remove individual lines. |
| Service requests | All three types already use the same request service and owner-scoped history. Web staff review requests; the linked custom production flow is separate. |
| Acceptance | No physical Android or operational MySQL parity has been demonstrated in this phase. |

Plan: add a narrow self-service profile write using the authenticated session; preserve the protected order and service APIs; add checkout review using current catalog prices and improve Home, cart, and pending-order editing. No schema changes or expanded role permissions.

## B. Objective Alignment

| Objective | Requirement | Status and evidence |
| --- | --- | --- |
| 4.1 | Customer profile management | Owner-only profile read and update, with client and server field validation. `customer_profile_editor_test.dart`, `MobileCustomerProfileTest`. |
| 4.2 | Catalog, ordering, and tracking | Catalog from Laravel, decimal quantities, refreshed checkout review, saved order totals, owner-only history and detail, and eligible line edits/removal and cancellation. `dashboard_wiring_test.dart`, `customer_order_actions_test.dart`, `PhaseTwoCustomerTest`, order feature suites. |
| 4.2.1 | Custom feed, corn cracking/milling, and copra milling requests | Existing forms and review flow kept; Home now shows recent saved request states. Isolated tests verify all three types and no production, sale, or inventory side effects. `customer_service_request_test.dart`, `PhaseTwoCustomerTest`. |

## C. Registration And Approval

Registration remains a Phase 2 workflow. Laravel validates a unique, formatted email, assigns the Customer role and Pending Approval, and issues no session until approval. Super Administrator approval remains required; mandatory email ownership verification is not required.

The new profile write uses the current token's user only, permits names, optional business name, email, phone, and address, and audits actual changes. Privileged fields (including target identity, role, approval, password, and verification timestamp) are rejected. Changing email clears an existing verification timestamp and does not change approval or verify the new address. The same saved API response updates the current Flutter session. Password management was not changed.

## D. Customer Orders

Home reads stored customer identity and the authenticated customer's complete order list. Counts group actual server status values; recent orders link to the same saved details. The product catalog shows the price for its single official selling unit, category, density where provided, and stock availability. It does not derive a sack price from the kilogram price.

Online checkout refreshes the catalog and rejects missing prices, changed selling units, or quantities above available stock. It shows a multi-line estimate and requires confirmation before sending. The estimate uses integer minor units and Laravel-compatible line truncation. The saved ID, price, and status come from Laravel. Duplicate taps are guarded; an unconfirmed direct retry uses the same request and submission key. Existing draft handling is retained, with no new offline workflow.

Order creation assigns the customer from authentication and starts pending and unpaid; it does not create a sale or deduct stock. Authorized staff approve orders under the existing rules. Cashier records the sale and payment, including the intended stock deduction. Production Staff confirms physical delivery without a second deduction. The customer sees the saved order, payment, and delivery states separately.

Customers can change quantities, remove lines while keeping at least one, or cancel with a reason when Laravel indicates the order is eligible. Laravel independently verifies ownership, status, and stock and blocks changes to paid, delivered, linked-sale, and otherwise locked orders.

## E. Special-Service Requests

The three existing types are `custom_feed_formulation`, `corn_cracking_milling`, and `copra_milling`. Customers submit type, positive decimal quantity, a supported `kg` or `sack` unit, optional instructions, and a submission UUID. They see the saved reference, status, and request details. A definitive validation rejection preserves their form for correction.

Laravel assigns `pending`; the other stored states are `processing`, `completed`, and `cancelled`. Staff manage requests through the existing web workflow. Custom feed completion is tied to authorized linked production, not customer submission. No quotation, fee, automatic payment, inventory movement, completed production, or fulfillment is introduced by a request.

## F. Files Modified

| Checkout | Files | Change |
| --- | --- | --- |
| Flutter | `lib/screens/customer/customer_dashboard.dart` | Recent activity, refreshed catalog, decimal quantities, order review, and saved profile display. |
| Flutter | `lib/screens/customer/customer_profile_editor.dart` | Profile form, validation and submission feedback. |
| Flutter | `lib/screens/orders/customer_order_actions.dart` | Eligible line removal while keeping one item; existing update/cancel pathways remain. |
| Flutter | `lib/providers/auth_provider.dart`, `lib/repositories/auth_repository.dart`, `lib/services/auth_service.dart` | Update the authenticated customer profile through the existing networking and session stack. |
| Flutter | `lib/providers/service_request_provider.dart` | Coalesce history reads and refresh after a successful request. |
| Flutter | `test/dashboard_wiring_test.dart`, `test/customer_profile_editor_test.dart`, `test/customer_order_actions_test.dart` | Checkout reprice/review, profile validation, and order-removal regression tests. |
| Flutter | `docs/PHASE_5_CUSTOMER_MODULE.md` | Audit, contracts, test outcomes and outstanding acceptance. |
| Laravel | `routes/api.php`, `app/Http/Controllers/MobileAuthController.php` | Approved customer self-profile write. |
| Laravel | `app/Http/Requests/Orders/StoreOrderRequest.php` | Customer quantity precision and range validation aligned with existing order edits. |
| Laravel | `tests/Feature/MobileCustomerProfileTest.php`, `tests/Feature/PhaseTwoCustomerTest.php` | Eligibility, field restrictions, order price/stock behavior and service-request side effects. |

## G. Laravel API Integration

Routes are relative to `/api`. Private calls keep Sanctum and account-eligibility middleware. The listed scopes describe customer access; existing staff permissions were not changed.

| Method and path | Inputs and response | Customer scope |
| --- | --- | --- |
| POST `/mobile/customers/register` | Registration fields and password confirmation; pending approval confirmation without a token. | Public. |
| POST `/mobile/auth/login` | Email and password; session token and user. | Eligible account only. |
| GET `/mobile/auth/me` | Current session user, including role and status. | Authenticated self. |
| PATCH `/mobile/auth/me` | Names, email, phone, address, optional business name; returns `{user}`. | Approved Customer only, with identity derived from token. |
| GET `/feeds` | Product ID, name, category, density, description, one official price/unit, stock. | Existing public catalog. |
| POST `/orders` | Date, feed IDs, quantities, submission token; 201 with saved order detail. | Customer identity set by Laravel. |
| GET `/orders`, GET `/orders/{id}` | Saved list/detail, item quantities, totals, status and edit eligibility. | Own orders only. |
| PATCH `/orders/{id}` | Remaining valid items with IDs and quantities; saved detail. | Own eligible order only. |
| PATCH `/orders/{id}/cancel` | Reason; saved updated order. | Own eligible order only. |
| GET `/service-requests`, POST `/service-requests` | Existing history and submit route. POST uses type, quantity, unit, instructions and submission token; returns saved summary. | Approved Customer only, owner-scoped. |

## H. Automated Testing

| Check | Result |
| --- | --- |
| `flutter pub get` | Passed; no new dependencies. |
| `flutter analyze` | Passed; no issues found. |
| `flutter test --reporter expanded` | 123 passed, 0 failed. Covers refreshed checkout review, profile validation, line removal and locked order controls, and earlier phase regressions. |
| Targeted Laravel feature tests | 118 passed, 0 failed, 0 skipped; 892 assertions. Covers access and profile rules, multi-item order pricing and stock, all three request types, ownership, idempotency, and earlier production and delivery workflows. |
| `php artisan route:list --path=api --except-vendor` | Passed; 30 routes, including the new customer-only PATCH. |

The new profile and checkout review tests reproduced the missing behavior before implementation. Laravel database tests ran on isolated in-memory SQLite with an empty DB URL and a separate config-cache path. No schema changes or writes to operational MySQL were made.

## I. Physical Android And Staging

Pending. `adb devices -l` reported no attached devices and no authorized staging test account was used.

1. Run the approved staging Laravel server on a reachable interface with `php artisan serve --host=0.0.0.0 --port=8000`. From the Flutter checkout use `flutter run -d DEVICE_ID --dart-define=FEEDTRACK_API_BASE_URL=http://YOUR_LAN_IPV4:8000/api`.
2. Register a staging customer, verify pending access is blocked, approve it in Web, then sign in and update permitted profile fields. Check duplicate email and session expiration.
3. Check catalog unit and price, place and verify a multi-item order in Web, edit/remove a line, and cancel an eligible order. Check an unrelated customer's order remains inaccessible.
4. Submit all three service types. Compare references and statuses in Web and confirm no unintended stock or production change. On a separate staging order, check staff approval, Cashier payment and Production Staff delivery in sequence. Sign out and confirm protected routes are closed.

## J. Outstanding Issues

- Physical Android, staging integration, and operational MySQL record parity are unverified.
- The catalog exposes one official price and selling unit per SKU; it does not expose a second selectable kg/sack price for the same SKU.
- The existing request workflow has no customer quotation, payment or independent push notification contract. The app uses saved statuses and in-app feedback. No unsupported delivery options or fees were added.

## K. Phase 6 Readiness

Phase 6 development can proceed against the verified Customer API contracts. Android and staging acceptance are still required before operational sign-off.
