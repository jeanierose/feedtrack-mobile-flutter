# FeedTrack Production Staff Home

## Implementation

| Area | Result |
| --- | --- |
| Full-width layout | A flat Platinum page fills the viewport and uses 16 px content padding on Home. The header and bottom navigation span the screen. The content scrolls independently of the bottom navigation. |
| Header | The Black Forest header contains the existing avatar, staff title, subtitle, and stock bell. The bold white Home title sits directly below the staff row. |
| Summary and shortcuts | Operations Summary shows equal-height Production and Deliveries KPI cards side by side. Laravel supplies the produced weight and completed deliveries. Loading, zero, unavailable, and retry states are visible. Solid green Production and Deliveries shortcuts sit directly below the KPI cards and open the existing Production and filtered Orders tabs. |
| Alerts | The section shows real stock, thresholds, and status, or a single empty panel. Alerts open the matching Inventory filter. Refresh and the notification bell use the existing inventory provider. |
| Navigation and icons | All six existing tabs remain available. The white bar has a top divider and green active states. The Production tab, heading, KPI, and shortcut use the flask icon. |
| Connectivity | Home announces settled connection changes through an overlay that clears after five seconds. Sync Now uses the existing synchronization manager and reports completed, empty, failed, or review-required outcomes from the actual queue. Sync Center remains accessible beside it. |
| Refresh and production workflow | Overlapping dashboard refresh requests run in order so a post-sync read follows any earlier reconnect read. The existing production submission flow handles direct confirmations, durable offline drafts, same-key reconciliation, and HTTP errors. |

The existing initial Production tab remains selected when staff sign in. The Home tab opens the redesigned page. The approved mockup image was unavailable in the workspace and attachment, so the design follows the supplied written specifications.

## Files changed

- [Production dashboard](../../lib/screens/production/production_dashboard.dart)
- [Sync banner and Sync Center](../../lib/offline/offline_widgets.dart)
- [Synchronization manager](../../lib/offline/offline_sync.dart)
- [Production Home regression tests](../../test/dashboard_wiring_test.dart)

## Verification

- Dart formatting completed. Flutter analysis found no issues, all 91 Flutter tests passed, and the Flutter release web build succeeded.
- Chrome ran at 360, 390, 415, and 430 px with Laravel and a disposable MySQL database. The KPI values matched the API. The browser checks measured the layout at all four widths.
- The [390 px screenshot](home-390.png) and [415 px screenshot](home-415.png) were visually inspected against the written layout. Both show the full-width shell, side-by-side KPIs, the two shortcuts beneath them, and the empty alert panel.
- Chrome verified the two shortcuts and access to Sync Center. Sync Now reported an empty queue online and a failed check during the simulated outage. Both connection notices disappeared after five seconds.
- A live online batch produced one HTTP 201 response and one inventory update. A live offline batch left authoritative inventory intact, survived a Chrome reload, and synchronized automatically after reconnecting. Raw material and finished stock changed exactly once for that batch.
