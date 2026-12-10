# FeedTrack Phase 2 implementation summary

Flutter uses the existing Laravel and Sanctum API. Laravel prices orders, records transactions, and applies inventory changes.

| Workflow | Flutter files | Laravel files and routes |
| --- | --- | --- |
| Customer checkout and history | `lib/screens/customer/customer_dashboard.dart`, `lib/models/order_summary.dart`, `lib/models/transaction_requests.dart`, `lib/models/submission_token.dart`, `lib/providers/order_provider.dart`, `lib/services/order_service.dart`, `lib/app/app.dart` | `OrderApiController`, `StoreOrderRequest`, and `OrderWorkflowService`. Existing `GET/POST /api/orders` and `GET /api/orders/{order}` return the saved number, amount, and status. Laravel checks available finished stock at submission and deducts stock at sale completion. The existing web Orders page reads the same records. |
| Special-service requests | Customer dashboard and route wiring, `lib/models/customer_service_request.dart`, `lib/providers/service_request_provider.dart`, `lib/services/service_request_service.dart` | `ServiceRequest`, `ServiceRequestApiController`, `ServiceRequestController`, the new Inertia page under `resources/js/pages/orders`, and the admin sidebar. Customer `GET/POST /api/service-requests`. Admin and superadmin web `GET /service-requests` and `PATCH /service-requests/{serviceRequest}`. |
| Walk-in and order-linked receipts | `lib/screens/cashier/cashier_dashboard.dart`, `lib/screens/cashier/sale_receipt_dialog.dart`, `lib/models/sale_receipt.dart`, `lib/providers/sale_provider.dart`, and `lib/services/sale_service.dart` with existing order and request classes | `SaleApiController`, `SaleItem`, and `OrderSaleService`. Reuses `POST /api/sales` and `POST /api/orders/{order}/complete-sale`. Uses `GET /api/sales` for history and new `GET /api/sales/{sale}` to open a saved receipt. |
| Production history and raw material usage | `lib/screens/production/production_dashboard.dart`, `lib/models/production_batch.dart`, `lib/providers/production_batch_provider.dart`, and `lib/services/production_batch_service.dart` | `ProductionBatchApiController`. New paginated `GET /api/production-batches` lists saved batches and deduction snapshots. Existing `POST /api/production-batches` still runs the formulation and inventory transaction and accepts submission tokens. |
| Order approval and physical delivery | Production, customer, and cashier dashboards and the shared Flutter order files | `Order`, `OrderWorkflowService`, and `OrderApiController`. Existing `PATCH /api/orders/{order}/delivery-status` performs approval. New `PATCH /api/orders/{order}/delivery` records delivery after a completed payment and active linked sale. Delivery status is included in the existing order reads. |
| Production and inventory summaries | Production dashboard, `lib/models/dashboard_summary.dart`, `lib/models/inventory_item.dart`, and `lib/services/dashboard_service.dart` | `DashboardSummaryController`, `InventoryApiController`, and `RawMaterialUsageReportService`. Reuses `GET /api/dashboard/production-summary`, `GET /api/inventory`, and `GET /api/alerts/critical-inventory`. Material totals group recorded deductions by material and unit. |

Laravel route changes are in `routes/api.php` and `routes/web.php`. Three additive migrations create `service_requests`, add a nullable unit to `sale_items`, and add delivery timestamps and staff attribution to `orders`.

## Verification

- `dart format lib test` completed, `flutter analyze` reported no issues, and all 54 Flutter tests passed. Relevant tests are `dashboard_wiring_test.dart`, `customer_order_submission_test.dart`, `customer_service_request_test.dart`, `sale_receipt_test.dart`, `production_history_test.dart`, and `order_delivery_test.dart`.
- `php artisan route:list --path=api -v` reported 27 API routes. All 40 focused Laravel tests passed in SQLite, including regression tests for saved confirmations, stock moving once per transaction, rounded-zero batch rejection, and token retries. Coverage includes `PhaseTwoCustomerTest.php`, `PhaseTwoReceiptTest.php`, `OrderSalesApiAuthorizationTest.php`, and `ProductionApiAuthorizationTest.php`.
- The full Laravel suite recorded 309 passes, 11 skips, and six failures isolated to the existing `ReportChartSvgServiceTest` and `ProfessionalPdfLayoutTest` classes.
- A disposable MySQL database passed migrations and an API smoke test that exercised the transaction workflows through Laravel with Sanctum. The web app passed type checking and the new Inertia page passed its lint check.

## Deployment and historical records

- Deployment and device checks against the deployed API remain pending. The three migrations were exercised on the disposable database.
- Older batches without deduction snapshots show that material usage is unavailable. Historical sale items take their unit from related inventory where available. New sale items save their unit with the transaction. Receipt display names come from the related catalog and user records.
- The cashier can open and reopen the on-screen receipt. The Flutter app has no native print or PDF export integration.
