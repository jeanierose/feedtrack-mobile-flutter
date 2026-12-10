import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../providers/auth_provider.dart';
import '../providers/dashboard_provider.dart';
import '../providers/feed_provider.dart';
import '../providers/inventory_provider.dart';
import '../providers/production_batch_provider.dart';
import '../providers/sale_provider.dart';
import '../providers/order_provider.dart';
import '../providers/service_request_provider.dart';
import '../screens/auth/login.dart';
import '../screens/auth/register.dart';
import '../screens/cashier/cashier_dashboard.dart';
import '../screens/customer/customer_dashboard.dart';
import '../screens/production/production_dashboard.dart';
import '../screens/splash/splash_screen.dart';
import '../services/dashboard_service.dart';
import '../services/feed_service.dart';
import '../services/inventory_service.dart';
import '../services/order_service.dart';
import '../services/production_batch_service.dart';
import '../services/sale_service.dart';
import '../services/service_request_service.dart';
import 'routes.dart';
import 'theme.dart';

class FeedTrackApp extends StatefulWidget {
  const FeedTrackApp({super.key});

  @override
  State<FeedTrackApp> createState() => _FeedTrackAppState();
}

class _FeedTrackAppState extends State<FeedTrackApp> {
  late final GoRouter _router;
  late final ApiClient? _apiClient = context.read<ApiClient?>();

  @override
  void initState() {
    super.initState();
    final authProvider = context.read<AuthProvider>();
    _router = GoRouter(
      initialLocation: AppRoutes.splash,
      refreshListenable: authProvider,
      redirect: (context, state) {
        final location = state.uri.path;
        final user = authProvider.user;

        if (authProvider.isRestoring) {
          if (location == AppRoutes.splash) return null;
          return location == AppRoutes.register
              ? '${AppRoutes.splash}?from=register'
              : AppRoutes.splash;
        }

        if (user == null || !user.isMobileRole || !user.isApproved) {
          if (location == AppRoutes.splash &&
              state.uri.queryParameters['from'] == 'register') {
            return AppRoutes.register;
          }
          if (state.error != null ||
              AppRoutes.isProtected(location) ||
              location == AppRoutes.splash) {
            return AppRoutes.login;
          }

          return null;
        }

        final dashboardRoute = AppRoutes.dashboardForRole(user.role);

        if (state.error != null ||
            location == AppRoutes.splash ||
            location == AppRoutes.login ||
            location == AppRoutes.register) {
          return dashboardRoute;
        }

        if (AppRoutes.isProtected(location) && location != dashboardRoute) {
          return dashboardRoute;
        }

        return null;
      },

      routes: [
        GoRoute(
          path: AppRoutes.splash,
          builder: (context, state) {
            return const SplashScreen();
          },
        ),
        GoRoute(
          path: AppRoutes.login,
          builder: (context, state) {
            return const LoginScreen();
          },
        ),
        GoRoute(
          path: AppRoutes.register,
          builder: (context, state) {
            return const RegisterScreen();
          },
        ),
        GoRoute(
          path: AppRoutes.customerDashboard,
          builder: (context, state) {
            return MultiProvider(
              key: ValueKey(authProvider.user?.id),
              providers: [
                ChangeNotifierProvider(
                  create: (_) => FeedProvider(
                    feedService: FeedService(apiClient: _apiClient),
                    customerCatalog: true,
                  ),
                ),
                ChangeNotifierProvider(
                  create: (_) => OrderProvider(
                    orderService: OrderService(apiClient: _apiClient),
                  ),
                ),
                ChangeNotifierProvider(
                  create: (_) => ServiceRequestProvider(
                    service: ServiceRequestService(apiClient: _apiClient),
                  ),
                ),
              ],
              child: const CustomerDashboardUI(),
            );
          },
        ),
        GoRoute(
          path: AppRoutes.cashierDashboard,
          builder: (context, state) {
            return _accountScope(
              authProvider.user?.id,
              const CashierDashboardUI(),
            );
          },
        ),
        GoRoute(
          path: AppRoutes.productionDashboard,
          builder: (context, state) {
            return _accountScope(
              authProvider.user?.id,
              const ProductionDashboardScreen(),
            );
          },
        ),
      ],
    );
  }

  Widget _accountScope(int? id, Widget child) => MultiProvider(
    key: ValueKey(id),
    providers: [
      ChangeNotifierProvider(
        create: (_) =>
            FeedProvider(feedService: FeedService(apiClient: _apiClient)),
      ),
      ChangeNotifierProvider(
        create: (_) => InventoryProvider(
          inventoryService: InventoryService(apiClient: _apiClient),
        ),
      ),
      ChangeNotifierProvider(
        create: (_) =>
            OrderProvider(orderService: OrderService(apiClient: _apiClient)),
      ),
      ChangeNotifierProvider(
        create: (_) => DashboardProvider(
          dashboardService: DashboardService(apiClient: _apiClient),
        ),
      ),
      ChangeNotifierProvider(
        create: (_) => ProductionBatchProvider(
          productionBatchService: ProductionBatchService(apiClient: _apiClient),
        ),
      ),
      ChangeNotifierProvider(
        create: (_) =>
            SaleProvider(saleService: SaleService(apiClient: _apiClient)),
      ),
    ],
    child: child,
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'FeedTrack',

      debugShowCheckedModeBanner: false,

      theme: AppTheme.lightTheme,

      routerConfig: _router,
    );
  }
}
