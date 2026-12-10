# FeedTrack Mobile Phase 7 UI Finalization

## Audit and Baseline

The Phase 1–6 reports describe role-scoped authentication, production and inventory, cashier sales and payment, customer order and service flows, and the offline queue. The current Flutter sources were checked against those reports and the later pricing and receipt implementation. The role dashboards already used shared record cards and page titles, but the customer catalog was a series of eagerly built rows. Checkout and production forms used several styles of cards, amount labels, and field spacing. Production also used a different bottom navigation surface from the other roles.

Catalog data still comes from the existing FeedProvider and Laravel catalog endpoints. Customer product taps open the existing detail view and use its quantity and stock rules. Checkout, receipt download, production entry, delivery, and synchronization remain wired to their existing controllers, providers, and services.

## Figma Frame Review

| Frame Inspected | Adapted Principle |
| --- | --- |
| [Big Cart Product Listing](https://www.figma.com/design/xEuf6VpAxpmsW8n5ir9Bul/?node-id=157-1012) | Image-first repeated cards with a clear product identity, price, selling unit, and action |
| [Big Cart Shopping Cart](https://www.figma.com/design/xEuf6VpAxpmsW8n5ir9Bul/?node-id=61-525) | Compact item rows and a distinct transaction summary |
| [Big Cart Categories](https://www.figma.com/design/xEuf6VpAxpmsW8n5ir9Bul/?node-id=160-989) | Clear, evenly spaced groups using FeedTrack’s existing categories |
| [E-Commerce Home Screen One](https://www.figma.com/design/XWvhJaFfPYGlzoNpWtCyNt/?node-id=47-3104) | Welcome hierarchy, readable section spacing, and grouped product information |
| [E-Commerce Product Details](https://www.figma.com/design/XWvhJaFfPYGlzoNpWtCyNt/?node-id=47-3217) | Separate image, pricing, quantity, and order-action regions |

The Figma integration returned design context and screenshots for all five frames. The implementation uses FeedTrack’s assets and Flutter controls. Grocery imagery, reference palettes, promotions, wish lists, recommendations, shipping charges, and reference navigation were outside the approved FeedTrack scope. Customer catalog search was absent in the audited implementation.

## FeedTrack Theme

| Token | Value From FeedTrack Web CSS | Mobile Usage |
| --- | --- | --- |
| Black Forest | `#004225` | Header and navigation background, amount emphasis |
| Dark Teal | `#004D40` | Titles, primary text, and outline actions |
| Platinum | `#F1EDE4` | Page and product surfaces, using the web Platinum alias |
| Sea Green | `#2E8B57` | Primary actions and success emphasis |

The web palette is authoritative for this phase. Its four values differ from the older mobile approximations. Existing semantic status colors, selected navigation accent, system typeface, and FeedTrack branding are retained.

## Shared Widgets

The shared theme controls page and card spacing, corner radius, inputs, visible button targets, and bottom navigation styling. Record cards share consistent border, depth, value styling, and wrapping status badges. Summary columns respond to text scaling. Dialogs use scrollable content and wrap actions when space is limited. Amount rows wrap while keeping currency legible.

## Customer

- A welcome and profile shortcut leads into the available products, followed by recent orders, service requests, and the existing quick actions.
- The full catalog builds visible rows lazily, organizes the same product groups, and uses one to three columns according to available width and text scale. Cards show approved feed imagery, classification, verified price options, stock information, and the existing product selection path.
- Product details separate imagery, price, stock, quantity and estimated subtotal. The original quantity controls and validation remain in use.
- Cart rows show product images and quantities. The estimated total and order action are separated from the cart items.
- Full order and history views build records on demand and retain ownership-scoped receipt access. Service requests and profile use the same form and surface styling.

## Cashier

Feed selection uses the shared product card, including the existing alternate unit action. Raw materials remain in their authorized selection flow. Sales lines show item details, selling unit, line total, labor when applicable, and wrapping quantity controls. The payment area gives total due and expected change distinct emphasis. Receipt previews group saved items and totals, and reports, order payments, delivery records and history keep their existing filters and actions.

## Production Staff

Overview cards stack at compact widths or larger text settings. Production entry groups batch details and material requirements, preserving the existing unit conversions, stock messages and submission logic. Inventory, order queue, delivery status, report summaries, and low-stock notifications share the established card and heading styles.

## Title Case and Navigation

Presentation strings were reviewed across dashboards, catalog groups, report headings, dialogs, receipt titles, and offline queue headings. Product names, dates, units, abbreviations such as PDF and MBRLC, and backend-provided values keep their original meaning. Descriptions, helper text, and validation messages use sentence case.

The Customer tabs remain Home, Products, Request, Orders, Profile. Cashier tabs remain Home, Sales, Orders, Reports, Profile. Production tabs remain Home, Production, Orders, Inventory, Reports, Profile. Existing back actions, role routes, authentication guards, and tab callbacks are retained.

## Files Modified

- Shared presentation in `lib/app/theme.dart`, `dashboard_page_chrome.dart`, `feedtrack_ui.dart`, and `feed_product_card.dart`.
- Customer dashboard, profile editor, order details, and customer order action views in `lib/screens/customer/` and `lib/screens/orders/`.
- Cashier dashboard and sale receipt preview in `lib/screens/cashier/`.
- Production dashboard and entry form in `lib/screens/production/`.
- Synchronization presentation in `lib/offline/offline_widgets.dart`.
- Reporting period display text in `lib/models/report_period.dart`.
- Layout and copy expectations in the relevant widget tests, including `test/phase7_product_card_test.dart`.
- Catalog refresh response fixture in `test/auth_api_test.dart`.

## Verification

The pre-change Flutter baseline passed 147 tests. Dependency resolution succeeded after the network-enabled retry. The first UI regression run identified two layout-sensitive expectations. The catalog check was updated to scroll through the lazy groups and still verify zero-stock ordering. The fractional-sale check verifies the same amount in both the displayed line total and payment total.

The catalog-refresh fixture now supplies a fresh response stream for each mocked HTTP request. The test checks the shared initial request, the separate reload, and the successful state after both. The test exercises the existing API client with its normal timeout settings.

- `flutter pub get` resolved dependencies.
- `flutter analyze --no-pub` found no issues.
- `flutter test --no-pub --concurrency 5 --reporter expanded` passed all 158 tests.

## Catalog Screenshots

The post-change Flutter renders use fixture products and the app’s own assets. The 320 px capture shows the compact single-column layout, and the 414 px capture shows two products side by side. The pre-change baseline consists of the source audit and the 147 passing tests. Pre-change screenshots and device captures were unavailable.

- [Customer catalog at 320 px](phase7-ui/catalog-320.png)
- [Customer catalog at 414 px](phase7-ui/catalog-414.png)

## Remaining Visual Checks

The code and fixture-based layout checks cover catalog text expansion, compact and standard phone widths, tablet width, and a landscape catalog layout. Real Android keyboard insets, system text settings, and physical scrolling performance still need verification.

## Phase 8 Readiness

Live role sign-in and physical Android acceptance belong to Phase 8. Widget tests use isolated fixtures and can verify UI wiring, accessible sizing, and rendered layouts without operational database changes.
