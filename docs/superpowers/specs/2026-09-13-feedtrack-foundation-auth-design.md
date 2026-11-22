# FeedTrack Foundation Auth Design

## Scope

This design covers Phase B and Phase C only: app configuration, centralized API client behavior, secure token storage, authentication/session state, and role-based routing. Production, cashier, and customer data migration remain separate later phases.

## Sources Of Truth

- Flutter project: `C:\Users\ADMIN\OneDrive\Documents\feedtrack_fluttermobile`
- React Native reference: `C:\Users\ADMIN\OneDrive\Documents\feedtrack-mobile-app`
- Laravel backend: `C:\Users\ADMIN\OneDrive\Documents\feedtrack`
- Canonical Laravel routes come from `routes/api.php`.

## Architecture

Flutter keeps UI, navigation, client-side form validation, request orchestration, and secure token storage. Laravel remains responsible for authentication, account status, role authorization, production calculations, sales, orders, stock validation, and database transactions.

The app should route through a single authentication state owner. Screens call provider/repository methods; repositories call services; services call a centralized Dio client. Low-level API code clears invalid tokens and emits an auth-invalid signal, but it does not navigate directly.

## Authentication Flow

On launch, `FeedTrackApp` creates shared dependencies and exposes `AuthProvider`.

Splash calls `AuthProvider.restoreSession()`:

- No token: route to `/login`.
- Token exists: call `GET /api/mobile/auth/me`.
- Success with supported role and approved status: store user and route to that role dashboard.
- 401 or invalid/malformed user: clear secure storage and route to `/login`.
- Network error with a cached valid user is not yet supported in this slice; the app should fail closed to login until offline session policy is designed.

Login calls `POST /api/mobile/auth/login`, extracts `token` and `user`, saves the token securely, stores the user in memory, validates role/status, and routes by role.

Logout calls `POST /api/mobile/auth/logout` when possible, always clears local token/user, and routes to `/login`.

## Route Rules

Routes:

- `/`
- `/login`
- `/register`
- `/production`
- `/cashier`
- `/customer`

Role route targets:

- `production_staff` -> `/production`
- `cashier` -> `/cashier`
- `customer` -> `/customer`

Protected route behavior:

- Logged out user visiting protected routes redirects to `/login`.
- Authenticated user visiting `/login` or `/register` redirects to their dashboard.
- Authenticated user visiting another role dashboard redirects to their own dashboard.

## API Foundation

Create `AppConfig` for a single API base URL. Keep a compile-time override so development can use:

`flutter run --dart-define=FEEDTRACK_API_BASE_URL=http://<LAN-IP>:8000/api`

`ApiClient` owns Dio configuration:

- Base URL from `AppConfig`.
- JSON headers.
- 15-second timeouts.
- Request interceptor reads the secure token and attaches `Authorization: Bearer <token>`.
- Response/error handling normalizes Dio/Laravel errors into `ApiException`.
- 401 clears storage and notifies the auth layer through a callback.

## Models

`User` should map the Laravel mobile user response:

- `id`
- `first_name`
- `last_name`
- `business_name`
- `email`
- `role`
- `status`
- `phone`
- `address`

Malformed required fields should throw a parsing error rather than silently producing a misleading user with id `0`.

## Error Handling

Laravel validation errors have shape:

```json
{
  "message": "...",
  "errors": {
    "email": ["..."]
  }
}
```

The first field-level validation message should be exposed when available. Generic user-facing fallbacks should cover network failure, timeout, unauthenticated, forbidden, not found, validation, and server errors.

## Verification

Run when the local Dart/Flutter toolchain responds:

- `dart format .`
- `flutter analyze`
- `flutter test`

Current caveat: this environment previously hung on `flutter analyze`, `flutter test`, `dart format`, and `dart --version`. If that persists, report verification as blocked and include the exact commands attempted.
