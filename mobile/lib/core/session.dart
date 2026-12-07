import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user.dart';
import 'api_client.dart';
import 'constants.dart';

/// Holds the logged-in user for the whole app (ChangeNotifier + Provider).
class SessionManager extends ChangeNotifier {
  SessionManager() {
    // The server rejected our saved JWT (expired, or its SECRET_KEY
    // changed since login). Wipe the local session so the app shell
    // bounces back to the welcome/login screen instead of showing
    // "Invalid token" on every screen.
    ApiClient.instance.onUnauthorized = _onUnauthorized;
  }

  User? _user;
  bool _restored = false;

  void _onUnauthorized() {
    if (_user == null) return; // already logged out (parallel 401s)
    _user = null;
    notifyListeners();
  }

  User? get user => _user;
  bool get isLoggedIn => _user != null;
  bool get isAdmin => _user?.role == 'admin';
  bool get isRestored => _restored;

  /// Load persisted session at app start (safe to call multiple times).
  Future<void> restore() async {
    if (_restored) return;
    await ApiClient.instance.loadToken();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(AppConstants.keyUser);
    if (raw != null && ApiClient.instance.token != null) {
      try {
        _user = User.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        _user = null;
      }
    }
    _restored = true;
    notifyListeners();
  }

  Future<void> setSession({required String token, required User user}) async {
    await ApiClient.instance.saveToken(token);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.keyUser, jsonEncode(user.toJson()));
    _user = user;
    notifyListeners();
  }

  Future<void> updateUser(User user) async {
    _user = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.keyUser, jsonEncode(user.toJson()));
    notifyListeners();
  }

  Future<void> logout() async {
    await ApiClient.instance.clearToken();
    _user = null;
    notifyListeners();
  }
}
