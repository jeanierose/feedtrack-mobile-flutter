# FeedTrack mobile workflow implementation

The redesign uses the [previous Production Staff Home capture](production-home/home-390.png) and the existing Black Forest, Sea Green, Dark Teal, and Platinum palette.

| Requested feature | Status | Implementation |
| --- | --- | --- |
| Uniform dashboard structure | Implemented and tested | Production Staff, Cashier, and Customer reuse the identity header and compact page title. Active pages fill the viewport. Tappable records share the same rectangular surface and status badges. |
| Production Home | Implemented and tested | The Home title and accessible sync icon sit below the identity header. The Laravel KPI cards follow directly, with equal Production and Deliveries shortcuts underneath. Temporary connection feedback and access to the Sync Center are preserved. |
| Inventory preview | Implemented and tested | Home shows up to three actual inventory records with category, quantity, unit, and available stock status. Quantities sort descending within compatible units. Mass units normalize to kilograms for ranking, and inventory IDs break ties. Unit groups have a deterministic order. A tap selects the category and filters to the exact inventory ID. |
| Production category navigation | Implemented and tested | Chicken, Pig, and Cow & Goats use rectangular chevron rows. The selected category opens a shared page that filters all fetched Laravel products by that category. |
| Production entry | Implemented and tested | Selecting a feed opens a large, scrollable sheet with the category, formula, quantity and unit, 50 kg sack equivalent, validation and retry, and a close action. Online confirmation, local pending storage, and same-key reconciliation use the existing production path. |
| History preview and full page | Implemented and tested | The preview shows four saved batch references and statuses. View More opens the paginated list. A separate local-draft section preserves Pending Sync and Awaiting Confirmation. The client deduplicates batches by ID when appending pages. |
| Batch details | Implemented and tested | Details display saved feed, date, recorded timestamp, kilograms and sacks, staff attribution, raw-material deductions, and persisted stock movements when available. |
| Edit, update, and delete in mobile | Blocked by an existing authorization or business rule | Existing correction and void actions are Super Administrator web operations. Production Staff mobile history is read-only. The web workflow uses server validation, transactions, locking, persisted snapshots, and audit records. |

## API and historical limits

The existing `GET /api/production-batches` response now provides `created_at`, `producer_name`, `voided_at`, and `inventory_movements`. Raw-material before and after balances come from the stored deduction snapshot. The API reports unavailable historical balances separately from a saved empty snapshot. The timestamp represents record creation, since the original physical production time is unavailable. The schema does not retain finished-feed and reversal balances or batch-level allocation to later sales. Existing web corrections and reversals enforce the available finished-feed quantity at the pooled stock level.

Laravel lists 29 API routes. Mobile batch creation continues to use `POST /api/production-batches` with Laravel's submission-token protection.

## Files

- **Production UI** [dashboard](../lib/screens/production/production_dashboard.dart), [entry form](../lib/screens/production/production_entry_form.dart), [new batch history page](../lib/screens/production/production_batch_history.dart), [new inventory ranking](../lib/screens/production/inventory_preview.dart).
- **Production data** [batch model](../lib/models/production_batch.dart), [batch provider](../lib/providers/production_batch_provider.dart).
- **Shared and role UI** [new dashboard header and title](../lib/app/dashboard_page_chrome.dart), [record components](../lib/app/feedtrack_ui.dart), [sync components](../lib/offline/offline_widgets.dart), [Cashier](../lib/screens/cashier/cashier_dashboard.dart), [Customer](../lib/screens/customer/customer_dashboard.dart).
- **Flutter tests** [dashboard wiring](../test/dashboard_wiring_test.dart), [new role layout tests](../test/role_dashboard_layout_test.dart), [new inventory ranking tests](../test/production_inventory_preview_test.dart).
- **Laravel** [batch API controller](../../feedtrack/app/Http/Controllers/Api/ProductionBatchApiController.php), [production API tests](../../feedtrack/tests/Feature/ProductionApiAuthorizationTest.php).

## Automated verification

- Dart formatting completed, Flutter analysis found no issues, all 99 Flutter tests passed, and the Flutter web release build succeeded. Widget tests covered all three dashboards at 360, 390, 415, and 430 px. They also covered route-scoped production save, exact inventory filtering, history pagination, and same-key reconciliation.
- The focused Laravel suite passed 49 tests and 284 assertions. This includes mobile authorization, historical fields, replay, and the existing audited correction and void workflows.
- The full isolated Laravel suite passed 323 tests, skipped 11, and reproduced the six existing SVG chart and PDF layout failures. The failures concern report chart palette and ordering, PDF document styling and title spacing, and physical page margins.

## Chrome acceptance

The running Flutter build used Laravel and a disposable MySQL database. Chrome confirmed the real KPI values, sorted inventory and exact navigation, the sync icon and its secondary Sync Center action, and four-item history with recorded batch details. A live online submission received a confirmed save and one stock update. A live offline draft left MySQL stock intact, survived a page reload, and synchronized after reconnecting with one raw-material deduction and one finished-feed increase.

The Production Staff, Cashier, and Customer dashboards passed browser checks at 360, 390, 415, and 430 px. Cashier and Customer each opened their existing Orders page using bottom navigation.

The reconciled batch appeared in saved history and the updated Production total appeared on Home. The [390 px Home](../.dart_tool/mobile-workflow/home-390.png), [430 px Production page](../.dart_tool/mobile-workflow/production-430.png), and [415 px entry sheet](../.dart_tool/mobile-workflow/entry-415.png) were visually inspected.
