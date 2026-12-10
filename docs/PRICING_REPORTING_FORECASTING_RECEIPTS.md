# Pricing, reporting, forecasting, and receipts

## Existing workflows and gaps

FeedTrack already used Laravel to authorize sales and deduct stock, recorded order line prices, and supported cashier order payments. The catalog held a single legacy price alongside a stock unit. Checkout could only sell feed products. Existing report exports used Spatie Laravel PDF and headless Chrome. Mobile could preview a saved sale, while customer order history lacked an owner-scoped receipt download. Date-based reports and Holt–Winters forecasts already existed, with different period options across screens and no measured rolling backtest visible to users.

## Catalog pricing and transaction rules

- Feed prices are maintained separately by kilogram and by 50 kg sack. FeedTrack uses the sack weight for quantity conversions and the listed price for the selling unit. A legacy price applies when its recorded inventory unit matches the sale unit. Missing or nonpositive prices are unavailable.
- Administrators configure raw-material prices independently of supplier costs. For a material enabled for sale by weight, handling is charged once per raw-material line at the configured rate. An omitted charge means no handling charge. The cashier can select listed, enabled materials with kilogram stock and a positive selling price.
- Laravel multiplies quantity by the selling price, truncates the subtotal to centavos, adds handling, and verifies payment and change. The client shows an estimate and can supply a quote for change detection. Laravel owns the final calculation and stock deduction.
- Laravel validates mixed and raw-material sales, locks the relevant records, checks stock, and records the sale, payment, item snapshots, and inventory movements in one transaction. A mobile retry reuses its submission token. Void and correction workflows reverse the recorded stock quantities. Existing corrected lines retain their saved prices and handling.
- Sales and financial amounts include mixed and raw-only transactions. Feed-product rankings count only feed quantities.
- Flutter can queue native-unit feed sales using its existing offline workflow. Sales containing raw materials or alternate feed units require a server connection for checkout.

### Read-only MySQL catalog check

The configured database contained 21 feed records. It had no activity flag or independent kilogram and sack columns at the time of the check. Seven records had positive legacy prices associated with kilogram inventory. These are the recorded values, including separate IDs with the same product name.

| Feed ID | Catalog name | Recorded rate for kg inventory (PHP) |
| --- | --- | ---: |
| 1 | Hog Starter | 677.00 |
| 2 | Hog Grower | 1,500.00 |
| 3 | Hog Finisher | 1,200.00 |
| 4 | Hog Starter | 890.00 |
| 5 | Hog Grower | 900.00 |
| 6 | Hog Finisher | 40.00 |
| 22 | 7kinds | 1,230.00 |

The other 14 records had positive legacy price fields without an associated stock unit. An administrator needs to confirm applicable rates for IDs 7–19 and 23. Existing MySQL records were only read.

## Reporting periods

Reporting uses inclusive Philippine business-date bounds. Daily, weekly, monthly, quarterly, yearly, and custom selections apply where appropriate. Quarterly selections use YYYY-Qn. Custom selections require valid start and end dates in chronological order. Current inventory displays the time of the stock snapshot. Movement history uses the selected period.

The cashier and production mobile summary screens query Laravel with the selected business dates. Web sales, production, usage, distribution, inventory history, expenses, and financial reporting use the same period rules. The Inventory Management history includes the recorded walk-in sale deductions, correction returns, and void returns.

## Forecast methodology

The model uses additive Holt–Winters with a 12-month seasonal period and at least 24 consecutive monthly observations. Rolling one-step predictions train on earlier observations only, hold out up to 12 later months in chronological order, and report metrics when at least three eligible holdouts are available. MAE and RMSE use the series unit. WAPE divides total absolute error by the sum of absolute actuals. MAPE uses nonzero actuals. A missing denominator means the percentage metric is unavailable. Negative output for nonnegative series is bounded at zero. Stored results retain the target month and training cutoff.

### Measured historical accuracy

Laravel imported 229 observations from the five checked-in MBRLC CSVs into a new SQLite database. These comprised 44 sales months, 41 production months, and 144 procurement material-months. Two refreshes with statsmodels 0.14.6 returned the same six forecasts and backtest metrics.

| Series | Held-out months | Samples | MAE | RMSE | WAPE | MAPE |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Sales (PHP) | 2025-09 to 2026-08 | 12 | 256,767.65 | 276,459.81 | 21.97% | 24.38% |
| Feed production (kg) | 2025-01 to 2025-09 | 9 | 5,391.08 | 6,904.54 | 15.18% | 15.63% |
| Corn (kg) | 2025-01 to 2025-12 | 12 | 137.97 | 153.93 | 1.09% | 1.08% |
| Rice bran (kg) | 2025-01 to 2025-12 | 12 | 149.70 | 170.01 | 1.09% | 1.09% |
| Soybean meal (kg) | 2025-01 to 2025-12 | 12 | 112.64 | 116.16 | 1.23% | 1.23% |
| Copra meal (kg) | 2025-01 to 2025-12 | 12 | 126.72 | 152.69 | 0.96% | 0.96% |

The CSV-only refresh generated historical targets of September 2026 for sales, October 2025 for production, and January 2026 for procurement. The measured errors describe those datasets and periods. A current next-month forecast requires a sufficiently recent consecutive block of verified observations. Blank production months remain missing, cancelled and voided sales are excluded, and procurement quantities must use compatible kilogram units. Procurement forecasts estimate demand from recorded incoming quantities and do not measure actual material consumption.

## Receipts

The cashier opens a server-confirmed sale from checkout or history and can preview or download its PDF. Customers see their own order summaries while payment is pending. After the cashier confirms payment, the server checks order ownership and sale eligibility at every receipt request. Production delivery confirmation remains a separate action.

Preview and download read the saved item labels, rate, handling, quantity, date, cashier, total, tender, and change. Voided sales are unavailable as paid receipts. Flutter passes the downloaded server PDF to the platform save/share interface. The document is a FeedTrack payment record for the MBRLC Feed Mill.

### API and storage

The sales catalog endpoint at /api/sales/catalog supplies authorized checkout items and rates. Staff download from /api/sales/{sale}/receipt.pdf. Customer orders include a receipt_available field. Customer receipt data and PDF use /api/orders/{order}/receipt and /api/orders/{order}/receipt.pdf. Web purchase history is at /customer/purchases.

The pricing migration adds separate feed rates, raw-material sale enablement and pricing, item and stock snapshots, and handling charge totals. Forecast accuracy remains with stored model metadata.

The forward migration is 2026_12_05_120001_enhance_sale_pricing.php. It introduces the sale_stock_movements table and a raw_material_id on sale items. A line identifies either a feed product or a raw material. Existing records retain their original saved line totals.

### Source locations

| Area | Laravel and React | Flutter |
| --- | --- | --- |
| Pricing and sales | Pricing migration, feed and raw-material models and master-data pages, checkout catalog, sale requests, OrderSaleService.php, sales controllers and pages | feed_product.dart, sale_catalog_material.dart, transaction_requests.dart, sale_service.dart, cashier and customer dashboards |
| Reporting | ReportPeriod.php, report and dashboard controllers and services, report filter and export components | Report summary model and service, cashier and production dashboards |
| Forecasts | Holt–Winters Python process, forecast result, refresh, import and synchronization services, forecasting dashboard | Reads server reporting summaries |
| Receipts | SaleReceiptData.php, SaleReceiptController.php, API and web routes, ReportPdfService.php, receipt Blade view, purchase history page | sale_receipt.dart, order_summary.dart, sale_receipt_dialog.dart, order_details.dart, Sync Center, printing dependency |

Regression coverage changed in MixedSalePricingTest.php, ReportPeriodTest.php, SaleReceiptAccessTest.php, ForecastHistoryImportTest.php, ForecastOperationalSyncTest.php, ForecastRefreshTest.php, ForecastSummaryTest.php, PythonHoltWintersForecasterTest.php, and export-report-modal.test.mjs. PHP report regression fixtures in ReportSummaryTest.php, ReportPdfExportTest.php, and PhaseFiveAdminOperationsWorkflowTest.php use the configured report business date. Mobile regression coverage is in sale_receipt_test.dart and report_period_test.dart.

## Verification

- Isolated Laravel receipt tests passed with 43 assertions covering confirmation, customer ownership, pending summaries, saved pricing, inventory, and voids.
- The Laravel regression suite passed 400 tests with 11 skips and 3,830 assertions using a forward-migrated SQLite fixture. Business-date fixtures follow the same Philippine date as the report defaults, including the hours when the server's UTC day is different.
- Pricing, reporting periods, and receipt checks passed 28 tests with 148 assertions in a newly initialized MySQL 8.4.6 fixture.
- Authenticated customer and mixed-sale receipts rendered through Spatie and sandboxed headless Chrome. PDF.js verified one page per receipt. The customer PDF showed the saved PHP 17.00 unit price, PHP 34.00 total, PHP 40.00 tender, and PHP 6.00 change. The mixed PDF showed both items, the PHP 30.00 labor charge, PHP 264.00 total, PHP 300.00 tender, and PHP 36.00 change.
- The Flutter suite passed 147 tests, including the period query and 360 px layout regression checks. Flutter analysis reported no issues.
- The Android debug APK built successfully. The first attempt lacked network access for Gradle and succeeded when the build could reach the required dependencies. Gradle emitted Java 8 source and target deprecation warnings.
- Web ESLint, TypeScript, and the production build passed. Of 109 Node frontend tests, 108 passed. The customer email-verification feedback assertion still expects a showSuccess call.
- ADB reported zero connected devices. Physical Android save/share and staging acceptance remain pending.

## Remaining acceptance items

The configured MySQL catalog still needs confirmed kilogram prices for the 14 products identified in the audit. Applying the forward migration and assigning those rates are deployment and administrator actions. The receipt output is a FeedTrack payment record, with no tax registration or invoicing data added. The historical CSVs end before the current reporting month and therefore cannot independently establish a current next-month forecast.
