# FeedTrack Phase 5G.4–5G.7 implementation report

## Phase 5G.4 — Formulation management

The React formulation editor uses a shared integer-gram summary. Ingredient percentages use reference batch weight and can total more than 100% when the recipe includes an allowance. The editor presents incomplete, matched, or allowance states. It uses a labelled native checkbox for allowance confirmation after the shared widget failed to activate in Chrome. Editing the reference weight or ingredients clears the confirmation. Both the button and submit handler enforce the same conditions. The dedicated Laravel controller already exposes all five requested validity fields through `FeedFormula::metadata()` and eager-loads ingredients and materials. Existing recipe rows remain visible. The checkout's dedicated page has an edit pencil and its Laravel routes provide listing, creation, and update, so the editor preserves those operations.

## Phase 5G.5 — Production previews

React scales each recipe as one allocation and compares requirements against unreserved stock. The production preview shows the reference and planned quantities, multiplier, rounded formulated input and allowance, material requirements, and signed remaining stock. Regular production sends the existing lifecycle request and revision token. Legacy corrections show saved formula and requirement data and enforce the existing reconciliation constraints. Flutter uses the same rounding while offline, shows stocked and reserved values when known, and indicates when an older cache has no authoritative reservation information.

## Phase 5G.6 — Production exceptions

The Laravel log captured MySQL error 1062 on the globally unique `production_batch_code_unique` index. `ProductionBatchCodeService::nextCode()` previously counted only rows for a feed ID even though distinct feed variants can map to the same date, category, and type prefix. It now locks and queries the matching prefix, allowing variants to share its sequence. Regression coverage includes two density variants with the same prefix. The Laravel lifecycle validates decimal shape and range before BCMath, checks the formula before reading it, and uses a single transaction for reservations and creation.

The earlier `all()` on an array occurred in Laravel's test response diagnostic after a failed redirect assertion. The JSON session serializer stores the flashed validation bag as an array for storage. The regression tests check validation and redirects in the normal application request flow. Global session and Inertia configuration was left untouched.

## Phase 5G.7 — Regression verification

- Laravel passed 99 relevant tests with 1,057 assertions on isolated SQLite. The run includes formulation validation and API access, production lifecycle and corrections, replay, inventory reservation, custom production, production reports, and forecasting consumers.
- Laravel Pint and PHP syntax checks passed for the six modified PHP files.
- All 134 frontend tests passed. Laravel, TypeScript, and Flutter use the same eight fixtures for exact weight, allowance, cumulative rounding, stable order, invalid recipes, zero allocation, reserved stock, and overflow.
- `npm run types:check` and `npm run build` passed. Vite finished the final production build in 3 minutes and 5 seconds.
- Prettier and scoped ESLint checks passed. Project-wide ESLint flagged six existing issues in `resources/js/components/feedtrack/order-product-select.tsx` and `resources/js/pages/orders/index.tsx`. The Phase 5G changes did not edit either source file.
- All 179 Flutter tests passed. Dart formatting passed and Flutter analysis reported no issues.
- Headless Chrome verified the production preview at 390 px. With 100 kg physical stock and 40 kg reserved, the preview showed a 20 kg shortage for an 80 kg batch. The shortage cleared at 50 kg, and the page fit the viewport.
- At 1280 px, Chrome verified that the formulation editor rejects underweight inputs, requires allowance confirmation, enables saving after confirmation, and clears confirmation when ingredients change. The automated check allowed DOM activation of the checkbox after attempts with browser keyboard and pointer events. Manual device interaction was outside this run.

## Modified files

Paths in the first two groups are relative to `feedtrack`. Flutter paths are relative to `feedtrack_fluttermobile`.

| File | Change |
| --- | --- |
| `resources/js/lib/production-quantities.ts` | Adds `parseKilograms`, `formatKilograms`, `ingredientPercentage`, `summarizeFormulation`, `scaleIngredients` and `calculateAvailability`, and centralizes the existing scalar helpers. |
| `resources/js/components/feedtrack/production/measurements.ts` | Re-exports existing converter, percentage, scalar-loss and threshold helpers from the shared utility. |
| `resources/js/pages/feed-formulations/index.tsx` | Updates ingredient percentages, statuses, reset behavior and the submit guard in `FeedFormulationsIndex`. |
| `resources/js/components/feedtrack/production/types.ts` | Extends the existing formulation and stock types. |
| `resources/js/components/feedtrack/production/create-production-batch-form.tsx` | Updates `CreateProductionBatchForm` to use shared allocations and the stock-based save guard. |
| `resources/js/components/feedtrack/production/production-formulation-table.tsx` | Updates `ProductionFormulationTable` to render supplied allocations and stock. |
| `resources/js/components/feedtrack/production/ingredient-requirements-preview.tsx` | Replaces the alternate calculation in `IngredientRequirementsPreview` with the shared rules. |
| `resources/js/components/feedtrack/production/measured-production-form.tsx` | Updates `MeasuredProductionForm` and historical correction requirements. |
| `resources/js/components/feedtrack/production/custom-production-form.tsx` | Keeps available stock correct after `current_stock` was aligned to physical stock. |
| `resources/js/pages/production/create.tsx` | Uses the workspace heading hierarchy on direct batch creation. |
| `resources/js/pages/production/index.tsx` | Maps historical requirements and revision data to corrections and uses the workspace table alignment. |
| `app/Http/Controllers/Production/ProductionController.php` | Updates formulation and raw material stock responses and the deduction revision fields. |
| `app/Services/ProductionLifecycleService.php` | Validates planned weights at the `createBatch` service boundary. |
| `app/Services/ProductionBatchCodeService.php` | Updates `nextCode` to sequence shared prefixes. |
| `tests/Feature/ProductionBatchCodeTest.php` | Tests shared prefixes across feed variants. |
| `tests/Feature/ProductionManagementTest.php` | Checks physical, reserved and available stock in the web response. |
| `tests/Feature/ProductionScalingAlignmentTest.php` | Covers shared scenarios A–H and rejects malformed plans before reservation. |
| `tests/Frontend/production-measurements.test.mjs` | Keeps scalar coverage against the new shared module. |
| `tests/Frontend/production-quantities.test.mjs` | Covers shared scenarios A–H and formulation summary states. |
| `tests/Frontend/production-management.test.mjs` | Verifies current lifecycle entry, formulation summary, shared availability, and audited correction and void controls. |
| `tests/Frontend/feedback-mutation-wiring.test.mjs` | Verifies that both production entry points use the shared batch form and report server validation errors. |
| `tests/Frontend/management-workspace.test.mjs` | Checks the current responsive production summary grid and original card treatment. |
| `tests/Frontend/semantic-actions-and-badges.test.mjs` | Verifies quantity increment wiring separately from create actions that use a plus icon. |
| `lib/models/feed_formula.dart` | Parses and keeps physical, reserved and available stock. |
| `lib/models/production_quantities.dart` | Keeps integer-gram scaling aligned with the same largest-remainder fixtures. |
| `lib/screens/production/production_entry_form.dart` | Adds allowance and cached stock feedback to the existing production entry flow. |
| `test/production_measurements_test.dart` | Covers shared scenarios A–H and legacy cache fields. |
| `test/dashboard_wiring_test.dart` | Verifies the measured production preview and reservation feedback. |
| `docs/PHASE_5G_OFFLINE_PRODUCTION.md` | Documents the current API, cache and queue, restart behavior, and Phase 5H extension points. |

## Offline readiness

Completed one-step measured entries can be stored through the existing Flutter queue and survive restart. The authenticated server remains authoritative when posting. The web lifecycle still needs a connection for creation, start, finish, completion and cancellation. Phase 5H should extend `routes/api.php`, `ProductionLifecycleService`, and the Flutter `offline_store.dart`, `offline_operation.dart`, `offline_sync.dart`, `offline_gateway.dart`, and production service and screens for ordered operations, replay and reconciliation. See the separate offline handoff for the storage structures and API contract.
