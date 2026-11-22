import 'package:feedtrack_fluttermobile/app/app.dart';
import 'package:feedtrack_fluttermobile/models/auth_session.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/providers/auth_provider.dart';
import 'package:feedtrack_fluttermobile/repositories/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class FakeAuthRepository extends AuthRepository {
  @override
  Future<User?> restoreSession() async => null;

  @override
  Future<AuthSession> login(String email, String password) {
    throw UnimplementedError();
  }

  @override
  Future<void> logout() async {}
}

void main() {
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
}
