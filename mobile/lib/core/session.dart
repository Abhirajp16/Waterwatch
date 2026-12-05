import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user.dart';
import 'api_client.dart';
import 'constants.dart';

/// Holds the logged-in user for the whole app (ChangeNotifier + Provider).
class SessionManager extends ChangeNotifier {
  User? _user;
  bool _restored = false;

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
