import 'dart:async';

import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/app/routes.dart';
import 'package:feedtrack_fluttermobile/models/auth_session.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/providers/auth_provider.dart';
import 'package:feedtrack_fluttermobile/repositories/auth_repository.dart';
import 'package:feedtrack_fluttermobile/screens/auth/login.dart';
import 'package:feedtrack_fluttermobile/services/api_health_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

class FakeAuthRepository extends AuthRepository {
  FakeAuthRepository({this.loginHandler, this.healthResult});

  final Future<AuthSession> Function(String email, String password)?
  loginHandler;
  final ApiHealthResult? healthResult;
  int loginCalls = 0;

  @override
  Future<AuthSession> login(String email, String password) {
    loginCalls++;
    return loginHandler?.call(email, password) ??
        Future.value(AuthSession(token: 'token', user: _mobileUser()));
  }

  @override
  Future<User?> restoreSession() async => null;

  @override
  Future<void> logout() async {}

  @override
  Future<ApiHealthResult> checkServerConnection() async {
    return healthResult ??
        const ApiHealthResult.failed(
          'Cannot reach the FeedTrack API at http://127.0.0.1:8000/api.',
        );
  }
}

User _mobileUser({String role = User.roleCustomer}) {
  return User(
    id: 1,
    firstName: 'Test',
    lastName: 'Customer',
    email: 'test@example.com',
    role: role,
    status: User.statusApproved,
  );
}

Future<void> _pumpLogin(
  WidgetTester tester,
  FakeAuthRepository repository,
) async {
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => AuthProvider(authRepository: repository),
      child: const MaterialApp(home: LoginScreen()),
    ),
  );
}

Future<void> _enterCredentials(WidgetTester tester) async {
  await tester.enterText(
    find.widgetWithText(TextField, 'Email address'),
    'test@example.com',
  );
  await tester.enterText(find.widgetWithText(TextField, 'Password'), 'secret');
}

void main() {
  testWidgets('empty fields show persistent validation errors', (tester) async {
    await _pumpLogin(tester, FakeAuthRepository());

    await tester.tap(find.text('Sign in'));
    await tester.pump();

    expect(find.text('Email is required.'), findsOneWidget);
    expect(find.text('Password is required.'), findsOneWidget);
  });

  testWidgets('loading state appears while submitting', (tester) async {
    final completer = Completer<AuthSession>();
    await _pumpLogin(
      tester,
      FakeAuthRepository(loginHandler: (_, _) => completer.future),
    );
    await _enterCredentials(tester);

    await tester.tap(find.text('Sign in'));
    await tester.pump();

    expect(find.text('Signing in...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    completer.complete(AuthSession(token: 'token', user: _mobileUser()));
  });

  testWidgets('invalid credentials appear as a persistent error', (
    tester,
  ) async {
    await _pumpLogin(
      tester,
      FakeAuthRepository(
        loginHandler: (_, _) async {
          throw const ApiException('Invalid mobile credentials.');
        },
      ),
    );
    await _enterCredentials(tester);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid mobile credentials.'), findsOneWidget);
  });

  testWidgets('connection failure appears visibly from debug health check', (
    tester,
  ) async {
    await _pumpLogin(
      tester,
      FakeAuthRepository(
        healthResult: const ApiHealthResult.failed(
          'Cannot reach the FeedTrack API at http://127.0.0.1:8000/api.',
        ),
      ),
    );

    await tester.ensureVisible(find.text('Check server connection'));
    await tester.tap(find.text('Check server connection'));
    await tester.pumpAndSettle();

    expect(
      find.text('Cannot reach the FeedTrack API at http://127.0.0.1:8000/api.'),
      findsOneWidget,
    );
  });

  testWidgets('successful login triggers role-based navigation', (
    tester,
  ) async {
    final repository = FakeAuthRepository();
    final provider = AuthProvider(authRepository: repository);
    final router = GoRouter(
      initialLocation: AppRoutes.login,
      routes: [
        GoRoute(path: AppRoutes.login, builder: (_, _) => const LoginScreen()),
        GoRoute(
          path: AppRoutes.customerDashboard,
          builder: (_, _) => const Scaffold(body: Text('Customer dashboard')),
        ),
      ],
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await _enterCredentials(tester);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Customer dashboard'), findsOneWidget);
  });

  testWidgets('duplicate taps do not submit duplicate login requests', (
    tester,
  ) async {
    final completer = Completer<AuthSession>();
    final repository = FakeAuthRepository(
      loginHandler: (_, _) => completer.future,
    );
    await _pumpLogin(tester, repository);
    await _enterCredentials(tester);

    await tester.tap(find.text('Sign in'));
    await tester.pump();
    await tester.tap(find.text('Signing in...'));
    await tester.pump();

    expect(repository.loginCalls, 1);

    completer.complete(AuthSession(token: 'token', user: _mobileUser()));
  });
}
