import 'package:feedtrack_fluttermobile/models/auth_session.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/providers/auth_provider.dart';
import 'package:feedtrack_fluttermobile/repositories/auth_repository.dart';
import 'package:feedtrack_fluttermobile/screens/auth/register.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

class _RegisterRepository extends AuthRepository {
  static const confirmation =
      'Registration submitted successfully. Your account is pending Super Administrator approval.';
  int registrationCalls = 0;

  @override
  Future<String> registerCustomer({
    required String firstName,
    required String lastName,
    required String email,
    required String phone,
    required String address,
    required String password,
    required String passwordConfirmation,
  }) async {
    registrationCalls++;
    return confirmation;
  }

  @override
  Future<AuthSession> login(String email, String password) {
    throw UnimplementedError();
  }

  @override
  Future<User?> restoreSession() async => null;
}

Widget _registerApp(_RegisterRepository repository) {
  final router = GoRouter(
    initialLocation: '/register',
    routes: [
      GoRoute(
        path: '/register',
        builder: (_, _) => ChangeNotifierProvider(
          create: (_) => AuthProvider(authRepository: repository),
          child: const RegisterScreen(),
        ),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const Scaffold(body: Text('Login Page')),
      ),
    ],
  );

  return MaterialApp.router(routerConfig: router);
}

void main() {
  testWidgets('registration passwords can be revealed with eye toggles', (
    tester,
  ) async {
    final repository = _RegisterRepository();

    await tester.pumpWidget(_registerApp(repository));

    await tester.enterText(find.byType(TextField).at(5), 'Secret123!');
    await tester.enterText(find.byType(TextField).at(6), 'Secret123!');
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byType(TextField).at(5)).obscureText,
      isTrue,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(6)).obscureText,
      isTrue,
    );

    await tester.ensureVisible(find.byIcon(Icons.visibility_outlined).first);
    await tester.tap(find.byIcon(Icons.visibility_outlined).first);
    await tester.pump();
    await tester.ensureVisible(find.byIcon(Icons.visibility_outlined).last);
    await tester.tap(find.byIcon(Icons.visibility_outlined).last);
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byType(TextField).at(5)).obscureText,
      isFalse,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(6)).obscureText,
      isFalse,
    );
  });

  testWidgets('registration shows success and waits before opening login', (
    tester,
  ) async {
    final repository = _RegisterRepository();

    await tester.pumpWidget(_registerApp(repository));

    await tester.enterText(find.byType(TextField).at(0), 'Jane');
    await tester.enterText(find.byType(TextField).at(1), 'Customer');
    await tester.enterText(find.byType(TextField).at(2), 'jane@example.com');
    await tester.enterText(find.byType(TextField).at(3), '09171234567');
    await tester.enterText(find.byType(TextField).at(4), 'Customer Address');
    await tester.enterText(find.byType(TextField).at(5), 'Password123!');
    await tester.enterText(find.byType(TextField).at(6), 'Password123!');
    await tester.pump();

    final submitButton = find.widgetWithText(
      ElevatedButton,
      'Submit registration',
    );
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(repository.registrationCalls, 1);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Login Page'), findsNothing);
    expect(find.text('Registration Successful!'), findsOneWidget);
    expect(find.text(_RegisterRepository.confirmation), findsOneWidget);

    await tester.tap(find.text('Continue to Login'));
    await tester.pumpAndSettle();

    expect(find.text('Login Page'), findsOneWidget);
    expect(repository.registrationCalls, 1);
  });
}
