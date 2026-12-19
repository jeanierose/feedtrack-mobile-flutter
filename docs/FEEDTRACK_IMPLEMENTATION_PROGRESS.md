# FeedTrack Android integration progress

This tracker covers the December 19, 2026 integration continuation. See the [previous milestone history](PHASE_5H_OFFLINE_LIFECYCLE_IMPLEMENTATION.md).

| Phase | Status | Finding and implementation | Verification and next action |
| --- | --- | --- | --- |
| 1. Targeted inspection | Completed | Reviewed the current Flutter workspace and adjacent Laravel checkout. The working trees already contain conflict-review, effective-receipt, and controlled rollout changes. The host’s Wi-Fi address was `192.168.1.12`. | The physical-device checks depend on the phone being on the same network and reaching that host. |
| 2. API connectivity | Implemented — Awaiting Device Verification | `app_config.dart`, `api_client.dart`, `api_health_service.dart`, and the existing offline manager distinguish a failed API probe from a disconnected phone. Cache fallback retains scoped data, and the retry uses the existing connection check. Android already allows network access and development HTTP in debug and profile. | Open `/api/test` from the phone before signing in. |
| 3. Offline data readiness | Implemented — Awaiting Device Verification | `production_prefetch_service.dart`, `production_offline_provider.dart`, and `offline_runtime.dart` count saved formulation details and include authoritative inventory in the refresh result. An incomplete feed download can leave other verified formulations available. | Refresh Production Offline Data and check the real counts and allocation status. |
| 4. Create Production Batch | Implemented — Awaiting Device Verification | `create_production_batch_form.dart`, `offline_reads.dart`, `mobile_production_provider.dart`, and `mobile_production_lifecycle_service.dart` validate the selected formulation against its account-scoped catalog, options, and details. Online submission refreshes authoritative inventory. The locked journal allocation validates stock immediately before recording. | Select a formulation, test Reload Formulation, and prepare a batch using designated development stock. |
| 5. Production lifecycle | Implemented — Awaiting Device Verification | The existing `FEEDTRACK_PRODUCTION_LIFECYCLE` switch activates the supported lifecycle while protecting the legacy queue. The production history endpoint and Flutter history model display web-created batches with pending output, alongside separate owner-scoped mobile history. | Create, start, finish, enter results, and verify the central balances using designated development records. |
| 6. Offline production and synchronization | Implemented — Awaiting Device Verification | The existing journal, API receipts, effective review evidence, dependency checks, and inventory projection continue to govern delivery. Returning to a reachable API resumes the existing check, with conservative allocation for unresolved receipts. | Disconnect after a verified download, record a supported operation, reconnect, and check its authoritative receipt. |
| 7. Dashboard and Sync Center | Implemented — Awaiting Device Verification | The Production dashboard refreshes its feeds, history, inventory, alerts, and statistics after lifecycle confirmation or reconnection. Connection and download states distinguish network, API, and saved-data conditions. | Check dashboard values and Sync Center before and after synchronization. |
| 8. Direct Android verification | In Progress | The Android debug APK built successfully with the LAN API URL and lifecycle flag. `adb devices` detected no attached device. | Connect the phone with USB debugging, start the API, and sign in as Production Staff using the commands below. |

Laravel changes are in `app/Http/Controllers/Api/ProductionBatchApiController.php`. The history change uses the same route and leaves mobile-journaled batches in the owner-scoped lifecycle history.

In Flutter, the connectivity work covers `lib/config/app_config.dart`, `lib/api/api_client.dart`, `lib/services/api_health_service.dart`, and `lib/offline/offline_operation.dart`, `offline_reads.dart`, `offline_sync.dart`, `offline_runtime.dart`, and `offline_widgets.dart`. Production changes cover `lib/models/production_batch.dart`, `lib/services/production_batch_service.dart`, `lib/services/production_prefetch_service.dart`, `lib/services/mobile_production_lifecycle_service.dart`, `lib/providers/production_offline_provider.dart`, `lib/providers/mobile_production_provider.dart`, `lib/widgets/production_offline_status_card.dart`, and `lib/screens/production/create_production_batch_form.dart`, `production_dashboard.dart`, and `production_batch_history.dart`.

## PowerShell launch

Start Laravel in one terminal using the existing MySQL configuration.

```powershell
Set-Location 'C:\Users\ADMIN\OneDrive\Documents\feedtrack'
php -d opcache.enable_cli=1 -d max_execution_time=55 -S 192.168.1.12:8000 -t public public/index.php
```

Open `http://192.168.1.12:8000/api/test` in the phone browser. It should return `FeedTrack API connected`. Use the current Wi-Fi IPv4 address from `ipconfig` if DHCP has changed the address. Launch Flutter in a second terminal.

```powershell
Set-Location 'C:\Users\ADMIN\OneDrive\Documents\feedtrack_fluttermobile'
flutter devices
flutter run -d '<android-device-id>' --dart-define=FEEDTRACK_API_BASE_URL=http://192.168.1.12:8000/api --dart-define=FEEDTRACK_PRODUCTION_LIFECYCLE=true
```

After sign-in, check Production Offline Data in Sync Center. Use designated development records for production or inventory mutations. Physical-device verification is pending.

1. Sign in as approved Production Staff. Check that the dashboard loads real values.
2. Open Sync Center and refresh production data. Check the feed and formulation counts and inventory availability.
3. Select a feed and formulation, verify Reload Formulation, and create a development batch. Start it, record results, complete it, and check stock.
4. With verified production data saved, disconnect and record a supported operation. Check its pending state, reconnect, and verify the authoritative receipt and reconciled inventory.

Laravel’s route list includes the health, authentication, formulation, inventory snapshot, conflict-review, history, and sync endpoints. PHP syntax passed for the changed production history controller. The configured database reports all three existing conflict-review migrations as applied. This continuation adds no migration.

`dart analyze lib` completed with no issues. The Android debug build exited successfully and produced `build/app/outputs/flutter-apk/app-debug.apk`. Gradle reported a Kotlin daemon connection warning during the build and completed packaging.

A temporary listener accepted requests on the host Wi-Fi address. The first request hit PHP’s 30-second execution limit while Laravel was loading `bootstrap/cache/packages.php`. With the per-process flags in the launch command, the existing health route returned the expected JSON after 16.86 seconds. The warmed request took 5.28 seconds. Open `/api/test` from the phone before starting the Flutter check. The PHP flags apply only to that development-server process.
