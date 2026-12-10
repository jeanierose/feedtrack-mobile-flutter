# FeedTrack measured production and Pricing UI

## Production workflow

The Super Administrator can save kilogram-based formulations as drafts, activate them after reviewing any weight difference, and archive them. Several approved formulations can exist for one feed product. Production requires an explicit choice when there is more than one eligible version. Editing an active formulation saves a successor and preserves the previous ingredient list. The associated feed supplies the actual category and density. The adjustment between ingredient weight and the nominal reference stays visible in the formulation.

Production uses the selected reference batch and calculates each ingredient as **reference ingredient weight × planned batch weight ÷ reference batch weight**, rounding once to the nearest 0.001 kg. The form suggests those amounts and shows current stock, estimated remaining stock, and threshold or shortage indicators. The operator confirms measured consumption and enters actual output. Ingredient deviations require an explanation. The server recalculates the requirements and checks the formulation revision and locked inventory before posting.

The completed batch records its planned weight, each calculated and actual ingredient quantity, actual finished output, recoverable residue, loss reason, remarks, and the responsible user and date. The measured batch also stores the before and after finished-feed balance. The batch details modal exposes those balances together with the ingredient deduction snapshots. Legacy records without measured input display missing measurements as unavailable.

| Calculation | Rule |
| --- | --- |
| Formulation weight difference | Sum of reference ingredients − reference batch weight |
| Actual weight difference | Actual input − actual finished output |
| Unrecoverable loss | Actual input − actual finished output − physically recorded recoverable residue |
| Loss rate | Unrecoverable loss ÷ actual input × 100 |
| Yield | Actual finished output ÷ actual input × 100 |
| Expected loss and output | Optional configured percentage × calculated input, then calculated input − expected loss |
| Packaging equivalents | Whole sacks are floor(actual output ÷ 50 kg). Loose weight is the remainder. |

Zero usable output can be recorded with positive measured input and an explanation. Weight gain requires reconciliation before posting. Recoverable residue requires a remark describing where it is held for review and stays separate from available stock. No general mixed-residue inventory classification was introduced.

The existing transaction, inventory, submission token, batch code, activity log, and operation audit services handle posting and reversal. The transaction locks stock rows, subtracts actual ingredient usage, and adds only usable output. Loss is already included in the input deduction. Corrections use saved snapshots to reverse prior movements, reject insufficient downstream finished stock, and preserve before and after audit records. A repeated mobile submission retains its original confirmed result. The new mobile flow preserves the exact measured payload and formulation hash in the offline queue. Old unsubmitted drafts without output require review. Previously attempted tokens reconcile through existing replay safeguards.

## Reporting and forecasting

Production reports show planned quantities, measured input, actual output, loss, yield, product and batch breakdowns, and measurement coverage. Aggregate percentages use summed input and output or loss from measured batches. The production PDF uses FeedTrack's existing PDF renderer and layout. Raw material usage reads recorded deduction snapshots at kilogram precision.

The existing Holt-Winters pipeline uses saved finished-output weights for completed production. Its sales and procurement series retain their separate sources. A new raw-material consumption input series uses measured batches' recorded ingredient deductions by closed Manila month. It uses the existing Holt-Winters model and parameters. Historic production weights and imported forecasts are retained. Older batches with no measured input do not enter measured consumption forecasts or loss-rate denominators. The consumption forecast starts reporting estimates as soon as its series satisfies the existing model's training requirements.

## Access

| Role | Formulations | Measured production | Pricing |
| --- | --- | --- | --- |
| Super Administrator | Create, review, activate, and archive | Web recording, history, corrections, voids, reports | Read-only Inventory supervision |
| Administrator | Existing web viewing | Existing authorized history and reports | Web management |
| Production Staff | Approved versions through the existing mobile authorization | Mobile recording, history, stock and summaries | Existing mobile access |
| Cashier | No access to internal formulations | Existing sales access | Applicable selling prices through authorized catalog endpoints |
| Customer | No access to operational data | Existing ordering and catalog access | Applicable catalog prices |

The web Production, Feed Formulations, and Reports routes remain in place. The mobile `GET /api/feed-formulas/{feed}/options` lists active versions. The existing `GET /api/feed-formulas/{feed}` accepts `formula_id` and an optional `planned_quantity` for a stock and requirements preview. The existing `POST /api/production-batches` accepts the target weight, `formula_id`, its revision hash, `ingredients[].actual_quantity_kg`, `actual_output_kg`, and loss details. The existing history endpoint includes measured quantities while preserving the response keys used for previous records.

## Notebook reference reconciliation

| Reference | Nominal kg | Sum of listed ingredients kg | Difference kg |
| --- | ---: | ---: | ---: |
| A — Dry Ration | 1,000.000 | 1,001.000 | +1.000 |
| B — Kid Ration | 1,000.000 | 1,001.000 | +1.000 |
| C — Milkers | 1,000.000 | 1,001.000 | +1.000 |
| D — Hog Grower | 1,000.000 | 990.500 | −9.500 |
| E — Hog Mash | 800.000 | 801.600 | +1.600 |
| F — Hog Grower | 800.000 | 800.320 | +0.320 |
| G — Gestating | 1,000.000 | 1,000.000 | 0.000 |
| H — Laying Mash | 200.000 | 200.220 | +0.220 |

D uses the transcribed 5 kg Shell Powder value for the calculation and requires confirmation. F uses the transcribed 195.920 kg Yellow Corn value. Its recorded alternative of 196 kg gives 800.400 kg, or +0.400 kg. D and F are independent recipes. Ingredient aliases TK-TK, RBD 1, Bio-Fos, and Pen Mix and the applicable densities need MBRLC confirmation before mapping or importing the recipes. The figures are reference material and do not determine measured waste.

## Pricing UI

Both Pricing views use FeedTrack's Inventory-style tabs and existing control typography and spacing. Pricing tables center status headers and indicators in both axes. Edit buttons use the existing sea-green primary action with a white pencil, and history remains an outlined icon action. Inventory Raw Materials keeps its five columns with left-aligned quantities, consistent cell padding, and vertically centered rows and actions. Raw Materials and Feed Products retain horizontal scrolling inside the table at narrow widths.

## Files and schema

- Laravel formulation and production work is in `app/Models/{FeedFormula,FeedFormulaItem,FeedFormulation,Production}.php`, `app/Services/{ProductionBatchService,ProductionMeasurements}.php`, the existing Production and Feed Formulation web controllers and requests, `app/Http/Controllers/Api/{FeedFormulaApiController,ProductionBatchApiController,DashboardSummaryController}.php`, `app/Http/Middleware/RememberMobileSubmission.php`, and `routes/api.php`.
- Inventory precision reuses `app/Casts/KilogramQuantity.php`, the Inventory, InventoryAdjustment, SaleStockMovement, and ForecastObservation models, and the existing Inventory, InventoryAdjustment, OrderSale, MaterialDelivery, RawMaterialStockAdditions, and RawMaterialStockHistory services. The raw processing controller and adjustment request respect the shared precision. `DemoDataService.php` supplies explicit measured fixture values in its existing demo workflow.
- Reports and forecasts are in `app/Services/Reports/{ProductionReportService,RawMaterialUsageReportService,ReportWeight,ReportDocumentFactory}.php`, `ReportDashboardController.php`, `app/Services/Forecasts/{OperationalForecastSynchronizer,ForecastingService}.php`, `app/Support/ForecastSeries.php`, and `ForecastDashboardController.php`.
- The web UI uses `resources/js/components/feedtrack/production/{measured-production-form,measurements,types}` and the Production, Feed Formulations, Reports, and Forecasting pages. Pricing is in `resources/js/pages/pricing/index.tsx`, `resources/js/components/feedtrack/pricing/pricing-workspace.tsx`, and the Inventory stock table and sections under `resources/js/components/feedtrack/inventory`.
- Flutter uses `lib/models/{feed_formula,production_batch,production_quantities,transaction_requests}.dart`, `lib/services/{feed_formula_service,production_batch_service}.dart`, `lib/screens/production/{production_entry_form,production_batch_history}.dart`, and the existing offline gateway, reads, synchronization and feedback widgets.
- New Laravel regression tests include `MeasuredProductionTest.php` and `ProductionMeasurementReportTest.php`. Existing formulation, production, forecasting, integrated workflow, pricing-upgrade, and frontend tests cover the release behavior. Flutter coverage includes `production_measurements_test.dart`, `production_submission_flow_test.dart`, production history, and dashboard wiring.
- The additive migration `2026_12_09_000003_add_measured_production_and_formula_versions.php` adds formulation names, versions, status, creator and review metadata, optional expected loss, nullable batch measurements, and increased weight precision in production, inventory, relevant stock history and forecast observations. The per-feed unique index becomes a per-feed-and-version unique index. Existing quantities and snapshots are retained, and historical loss stays unset.

## Rollout

The configured database has the feed availability migration applied and shows the measured-production migration as pending. Apply it from the Laravel checkout after approval. Rebuild the web assets and release the updated Flutter client with the measured production API.

```powershell
php artisan migrate:status
php artisan migrate --path=database/migrations/2026_12_09_000003_add_measured_production_and_formula_versions.php
npm.cmd run build
```

Measured posting uses kilogram-based material and finished-feed inventory. Existing non-kilogram feed balances require an authorized stock-unit reconciliation before measured posting. The deployment and any operational recipe import remain manual.

The work supports Department Head formulation and production oversight, Business Office Head reporting, Production Staff measured mobile recording, and SDG 12 material-use and loss monitoring.

## Verification

- Isolated Laravel suite passed 451 tests with 5,489 assertions and eight optional Fortify skips. The run included production, pricing, authorization, forecasting, and PDF tests using headless Chrome.
- The frontend suite passed all 129 tests. TypeScript, frontend lint, and the production build passed.
- On disposable MySQL 8.4.6, the migration preserved legacy weights and stock and accepted versioned formulations and three-decimal quantities. Two batches competing for the same stock produced one posting and one insufficient-stock rejection. The final raw balance was 40.125 kg and the recorded finished output was 59.999 kg.
- Chrome verified both Administrator Pricing product tabs at 1280 pixels and both read-only Super Administrator tabs and Raw Materials stock alignment at 390 pixels. At 390 pixels, the measured form kept its controls within the form, previewed 0.125 kg of loss from 50.000 kg of input, posted 49.875 kg of output, and displayed the finished stock change from 250.00 kg to 299.875 kg in batch details. The browser reported no JavaScript exceptions in those flows.
- Flutter analysis reported no issues. The full suite passed 169 tests, followed by 18 targeted production tests after the final history fields and a 390 × 844 widget-flow check. Mobile verification used mocked API traffic. Android hardware and live-mobile integration remain unverified.
