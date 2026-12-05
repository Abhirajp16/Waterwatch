import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waterwatch/core/api_client.dart';
import 'package:waterwatch/core/session.dart';
import 'package:waterwatch/core/theme.dart';
import 'package:waterwatch/main.dart';
import 'package:waterwatch/models/user.dart';
import 'package:waterwatch/screens/auth/login_screen.dart';
import 'package:waterwatch/screens/auth/register_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SessionManager', () {
    test('setSession persists the user and logout clears it', () async {
      SharedPreferences.setMockInitialValues({});
      final session = SessionManager();

      await session.setSession(
        token: 'test-token',
        user: const User(
          id: 1,
          fullName: 'Test Person',
          email: 'test@example.com',
          mobile: '+919876543210',
          role: 'user',
        ),
      );
      expect(session.isLoggedIn, isTrue);
      expect(ApiClient.instance.token, 'test-token');

      await session.logout();
      expect(session.isLoggedIn, isFalse);
      expect(session.user, isNull);
      expect(ApiClient.instance.token, isNull);
    });
  });

  testWidgets('splash shows the brand, then routes to the welcome screen',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const WaterWatchApp());
    await tester.pump(const Duration(milliseconds: 400));

    // Brand is visible while the session restores.
    expect(find.text('WaterWatch'), findsWidgets);

    // Session restore (1.2 s) completes and the route transition runs.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Log In'), findsWidgets);
  });

  testWidgets('login form validates empty input', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const LoginScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ElevatedButton, 'Log In'));
    await tester.pump();

    expect(find.text('Email is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
  });

  testWidgets('register form validates empty input', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const RegisterScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final submit = find.widgetWithText(ElevatedButton, 'Create Account');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pump();

    expect(find.text('Full name is required'), findsOneWidget);
    expect(find.text('Email is required'), findsOneWidget);
    expect(find.text('Mobile number is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
  });
}
