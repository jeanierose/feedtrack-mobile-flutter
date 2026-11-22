# FeedTrack Foundation Auth Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Repair FeedTrack Flutter foundation, authentication, session restoration, logout, API client, and role-based routing against the verified Laravel API.

**Architecture:** Use `AuthProvider` as the app-level auth state owner, `AuthRepository/AuthService` for auth flows, `ApiClient` for all Dio traffic, and `go_router` redirects for route protection. Keep existing Flutter screens and dashboard UI; only wire auth/navigation foundation in this slice.

**Tech Stack:** Flutter, Dart, Provider, GoRouter, Dio, flutter_secure_storage, Laravel Sanctum API.

**Spec:** `docs/superpowers/specs/2026-09-13-feedtrack-foundation-auth-design.md`

## Global Constraints

- Do not rebuild the Flutter app from scratch.
- Do not move Laravel business logic into Flutter.
- Use `flutter_secure_storage` for auth tokens.
- Do not store tokens in `SharedPreferences`.
- Use canonical Laravel routes from `C:\Users\ADMIN\OneDrive\Documents\feedtrack\routes\api.php`.
- Mobile roles are exactly `production_staff`, `cashier`, and `customer`.
- Account status must be approved before protected access.
- Run `dart format .`, `flutter analyze`, and `flutter test` when the local Dart/Flutter toolchain responds.

---

### Task 1: Central API Configuration And Errors

**Files:**
- Create: `lib/config/app_config.dart`
- Create: `lib/api/api_exception.dart`
- Modify: `lib/api/api_client.dart`

**Interfaces:**
- Produces: `AppConfig.apiBaseUrl`, `ApiException`, `ApiClient({StorageService? storageService, VoidCallback? onUnauthorized})`
- Consumes: `StorageService.getToken()`, `StorageService.clearAll()`

- [ ] Add `AppConfig` with `String.fromEnvironment('FEEDTRACK_API_BASE_URL', defaultValue: 'http://127.0.0.1:8000/api')`.
- [ ] Add `ApiException` with `message`, nullable `statusCode`, and factory `fromDio(DioException error)`.
- [ ] Refactor `ApiClient` to use `AppConfig.apiBaseUrl`.
- [ ] Add request interceptor that reads `StorageService.getToken()` and attaches `Authorization` when present.
- [ ] Add error interceptor that clears storage and calls `onUnauthorized` on HTTP 401, then rejects `ApiException.fromDio(error)`.
- [ ] Keep `Accept: application/json` and `Content-Type: application/json` headers.
- [ ] Run `dart format lib/config/app_config.dart lib/api/api_exception.dart lib/api/api_client.dart`.

### Task 2: Robust User And Auth Results

**Files:**
- Modify: `lib/models/user.dart`
- Create: `lib/models/auth_session.dart`

**Interfaces:**
- Produces: `User.fromJson(Map<String, dynamic>)`, `User.isApproved`, `User.isMobileRole`, `AuthSession(token, user)`
- Consumes: Laravel user fields `id`, `first_name`, `last_name`, `business_name`, `email`, `role`, `status`, `phone`, `address`

- [ ] Expand `User` fields to include first name, last name, business name, phone, and address.
- [ ] Make `name` a getter derived from first/last name, business name, or email.
- [ ] Throw `FormatException` when `id`, `email`, or `role` is malformed.
- [ ] Add role helpers for `production_staff`, `cashier`, and `customer`.
- [ ] Add status helper requiring `status == 'approved'`.
- [ ] Add `AuthSession` with `token` and `User user`.
- [ ] Run `dart format lib/models/user.dart lib/models/auth_session.dart`.

### Task 3: Auth Service And Repository

**Files:**
- Modify: `lib/services/auth_service.dart`
- Modify: `lib/repositories/auth_repository.dart`
- Modify: `lib/services/storage_service.dart`

**Interfaces:**
- Produces: `AuthRepository.login(email, password) -> Future<AuthSession>`, `restoreSession() -> Future<User?>`, `registerCustomer(...)`, `logout()`
- Consumes: `POST /mobile/auth/login`, `GET /mobile/auth/me`, `POST /mobile/auth/logout`, `POST /mobile/customers/register`

- [ ] Make `StorageService.clearAll()` the single auth cleanup method.
- [ ] Make `AuthService.login` return `AuthSession`, not a loosely typed map.
- [ ] Parse Laravel response `{ token, user }`.
- [ ] Reject unsupported roles with a clear message.
- [ ] Reject non-approved users with a clear message and clear token.
- [ ] Make `AuthService.getCurrentUser` use the centralized `ApiClient`; remove manual `Options(headers: Authorization...)`.
- [ ] Make `AuthService.logout` use centralized authorization and clear local storage in `finally`.
- [ ] Make `AuthRepository` expose typed methods and remove loose `Map<String, dynamic>` auth flow.
- [ ] Run `dart format lib/services/auth_service.dart lib/repositories/auth_repository.dart lib/services/storage_service.dart`.

### Task 4: App-Level Auth Provider

**Files:**
- Modify: `lib/providers/auth_provider.dart`
- Modify: `lib/main.dart`
- Modify: `lib/app/app.dart`

**Interfaces:**
- Produces: `AuthProvider.restoreSession()`, `login()`, `registerCustomer()`, `logout()`, `handleUnauthorized()`, `isRestoring`
- Consumes: `AuthRepository`

- [ ] Convert `AuthProvider` to own `AuthRepository`.
- [ ] Track `User? user`, `bool isRestoring`, `bool isSubmitting`, and `String? error`.
- [ ] Add `login(email, password)` that updates user state without navigating.
- [ ] Add `restoreSession()` that always resolves and clears invalid sessions.
- [ ] Add `handleUnauthorized()` that clears user state and notifies listeners.
- [ ] Wrap `FeedTrackApp` in `ChangeNotifierProvider<AuthProvider>` in `main.dart`.
- [ ] Pass the provider's unauthorized callback into `ApiClient` through repository construction.
- [ ] Run `dart format lib/providers/auth_provider.dart lib/main.dart lib/app/app.dart`.

### Task 5: GoRouter Auth Redirects

**Files:**
- Modify: `lib/app/routes.dart`
- Modify: `lib/app/app.dart`
- Modify: `lib/screens/splash/splash_screen.dart`

**Interfaces:**
- Produces: `AppRoutes.dashboardForRole(String role)`, `AppRoutes.isProtected(String location)`
- Consumes: `AuthProvider.user`, `AuthProvider.isRestoring`

- [ ] Add route helper `dashboardForRole`.
- [ ] Move splash session restore to `SplashScreen`, then let router redirect.
- [ ] Configure `GoRouter.refreshListenable` with `AuthProvider`.
- [ ] Redirect unauthenticated users from protected routes to `/login`.
- [ ] Redirect authenticated users from `/login` and `/register` to their dashboard.
- [ ] Redirect authenticated users away from the wrong role dashboard to their own dashboard.
- [ ] Avoid redirecting while `AuthProvider.isRestoring` is true.
- [ ] Run `dart format lib/app/routes.dart lib/app/app.dart lib/screens/splash/splash_screen.dart`.

### Task 6: Login, Register, And Logout UI Wiring

**Files:**
- Modify: `lib/screens/auth/login.dart`
- Modify: `lib/screens/auth/register.dart`
- Modify: `lib/screens/customer/customer_dashboard.dart`
- Modify: `lib/screens/cashier/cashier_dashboard.dart`
- Modify: `lib/screens/production/production_dashboard.dart`

**Interfaces:**
- Consumes: `context.read<AuthProvider>().login`, `registerCustomer`, `logout`, `user`

- [ ] Remove direct `AuthRepository` construction from login/register screens.
- [ ] Use `AuthProvider.login`; let router redirect after user state changes.
- [ ] Use `AuthProvider.registerCustomer` and return to login after success.
- [ ] Show provider error messages in `SnackBar`.
- [ ] Replace dashboard placeholder names with `AuthProvider.user.name`.
- [ ] Wire all dashboard sign-out buttons to `AuthProvider.logout`; router must return to `/login`.
- [ ] Run `dart format lib/screens/auth/login.dart lib/screens/auth/register.dart lib/screens/customer/customer_dashboard.dart lib/screens/cashier/cashier_dashboard.dart lib/screens/production/production_dashboard.dart`.

### Task 7: Verification

**Files:**
- Modify only if verification exposes defects.

**Interfaces:**
- Consumes: local Flutter/Dart toolchain

- [ ] Run `dart --version`.
- [ ] Run `dart format .`.
- [ ] Run `flutter analyze`.
- [ ] Run `flutter test`.
- [ ] If any command hangs silently for more than 90 seconds, interrupt it and record it as toolchain-blocked.
- [ ] If analyzer/test output returns code-level failures, fix those failures before reporting completion.

## Self-Review

- Spec coverage: Foundation config, API client, typed errors, user model, session restoration, auth provider, role routing, logout, and UI auth wiring are covered.
- Deferred intentionally: production/cashier/customer real data migration, feed/order/sale models, endpoint rendering, physical-device Laravel verification.
- Placeholder scan: No task uses an unresolved placeholder as implementation guidance.
- Type consistency: Plan uses `AuthSession`, `User`, `AuthProvider`, `AuthRepository`, `AuthService`, `ApiClient`, and `AppRoutes` consistently.
