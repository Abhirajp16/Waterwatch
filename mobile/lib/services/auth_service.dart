import '../core/api_client.dart';
import '../models/user.dart';

/// Authentication API calls.
class AuthService {
  AuthService(this._api);
  final ApiClient _api;

  Future<User> register({
    required String fullName,
    required String email,
    required String mobile,
    required String password,
  }) async {
    final body = await _api.post(
      '/api/auth/register',
      body: {
        'full_name': fullName.trim(),
        'email': email.trim(),
        'mobile': mobile.trim(),
        'password': password,
      },
      auth: false,
    );
    await _api.saveToken(body['access_token'] as String);
    return User.fromJson(body['user'] as Map<String, dynamic>);
  }

  Future<User> login({required String email, required String password}) async {
    final body = await _api.post(
      '/api/auth/login',
      body: {'email': email.trim(), 'password': password},
      auth: false,
    );
    await _api.saveToken(body['access_token'] as String);
    return User.fromJson(body['user'] as Map<String, dynamic>);
  }

  /// Returns the demo reset code when SMTP is not configured (demo mode).
  Future<String?> forgotPassword(String email) async {
    final body = await _api.post(
      '/api/auth/forgot-password',
      body: {'email': email.trim()},
      auth: false,
    );
    return body['demo_code'] as String?;
  }

  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    await _api.post(
      '/api/auth/reset-password',
      body: {
        'email': email.trim(),
        'reset_code': code.trim(),
        'new_password': newPassword,
      },
      auth: false,
    );
  }

  Future<User> me() async {
    final body = await _api.get('/api/auth/me');
    return User.fromJson(body as Map<String, dynamic>);
  }

  Future<User> updateProfile(Map<String, dynamic> fields) async {
    final body = await _api.put('/api/auth/me', body: fields);
    return User.fromJson(body as Map<String, dynamic>);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _api.post(
      '/api/auth/change-password',
      body: {
        'current_password': currentPassword,
        'new_password': newPassword,
      },
    );
  }
}
