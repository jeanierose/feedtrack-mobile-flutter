import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/providers/auth_provider.dart';
import 'package:feedtrack_fluttermobile/repositories/auth_repository.dart';
import 'package:feedtrack_fluttermobile/screens/customer/customer_profile_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _customer = User(
  id: 10,
  firstName: 'Jane',
  lastName: 'Customer',
  email: 'jane@example.test',
  phone: '09123456789',
  address: 'Bansalan',
  role: User.roleCustomer,
  status: User.statusApproved,
);

class _ProfileRepository extends AuthRepository {
  int calls = 0;

  @override
  Future<User?> restoreSession() async => _customer;

  @override
  Future<User> updateCustomerProfile(Map<String, String> fields) async {
    calls++;
    if (calls == 1) {
      throw const ApiException(
        'The email has already been taken.',
        statusCode: 422,
        validationErrors: {
          'email': ['The email has already been taken.'],
        },
      );
    }
    return User(
      id: _customer.id,
      firstName: _customer.firstName,
      lastName: _customer.lastName,
      email: fields['email']!,
      role: User.roleCustomer,
      status: User.statusApproved,
    );
  }
}

void main() {
  testWidgets(
    'profile rejects invalid input and applies only the saved profile',
    (tester) async {
      final repository = _ProfileRepository();
      final auth = AuthProvider(authRepository: repository);
      addTearDown(auth.dispose);
      await auth.restoreSession();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => CustomerProfileEditor(
                    user: auth.user!,
                    save: auth.updateCustomerProfile,
                  ),
                ),
                child: const Text('Open editor'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open editor'));
      await tester.pumpAndSettle();
      final email = find.widgetWithText(TextFormField, 'Email');
      await tester.ensureVisible(email);
      await tester.enterText(email, 'not-an-email');
      await tester.tap(find.text('Save profile'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(repository.calls, 0);

      await tester.enterText(email, 'used@example.test');
      await tester.tap(find.text('Save profile'));
      await tester.pumpAndSettle();
      expect(find.text('The email has already been taken.'), findsWidgets);
      expect(auth.user?.email, _customer.email);

      await tester.enterText(email, 'new@example.test');
      await tester.tap(find.text('Save profile'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomerProfileEditor), findsNothing);
      expect(auth.user?.email, 'new@example.test');
      expect(auth.user?.status, User.statusApproved);
      expect(repository.calls, 2);
    },
  );
}
