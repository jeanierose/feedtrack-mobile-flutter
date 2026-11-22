# FeedTrack Mobile Handoff

This document summarizes the current Flutter mobile app integration state against the Laravel FeedTrack API.

## Working Flows

### Authentication

- Customer registration posts to `POST /api/mobile/customers/register`.
- Login posts to `POST /api/mobile/auth/login`.
- Session restore reads `GET /api/mobile/auth/me`.
- Logout posts to `POST /api/mobile/auth/logout`.
- Invalid/expired Sanctum tokens are cleared through the centralized API client.
- Role routing sends users to the customer, cashier, or production dashboard.

### Customer

- Feed catalog loads from `GET /api/feeds`.
- Product detail and cart use the loaded feed product data.
- Checkout posts to `POST /api/orders`.
- My Orders loads from `GET /api/orders`.

### Production Staff

- Daily production summary loads from `GET /api/dashboard/production-summary`.
- Feed products load from `GET /api/feeds`.
- Production batch submit posts to `POST /api/production-batches`.
- Order queue loads from `GET /api/orders`.
- Delivery completion posts to `PATCH /api/orders/{id}/delivery-status`.
- Critical inventory alerts load from `GET /api/alerts/critical-inventory`.
- Production and inventory alert state refresh after a successful batch submit.

### Cashier

- Daily cashier summary loads from `GET /api/dashboard/cashier-summary`.
- Sale feed selection loads from `GET /api/feeds`.
- Walk-in sale completion posts to `POST /api/sales`.
- Cashier summary and critical inventory alerts refresh after a successful walk-in sale.
- The sale submit button disables while a sale request is in progress.

## Required Backend Endpoints

Unauthenticated:

- `GET /api/test`
- `GET /api/feed-products`
- `GET /api/feeds`
- `POST /api/mobile/auth/login`
- `POST /api/mobile/customers/register`

Authenticated with Sanctum:

- `GET /api/mobile/auth/me`
- `POST /api/mobile/auth/logout`
- `GET /api/orders`
- `GET /api/orders/{id}`
- `POST /api/orders`
- `PATCH /api/orders/{id}/delivery-status`
- `POST /api/orders/{id}/complete-sale`
- `GET /api/sales`
- `POST /api/sales`
- `POST /api/sale-items`
- `GET /api/inventory`
- `GET /api/alerts/critical-inventory`
- `GET /api/dashboard/production-summary`
- `GET /api/dashboard/cashier-summary`
- `POST /api/production-batches`

## API Base URL

The app reads `FEEDTRACK_API_BASE_URL` at compile time.

Local emulator/default:

```text
http://127.0.0.1:8000/api
```

Physical phone on LAN:

```bash
flutter run --dart-define=FEEDTRACK_API_BASE_URL=http://<LAN-IP>:8000/api
```

Deployed backend:

```bash
flutter run --dart-define=FEEDTRACK_API_BASE_URL=https://your-domain.example/api
```

## Verification

Run these before handoff or release:

```bash
dart format lib test
flutter analyze
flutter test
```

Current automated coverage includes:

- Laravel response envelope parsing.
- Feed, order, dashboard, inventory, and transaction request models.
- Auth splash/login routing baseline.
- Customer, production, and cashier provider-backed dashboard wiring.
- Transaction action provider state.
- Release-readiness checks for API configuration docs and obvious sample placeholders.

## Known Limitations

- Customer custom service requests are still local-only because there is no matching mobile API endpoint in the verified backend route list.
- Customer order history is not separated from active orders by a dedicated endpoint; the current app shows provider-loaded orders for My Orders and keeps Order History empty unless future data mapping is added.
- Production recent batch history still uses local in-session records after submit. The verified API supports `POST /api/production-batches` but does not expose a production-batch list endpoint.
- Cashier delivery cards remain a local placeholder view. Production order queue is API-backed, but the cashier delivery tab has not been replaced with backend-loaded orders yet.
- Order-linked sale completion exists in the service/provider layer through `POST /api/orders/{id}/complete-sale`, but the visible cashier flow currently focuses on walk-in sales.
- Reports, forecasting, PDF export, and raw-material delivery/material-receipt workflows are not implemented in the Flutter mobile app.

## Next Recommended Work

1. Add backend list endpoints for production batches and cashier-ready deliveries, then replace the remaining local-only lists.
2. Add a dedicated customer order detail screen using `GET /api/orders/{id}`.
3. Add order-linked cashier sale conversion UI using the existing `completeSale` service path.
4. Add integration smoke testing against a running Laravel API with seeded mobile accounts.
5. Add build flavor or CI documentation for staging and production API base URLs.
