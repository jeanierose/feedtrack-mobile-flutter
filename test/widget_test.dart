import 'dart:async';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/app/app.dart';
import 'package:feedtrack_fluttermobile/app/routes.dart';
import 'package:feedtrack_fluttermobile/models/auth_session.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/providers/auth_provider.dart';
import 'package:feedtrack_fluttermobile/repositories/auth_repository.dart';
import 'package:feedtrack_fluttermobile/screens/auth/login.dart';
import 'package:feedtrack_fluttermobile/screens/auth/register.dart';
import 'package:feedtrack_fluttermobile/screens/cashier/cashier_dashboard.dart';
import 'package:feedtrack_fluttermobile/screens/customer/customer_dashboard.dart';
import 'package:feedtrack_fluttermobile/screens/production/production_dashboard.dart';
import 'package:feedtrack_fluttermobile/screens/splash/splash_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

class FakeAuthRepository extends AuthRepository {
  FakeAuthRepository({this.restoredUser, this.loginUser});

  final Future<User?>? restoredUser;
  final User? loginUser;
  int logoutCalls = 0;

  @override
  Future<User?> restoreSession() => restoredUser ?? Future.value(null);

  @override
  Future<AuthSession> login(String email, String password) async {
    final user = loginUser;
    if (user == null) throw StateError('No test login configured.');
    return AuthSession(token: 'test-token', user: user);
  }

  @override
  Future<void> logout() async {
    logoutCalls++;
  }
}

void main() {
  final dashboards = {
    User.roleCustomer: CustomerDashboardUI,
    User.roleCashier: CashierDashboardUI,
    User.roleProductionStaff: ProductionDashboardScreen,
  };

  for (final entry in dashboards.entries) {
    testWidgets('${entry.key} can access only its own dashboard', (
      tester,
    ) async {
      final repository = FakeAuthRepository(
        loginUser: User(
          id: 1,
          firstName: 'Test',
          lastName: 'Account',
          email: 'account@example.test',
          role: entry.key,
          status: User.statusApproved,
        ),
      );
      final auth = AuthProvider(authRepository: repository);
      addTearDown(auth.dispose);
      final api = ApiClient();
      addTearDown(() => api.dio.close(force: true));
      api.dio.interceptors
        ..clear()
        ..add(
          InterceptorsWrapper(
            onRequest: (request, handler) => handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: {'data': <Object>[]},
              ),
            ),
          ),
        );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            Provider<ApiClient>.value(value: api),
          ],
          child: const FeedTrackApp(),
        ),
      );
      await tester.pumpAndSettle();

      final router = GoRouter.of(tester.element(find.byType(LoginScreen)));
      await auth.login('account@example.test', 'password');
      await tester.pumpAndSettle();
      expect(find.byType(entry.value), findsOneWidget);

      for (final other in dashboards.entries.where(
        (item) => item.key != entry.key,
      )) {
        router.go(AppRoutes.dashboardForRole(other.key));
        await tester.pumpAndSettle();
        expect(find.byType(other.value), findsNothing);
        expect(find.byType(entry.value), findsOneWidget);
      }

      await Future.wait([auth.logout(), auth.logout()]);
      await tester.pumpAndSettle();
      expect(repository.logoutCalls, 1);
      expect(find.text('Signed out successfully.'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      router.go(AppRoutes.dashboardForRole(entry.key));
      await tester.pumpAndSettle();
      expect(find.byType(entry.value), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  }

  testWidgets('registration startup link survives session restoration', (
    tester,
  ) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.defaultRouteNameTestValue = '/register';
    addTearDown(dispatcher.clearDefaultRouteNameTestValue);
    final restoredUser = Completer<User?>();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(
          authRepository: FakeAuthRepository(restoredUser: restoredUser.future),
        ),
        child: const FeedTrackApp(),
      ),
    );
    expect(find.byType(SplashScreen), findsOneWidget);
    restoredUser.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(RegisterScreen), findsOneWidget);
  });

  testWidgets('platform Back from registration returns to sign-in', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(authRepository: FakeAuthRepository()),
        child: const FeedTrackApp(),
      ),
    );
    await tester.pumpAndSettle();
    final createAccount = find.text('Create account');
    await tester.ensureVisible(createAccount);
    await tester.tap(createAccount);
    await tester.pumpAndSettle();
    expect(find.byType(RegisterScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('shows login screen after splash', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(authRepository: FakeAuthRepository()),
        child: const FeedTrackApp(),
      ),
    );

    expect(find.text('FeedTrack'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('Welcome!'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('protected startup links wait for session restoration', (
    tester,
  ) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.defaultRouteNameTestValue = '/customer';
    addTearDown(dispatcher.clearDefaultRouteNameTestValue);
    final restoredUser = Completer<User?>();

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(
          authRepository: FakeAuthRepository(restoredUser: restoredUser.future),
        ),
        child: const FeedTrackApp(),
      ),
    );
    await tester.pump();

    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.byType(CustomerDashboardUI), findsNothing);

    restoredUser.complete(null);
    await tester.pumpAndSettle();

    expect(find.text('Sign in'), findsOneWidget);
    expect(find.byType(CustomerDashboardUI), findsNothing);
  });
}
