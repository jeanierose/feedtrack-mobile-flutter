# FeedTrack Mobile Phase 2 Authentication And Access

## Authentication Architecture

The Flutter app uses `AuthProvider` (ChangeNotifier), `AuthRepository`, `AuthService`, Dio, `flutter_secure_storage`, and `go_router`. Laravel owns account state, roles, and authorization. The Flutter app uses the Laravel API and never connects directly to MySQL.

| Operation | Laravel route | Access and result |
| --- | --- | --- |
| Register | `POST /api/mobile/customers/register` | Public. Accepts `first_name`, `last_name`, `email`, `phone`, `address`, `password`, and `password_confirmation`. Returns 201 without a token. |
| Sign in | `POST /api/mobile/auth/login` | Public. Accepts only email and password from the app. For eligible accounts, returns a Sanctum token and the user profile including role and status. |
| Restore session | `GET /api/mobile/auth/me` | Requires the bearer token and current account eligibility. Returns the current user profile. |
| Sign out | `POST /api/mobile/auth/logout` | Requires the bearer token and current account eligibility. Revokes the current token when Laravel accepts the request. |
| Change customer status | `PATCH /customer-accounts/{user}/status` | Existing authenticated web action restricted to Super Administrators. Accepts `account_status`. |

Flutter routes Production Staff (`production_staff`) to `/production`, Cashier (`cashier`) to `/cashier`, and Customer (`customer`) to `/customer`. Staff still use existing provisioned accounts. Web-only roles cannot sign in through the mobile endpoint. Flutter guards protected routes and redirects cross-role navigation. Laravel independently enforces Sanctum authentication, live account status, endpoint roles, and ownership where required. Public endpoints such as the feed catalog are unaffected.

## Customer Registration And Approval

Flutter checks required fields and email syntax. Laravel validates the payload and rejects duplicate emails. Laravel assigns `customer` and `pending` regardless of extra role or status fields in the request. The app shows the following message and sends the customer back to sign-in when they continue.

> Registration submitted successfully. Your account is pending Super Administrator approval.

Mandatory email verification is intentionally deferred. Syntax validation does not establish ownership or deliverability. Registration neither sends a verification link, OTP, or code nor sets `email_verified_at`. Existing informational pending and approval notices are not verification steps. Web email-ownership features and verified-email password recovery were not changed.

In the existing web customer management module, a Super Administrator can approve, reject, or disable customer accounts. Pending, rejected, and inactive accounts cannot use protected APIs. An approved account can sign in even when its email is unverified. The existing controller keeps customer records and logs status changes. Administrators and other roles cannot call the approval action. No schema changes were required.

## Session And Failure Handling

- Bearer tokens are stored in the existing secure storage. Public registration and login requests do not attach a saved bearer token. Passwords are not saved to session storage or printed by this flow.
- At launch, the app rechecks the saved token with `/me`. A transport error retains the token for retry but cannot reopen a customer dashboard from a cached profile. The existing offline restoration path for previously approved staff is retained and cannot override a Laravel denial.
- A protected request returning 401 or a 403 with `code: account_ineligible` ends the matching current session and shows a sign-in or account-status message. A regular 403, such as missing endpoint permission, leaves a valid session intact. The interceptor ignores stale denials from a prior token.
- An already-open offline screen cannot detect a status change made on the server while disconnected. Laravel rejects protected requests after reconnection when the account is no longer eligible.
- Sign-out requests Laravel revocation when reachable, clears local authentication, and returns to sign-in. Offline sign-out clears local access but cannot revoke a token on the server until contacted. A secure-storage failure has separate feedback.

## Files Changed

| Checkout | Files | Change |
| --- | --- | --- |
| Flutter | `lib/api/api_client.dart`, `lib/services/auth_service.dart` | Anonymous authentication requests, live customer session restoration, matching-token cleanup, and account-denial handling. |
| Flutter | `lib/providers/auth_provider.dart`, `lib/screens/auth/login.dart` | Submission guards, successful sign-in and sign-out feedback, and safe error reporting. |
| Flutter | `lib/app/app.dart`, `lib/app/routes.dart` | Require an approved mobile role and fail closed for unknown roles. |
| Flutter | `test/auth_api_test.dart`, `test/registration_screen_test.dart`, `test/widget_test.dart` | Regression tests for session denial, registration confirmation, all three role routes, and logout. |
| Laravel | `app/Http/Controllers/MobileCustomerRegistrationController.php`, `app/Http/Middleware/EnsureApiAccountIsEligible.php` | Return the required confirmation and identify account-status denials without changing role denials. |
| Laravel | `tests/Feature/MobileAuthTest.php`, `tests/Feature/ApiAccountAuthorizationTest.php`, `tests/Feature/UserManagementTest.php` | Pin the registration and denial contracts, reject client-chosen privileges, and confirm approval is Super Administrator-only. |

## Verification

| Check | Result |
| --- | --- |
| `flutter pub get` | Passed. No dependency changes. |
| `flutter analyze` | Passed. No issues found. |
| `flutter test --reporter expanded` | 113 passed. Includes invalid-credential feedback, the signup dialog, role redirects, protected navigation, and session restoration. |
| `php artisan route:list --path=api --except-vendor` | Passed. Listed 29 API routes. |
| Targeted Laravel feature tests via `php vendor/bin/phpunit --do-not-cache-result` | 95 passed, 3 skipped, 639 assertions. Used isolated in-memory SQLite, not operational MySQL. Coverage includes registration, invalid and duplicate emails, approval/rejection/disable, mobile role login, authorization, token revocation and existing integration regressions. |
| Physical Android and live-account authentication | Not run. No Android device was detected and no live test credentials were used. |

## Physical Android Checklist

1. Use a test deployment and dedicated test accounts. For LAN testing, start Laravel with `php artisan serve --host=0.0.0.0 --port=8000`. Connect the phone to the same network. Check `adb devices -l` and run `flutter run -d DEVICE_ID --dart-define=FEEDTRACK_API_BASE_URL=http://YOUR_LAN_IPV4:8000/api` from the Flutter checkout.
2. For USB instead, start Laravel on port 8000, run `adb -s DEVICE_SERIAL reverse tcp:8000 tcp:8000`, and launch with `--dart-define=FEEDTRACK_API_BASE_URL=http://127.0.0.1:8000/api`.
3. Register a test customer and confirm the pending message. Try signing in before approval. From **Customer Accounts** on the web dashboard, verify an Administrator cannot change status, then approve as a Super Administrator. Sign in as the approved customer without verifying email and restart the app to check the restored session.
4. With the test customer signed in, disable or reject the account using the existing web controls. Attempt a protected action and confirm the app returns to sign-in. Cold-start while offline and confirm cached data does not reopen the customer dashboard.
5. Sign in with a Production Staff account and a Cashier account. Check each opens its own dashboard. Sign out from each role and press Android Back. Confirm the protected dashboard cannot be reopened. Also check invalid credentials and an unreachable test server.

Phase 3 can proceed against the verified automated contracts. Complete physical-device and deployment verification before marking Phase 2 release-ready.
