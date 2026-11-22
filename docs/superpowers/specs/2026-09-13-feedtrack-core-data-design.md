# FeedTrack Core Data Design

## Scope

This design covers the first Phase D slice: typed response parsing, loading-state conventions, and core API services/providers for feeds, orders, and dashboard summaries. It does not yet replace the hard-coded dashboard UI data; that happens in the role-specific phases.

## Backend Sources

Verified Laravel endpoints:

- `GET /api/feeds`
- `GET /api/feed-products`
- `GET /api/orders`
- `GET /api/dashboard/production-summary`
- `GET /api/dashboard/cashier-summary`

All authenticated endpoints rely on the centralized `ApiClient` token interceptor from the foundation/auth phase.

## Response Shape

Laravel API list endpoints return:

```json
{
  "success": true,
  "data": []
}
```

Flutter should parse this shape directly instead of guessing legacy React Native fallback formats when the Laravel route is verified. Parsing helpers may accept a bare list only for harmless testability and future compatibility, but services should call canonical endpoints only.

## Data State

Providers should expose a predictable state:

- `initial`
- `loading`
- `success`
- `empty`
- `error`

Screens should later render these states without making raw Dio calls.

## Models

`FeedProduct` maps Laravel `FeedProductController` output:

- `id`
- `feed_name`
- `category`
- `density`
- `description`
- `price`
- `unit`
- `stock_quantity`

`OrderSummary` maps `OrderApiController@index` output:

- `id`
- `order_number`
- `customer_name`
- `order_date`
- `order_status`
- `payment_status`
- `total_amount`
- `items_summary`

`DashboardSummary` maps production/cashier summary objects while keeping numeric values parsed as doubles/ints for display.

## Verification

Run:

- `dart format lib test`
- `flutter analyze`
- `flutter test`
