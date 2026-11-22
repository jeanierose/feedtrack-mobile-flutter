# FeedTrack Core Data Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add typed core data parsing, services, and providers for FeedTrack feeds, orders, and dashboard summaries.

**Architecture:** Keep screens untouched except later integration phases. Add small models and services that use the existing centralized `ApiClient`, then providers that expose `LoadStatus` and retryable load methods.

**Tech Stack:** Flutter, Dart, Dio, Provider, Laravel Sanctum API.

**Spec:** `docs/superpowers/specs/2026-09-13-feedtrack-core-data-design.md`

## Global Constraints

- Use canonical Laravel endpoints from `C:\Users\ADMIN\OneDrive\Documents\feedtrack\routes\api.php`.
- Do not add fallback/mock production data in services.
- Do not mutate inventory/order/sales state in Flutter.
- Keep screen rewrites for later role-specific phases.
- Run `dart format lib test`, `flutter analyze`, and `flutter test`.

---

### Task 1: Core Response And Model Parsing

**Files:**
- Create: `lib/api/api_response.dart`
- Create: `lib/models/load_status.dart`
- Create: `lib/models/feed_product.dart`
- Create: `lib/models/order_summary.dart`
- Create: `lib/models/dashboard_summary.dart`
- Test: `test/core_data_parsing_test.dart`

**Interfaces:**
- Produces: `ApiResponse.readDataList`, `FeedProduct.fromJson`, `OrderSummary.fromJson`, `DashboardSummary.fromJson`, `LoadStatus`

- [ ] Add tests proving canonical `{success, data}` lists and Laravel model fields parse correctly.
- [ ] Run `flutter test test/core_data_parsing_test.dart` and expect missing-symbol failures.
- [ ] Implement parsing helpers and models.
- [ ] Run `flutter test test/core_data_parsing_test.dart` and expect pass.

### Task 2: Core Services

**Files:**
- Create: `lib/services/feed_service.dart`
- Create: `lib/services/order_service.dart`
- Create: `lib/services/dashboard_service.dart`

**Interfaces:**
- Consumes: `ApiClient`, `ApiResponse.readDataList`, model `fromJson`
- Produces: `FeedService.getFeeds()`, `OrderService.getOrders()`, `DashboardService.getProductionSummary()`, `DashboardService.getCashierSummary()`

- [ ] Implement `GET /feeds`.
- [ ] Implement `GET /orders`.
- [ ] Implement `GET /dashboard/production-summary`.
- [ ] Implement `GET /dashboard/cashier-summary`.
- [ ] Convert Dio failures to `ApiException`.

### Task 3: Core Providers

**Files:**
- Create: `lib/providers/feed_provider.dart`
- Create: `lib/providers/order_provider.dart`
- Create: `lib/providers/dashboard_provider.dart`

**Interfaces:**
- Consumes: core services
- Produces: providers with `status`, data list/summary, `error`, and `load...()` methods

- [ ] Implement `FeedProvider.loadFeeds()`.
- [ ] Implement `OrderProvider.loadOrders()`.
- [ ] Implement production and cashier methods on `DashboardProvider`.
- [ ] Set status to `empty` for empty results and `error` with a friendly message for failures.

### Task 4: Verification

**Files:**
- Modify only if verification exposes defects.

**Interfaces:**
- Consumes: local Flutter/Dart toolchain

- [ ] Run `dart format lib test`.
- [ ] Run `flutter analyze`.
- [ ] Run `flutter test`.

## Self-Review

- Spec coverage: response parsing, load states, feed/order/summary models, services, and providers are covered.
- Deferred intentionally: wiring these providers into production/cashier/customer screens.
- Placeholder scan: no unresolved placeholders.
- Type consistency: service/provider/model names match across tasks.
