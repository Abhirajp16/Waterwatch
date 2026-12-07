import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waterwatch/core/api_client.dart';
import 'package:waterwatch/core/constants.dart';
import 'package:waterwatch/core/session.dart';
import 'package:waterwatch/models/user.dart';

/// Regression tests for the "Cannot reach the server / Invalid token" bug:
/// a saved JWT the backend no longer accepts (expired, or the server's
/// SECRET_KEY changed since login) used to be retried forever. It must
/// instead be dropped and the session wiped so the app returns to login.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ApiClient api;
  late String baseBefore;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = ApiClient.instance;
    baseBefore = AppConstants.activeBaseUrl;
  });

  tearDown(() {
    api.testClient = null;
    api.onUnauthorized = null;
    AppConstants.activeBaseUrl = baseBefore;
  });

  User buildUser() => const User(
        id: 7,
        fullName: 'Test Person',
        email: 'test@example.com',
        mobile: '+919876543210',
        role: 'user',
      );

  /// Mock backend: /health answers 200, everything else returns [status].
  MockClient server(int status, String detail) =>
      MockClient((request) async {
        if (request.url.path.endsWith('/health')) {
          return http.Response('{"status":"ok"}', 200);
        }
        return http.Response(
          jsonEncode({'detail': detail}),
          status,
          headers: {'content-type': 'application/json'},
        );
      });

  test('401 on an authenticated request drops the token and wipes the session',
      () async {
    String? seenAuth;
    api.testClient = MockClient((request) async {
      if (request.url.path.endsWith('/health')) {
        return http.Response('{"status":"ok"}', 200);
      }
      seenAuth = request.headers['Authorization'];
      return http.Response(
        jsonEncode({'detail': 'Invalid token'}),
        401,
        headers: {'content-type': 'application/json'},
      );
    });

    final session = SessionManager();
    await session.setSession(token: 'stale-token', user: buildUser());
    expect(session.isLoggedIn, isTrue);

    await expectLater(
      api.get('/api/reports/summary'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401)),
    );
    await pumpEventQueue();

    // The stale token actually went out, then was thrown away for good.
    expect(seenAuth, 'Bearer stale-token');
    expect(api.token, isNull, reason: 'rejected token must not be retried');
    expect(session.isLoggedIn, isFalse,
        reason: 'shell must bounce back to the login screen');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppConstants.keyToken), isNull);
    expect(prefs.getString(AppConstants.keyUser), isNull);
  });

  test('401 from a non-auth request (bad login) leaves the session alone',
      () async {
    api.testClient = server(401, 'Incorrect email or password');

    final session = SessionManager();
    await session.setSession(token: 'good-token', user: buildUser());

    await expectLater(
      api.post(
        '/api/auth/login',
        body: {'email': 'nobody@example.com', 'password': 'wrong'},
        auth: false,
      ),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401)),
    );
    await pumpEventQueue();

    expect(api.token, 'good-token');
    expect(session.isLoggedIn, isTrue);
  });

  test('the expired-session message is user friendly, not a raw detail',
      () async {
    api.testClient = server(401, 'Invalid token');
    final session = SessionManager();
    await session.setSession(token: 'stale-token', user: buildUser());

    await expectLater(
      api.get('/api/auth/me'),
      throwsA(isA<ApiException>().having(
        (e) => e.message,
        'message',
        'Your session has expired. Please log in again.',
      )),
    );
  });
}
