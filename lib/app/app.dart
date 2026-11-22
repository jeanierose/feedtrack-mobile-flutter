import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../screens/auth/login.dart';
import '../screens/auth/register.dart';
import '../screens/cashier/cashier_dashboard.dart';
import '../screens/customer/customer_dashboard.dart';
import '../screens/production/production_dashboard.dart';
import '../screens/splash/splash_screen.dart';
import 'routes.dart';
import 'theme.dart';

class FeedTrackApp extends StatelessWidget {
  const FeedTrackApp({super.key});

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final router = GoRouter(
      initialLocation: AppRoutes.splash,
      refreshListenable: authProvider,
      redirect: (context, state) {
        final location = state.uri.path;
        final user = authProvider.user;

        if (authProvider.isRestoring) {
          return null;
        }

        if (user == null) {
          if (AppRoutes.isProtected(location) || location == AppRoutes.splash) {
            return AppRoutes.login;
          }

          return null;
        }

        final dashboardRoute = AppRoutes.dashboardForRole(user.role);

        if (location == AppRoutes.splash ||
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
            return const CustomerDashboardUI();
          },
        ),
        GoRoute(
          path: AppRoutes.cashierDashboard,
          builder: (context, state) {
            return const CashierDashboardUI();
          },
        ),
        GoRoute(
          path: AppRoutes.productionDashboard,
          builder: (context, state) {
            return const ProductionDashboardScreen();
          },
        ),
      ],
    );

    return MaterialApp.router(
      title: 'FeedTrack',

      debugShowCheckedModeBanner: false,

      theme: AppTheme.lightTheme,

      routerConfig: router,
    );
  }
}
