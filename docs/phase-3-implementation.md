# FeedTrack Phase 3 implementation and verification

## Delivery status

| Requested area | Status | Result |
| --- | --- | --- |
| Shared Flutter design | Implemented and tested | Shared record cards, status badges, responsive KPI cards, report summaries, empty states, and scrollable detail, confirmation, and result dialogs. The theme uses Black Forest for primary buttons and app bars. Narrow-layout widgets cover wrapping and dialog actions. |
| Cashier | Implemented and tested | Home shows Laravel-backed daily revenue, completed sales, total revenue, and pending-payment orders with explicit loading and retry states. Recent sales and history open saved receipts through GET. Reports offer all-time, 7-day, and 30-day views with revenue and quantity grouped by recorded unit. Order and delivery cards share status badges. The dispatch banner was removed, and the delivery and report shortcuts remain available. |
| Production Staff | Implemented and tested | Saved batch cards open material snapshots with 50 kg sack conversions. Order cards show approval, payment, and delivery states and open the persisted order. Save, approval, and delivery actions ask for confirmation. Reports show production, batches, recorded material consumption by unit, low stock, and completed deliveries. |
| Customer | Implemented and tested | The catalog groups feeds by animal, shows the Laravel selling unit and stock, and disables Add to Cart for zero or unavailable stock. The service form accepts multiline formulation instructions, validates quantity inline, and refreshes history after receiving a saved identifier. Order cards open the shared persisted details with the existing editing and cancellation rules. |
| Customer registration and approval | Implemented and tested | A unique, valid email creates a pending account. Super Administrator approval enables mobile sign-in and Sanctum access even when email is unverified. Pending, rejected, and inactive accounts remain blocked. Email password recovery requires a verified customer address, and changing a customer's address clears its verification timestamp. |
| Wider live workflow coverage | Implemented but awaiting live verification | Phase 3 Chrome used disposable SQLite. MySQL and device acceptance remain pending, along with Chrome replay of new sales, order edits and cancellation, production batch writes, and physical delivery. The focused Laravel and Flutter suites exercised these transaction paths. |

## Shared Flutter components

- `FeedTrackRecordCard`, `FeedTrackStatusBadge`, `FeedTrackKpiCard`, `FeedTrackKpiGrid`, `FeedTrackMetrics`, and `FeedTrackEmptyState`.
- `FeedTrackDetailDialog`, `feedTrackConfirm`, and `feedTrackResult`.
- Reused `OrderDetailsScreen`, `CustomerOrderActions`, and `SaleReceiptLoader` for persisted records.

## Files changed in Phase 3

**Flutter**

- `lib/app/feedtrack_ui.dart`, `lib/app/theme.dart`
- `lib/models/dashboard_summary.dart`, `lib/services/dashboard_service.dart`, `lib/services/auth_service.dart`
- `lib/screens/auth/register.dart`
- `lib/screens/cashier/cashier_dashboard.dart`, `lib/screens/cashier/sale_receipt_dialog.dart`
- `lib/screens/production/production_dashboard.dart`, `lib/screens/customer/customer_dashboard.dart`
- `lib/screens/orders/order_details.dart`, `lib/screens/orders/customer_order_actions.dart`
- `test/dashboard_wiring_test.dart`, `test/feedtrack_ui_test.dart`, `test/registration_screen_test.dart`

**Laravel**

- `app/Http/Controllers/Api/DashboardSummaryController.php`
- `app/Http/Controllers/MobileCustomerRegistrationController.php`, `app/Http/Controllers/Auth/CustomerRegistrationController.php`, `app/Http/Controllers/Auth/CustomerEmailVerificationController.php`
- `app/Http/Controllers/Accounts/UserAccountController.php`, `app/Models/User.php`, `app/Actions/Fortify/ResetUserPassword.php`
- `app/Notifications/CustomerAccountPendingNotification.php`, `app/Notifications/CustomerAccountApprovedNotification.php`, `app/Notifications/CustomerEmailVerificationNotification.php`
- `resources/js/pages/auth/customer-email-verification.tsx`
- `tests/Feature/DashboardSummaryTest.php`, `tests/Feature/MobileAuthTest.php`, `tests/Feature/ApiAccountAuthorizationTest.php`, `tests/Feature/UserManagementTest.php`
- `tests/Feature/Auth/RegistrationTest.php`, `tests/Feature/Auth/CustomerEmailVerificationTest.php`, `tests/Feature/Auth/PasswordResetTest.php`

## Endpoint changes

| Existing endpoint | Phase 3 behavior |
| --- | --- |
| `GET /api/dashboard/cashier-summary` | Adds today's revenue, sales by date and category, top products ranked by revenue, and quantities grouped by their persisted selling unit. Accepts `days=7` or `days=30`. |
| `GET /api/dashboard/production-summary` | Adds completed deliveries, production by category, and the last 14 calendar days of production. Retains recorded material consumption and historical coverage fields. |
| `POST /api/mobile/customers/register`, `POST /register` | Creates a pending customer with a valid, unique email and returns approval instructions. |
| `POST /api/mobile/auth/login` and protected Sanctum routes | The shared eligibility check uses approved account status for customers. |
| `PATCH /customer-accounts/{user}`, `PATCH /customer-accounts/{user}/status` | Clearing verification on an email change and treating the approval notice as optional keep the stored status authoritative. |
| `POST /forgot-password`, `POST /reset-password` | Email recovery checks whether the customer address is verified before sending a reset link or processing a reset. |

Existing product, batch, order, receipt, and service-request paths supply the shared record views. Phase 3 added no routes or migrations.

## Verification

- Flutter formatting and analysis passed, all 64 Flutter tests passed, and the Flutter web build completed. The 390 px widget test verifies the Production header, batch dialog, and reports fit on a phone-width layout.
- Laravel API route listing showed 29 routes. The focused regression suite passed 84 tests and 546 assertions, with 3 configuration-dependent skips.
- The full Laravel suite on isolated SQLite passed 316 tests, skipped 11, and had 6 failures in the existing SVG chart and PDF layout tests. The failures cover chart dimensions and series ordering, plus PDF spacing and margins.
- The Laravel web Vite build and TypeScript check passed.
- At a 390 px viewport, the final Flutter build in Chrome showed a cashier's ₱75.00 summary, reopened the saved receipt with PHP 25.00 change, and displayed the report. Production showed the saved 75 kg batch, its material snapshot, the persisted order, and production totals. An approved customer signed in with an unverified address, saw 12 kg on the stocked product and No Stock on the empty product, and opened the persisted order and price. Chrome also showed inline missing-quantity feedback, confirmed a real custom formulation submission, and showed the refreshed request history. All four scenarios passed without browser exceptions.
- Live HTTP checks on the same database confirmed pending registration and blocked sign-in, then approved that account through the Super Administrator web endpoint. The customer subsequently signed in and used a Sanctum token while the email remained unverified. Separate checks confirmed exact custom formulation instructions in saved history and matched the cashier's filtered kilogram total.

