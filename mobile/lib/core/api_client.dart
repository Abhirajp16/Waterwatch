import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'constants.dart';

/// Thrown for any non-2xx API response; [message] is user-displayable.
class ApiException implements Exception {
  ApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

/// Thin REST wrapper around the FastAPI backend.
/// Handles JSON, auth header, token refresh-free JWT flow and errors.
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  String? _token;
  String? get token => _token;

  /// Called when the backend rejects the token we sent (401 on an
  /// authenticated request) - i.e. the saved session is no longer valid
  /// (expired, or the server's SECRET_KEY changed since login).
  /// SessionManager hooks this to wipe the session and return to login.
  void Function()? onUnauthorized;

  /// HTTP client used for every request. Tests swap in a MockClient
  /// (package:http/testing) to simulate server responses offline.
  http.Client _client = http.Client();

  @visibleForTesting
  set testClient(http.Client? client) {
    _client = client ?? http.Client();
  }

  // ------------------------------------------------------------ base URL
  bool _resolvedBase = false;

  /// Find a reachable backend: probe /health on the primary URL first, then
  /// on every fallback. The PC's LAN IP can change (DHCP), so a URL baked
  /// into the APK may go stale - probing keeps the app working without a
  /// reinstall. Result is cached for the app's lifetime; a connection
  /// failure invalidates it so the next request re-probes.
  Future<void> _ensureBase() async {
    if (_resolvedBase) return;
    for (final base in AppConstants.apiBaseCandidates) {
      try {
        final res = await _client
            .get(Uri.parse('$base/health'))
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          AppConstants.activeBaseUrl = base;
          _resolvedBase = true;
          return;
        }
      } catch (_) {
        // unreachable - try the next candidate
      }
    }
    // Nothing answered the probe (e.g. the service is asleep and cold
    // starting). Cache anyway so we don't pay the probe penalty on every
    // request - a failed real request invalidates and re-probes.
    AppConstants.activeBaseUrl = AppConstants.apiBaseCandidates.first;
    _resolvedBase = true;
  }

  void _invalidateBase() => _resolvedBase = false;

  // ---------------------------------------------------------------- auth
  Future<void> loadToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(AppConstants.keyToken);
  }

  Future<void> saveToken(String token) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.keyToken, token);
  }

  Future<void> clearToken() async {
    _token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.keyToken);
    await prefs.remove(AppConstants.keyUser);
  }

  Map<String, String> _headers({bool auth = true, bool json = true}) {
    final h = <String, String>{};
    if (json) h['Content-Type'] = 'application/json';
    if (auth && _token != null) h['Authorization'] = 'Bearer $_token';
    return h;
  }

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final base = AppConstants.activeBaseUrl;
    final p = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$base$p');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(
      queryParameters: {
        ...uri.queryParameters,
        ...query.map((k, v) => MapEntry(k, '$v')),
      },
    );
  }

  dynamic _decode(http.Response res) {
    if (res.body.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  String _messageOf(dynamic body, int status) {
    if (body is Map) {
      final d = body['detail'];
      if (d is String) return d;
      if (d is List && d.isNotEmpty) {
        // FastAPI validation errors: [{loc, msg, ...}]
        final msgs = d
            .where((e) => e is Map && e['msg'] != null)
            .map((e) => '${e['msg']}')
            .join('\n');
        if (msgs.isNotEmpty) return msgs;
      }
      if (d != null) return d.toString();
    }
    if (status == 0) {
      return 'Cannot reach ${AppConstants.activeBaseUrl} - check your connection and that the backend is running.';
    }
    return 'Request failed (HTTP $status)';
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query, bool auth = true}) async {
    await _ensureBase();
    try {
      final res = await _client
          .get(_uri(path, query), headers: _headers(auth: auth))
          .timeout(const Duration(seconds: 60));
      return _handle(res, auth: auth);
    } on TimeoutException {
      _invalidateBase();
      throw ApiException(
        0,
        'Request timed out - the first launch can take up to a minute while '
        'the server wakes up. Please try again.',
      );
    } on SocketException {
      _invalidateBase();
      throw ApiException(0, 'Cannot reach ${AppConstants.activeBaseUrl} - is the backend running?');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'Network error: ${e.message}');
    }
  }

  Future<dynamic> post(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    await _ensureBase();
    try {
      final res = await _client
          .post(
            _uri(path, query),
            headers: _headers(auth: auth),
            body: jsonEncode(body ?? {}),
          )
          .timeout(const Duration(seconds: 60));
      return _handle(res, auth: auth);
    } on TimeoutException {
      _invalidateBase();
      throw ApiException(
        0,
        'Request timed out - the first launch can take up to a minute while '
        'the server wakes up. Please try again.',
      );
    } on SocketException {
      _invalidateBase();
      throw ApiException(0, 'Cannot reach ${AppConstants.activeBaseUrl} - is the backend running?');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'Network error: ${e.message}');
    }
  }

  Future<dynamic> put(String path, {Object? body, bool auth = true}) async {
    await _ensureBase();
    try {
      final res = await _client
          .put(_uri(path), headers: _headers(auth: auth), body: jsonEncode(body ?? {}))
          .timeout(const Duration(seconds: 60));
      return _handle(res, auth: auth);
    } on TimeoutException {
      _invalidateBase();
      throw ApiException(
        0,
        'Request timed out - the first launch can take up to a minute while '
        'the server wakes up. Please try again.',
      );
    } on SocketException {
      _invalidateBase();
      throw ApiException(0, 'Cannot reach ${AppConstants.activeBaseUrl} - is the backend running?');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'Network error: ${e.message}');
    }
  }

  Future<dynamic> patch(String path, {Object? body, bool auth = true}) async {
    await _ensureBase();
    try {
      final res = await _client
          .patch(_uri(path), headers: _headers(auth: auth), body: jsonEncode(body ?? {}))
          .timeout(const Duration(seconds: 60));
      return _handle(res, auth: auth);
    } on TimeoutException {
      _invalidateBase();
      throw ApiException(
        0,
        'Request timed out - the first launch can take up to a minute while '
        'the server wakes up. Please try again.',
      );
    } on SocketException {
      _invalidateBase();
      throw ApiException(0, 'Cannot reach ${AppConstants.activeBaseUrl} - is the backend running?');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'Network error: ${e.message}');
    }
  }

  Future<dynamic> delete(String path, {Map<String, dynamic>? query, bool auth = true}) async {
    await _ensureBase();
    try {
      final res = await _client
          .delete(_uri(path, query), headers: _headers(auth: auth))
          .timeout(const Duration(seconds: 60));
      return _handle(res, auth: auth);
    } on TimeoutException {
      _invalidateBase();
      throw ApiException(
        0,
        'Request timed out - the first launch can take up to a minute while '
        'the server wakes up. Please try again.',
      );
    } on SocketException {
      _invalidateBase();
      throw ApiException(0, 'Cannot reach ${AppConstants.activeBaseUrl} - is the backend running?');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'Network error: ${e.message}');
    }
  }

  /// Multipart upload (report photo).
  Future<dynamic> postMultipart(
    String path, {
    required Map<String, String> fields,
    String? filePath,
    String fileField = 'image',
    bool auth = true,
  }) async {
    await _ensureBase();
    try {
      final req = http.MultipartRequest('POST', _uri(path));
      if (auth && _token != null) {
        req.headers['Authorization'] = 'Bearer $_token';
      }
      req.fields.addAll(fields);
      if (filePath != null) {
        // Declare the real MIME type - some servers/clients misread parts that
        // arrive without a Content-Type (they fall back to text/plain).
        final lower = filePath.toLowerCase();
        final mime = lower.endsWith('.png')
            ? 'image/png'
            : lower.endsWith('.webp')
                ? 'image/webp'
                : 'image/jpeg';
        req.files.add(await http.MultipartFile.fromPath(
          fileField,
          filePath,
          contentType: MediaType.parse(mime),
        ));
      }
      final streamed =
          await req.send().timeout(const Duration(seconds: 60));
      final res = await http.Response.fromStream(streamed);
      return _handle(res, auth: auth);
    } on TimeoutException {
      _invalidateBase();
      throw ApiException(0, 'Upload timed out. Please try again.');
    } on SocketException {
      _invalidateBase();
      throw ApiException(0, 'Cannot reach ${AppConstants.activeBaseUrl} - is the backend running?');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'Network error: ${e.message}');
    }
  }

  dynamic _handle(http.Response res, {bool auth = true}) {
    final body = _decode(res);
    if (res.statusCode >= 200 && res.statusCode < 300) return body;
    if (res.statusCode == 401 && auth && _token != null) {
      // The saved JWT was rejected (expired, or the server's SECRET_KEY
      // changed since we logged in). Drop it now so we never loop on a
      // dead token: the session is wiped and the app returns to the
      // welcome/login screen instead of showing "Invalid token" forever.
      unawaited(clearToken());
      onUnauthorized?.call();
      throw ApiException(401, 'Your session has expired. Please log in again.');
    }
    throw ApiException(res.statusCode, _messageOf(body, res.statusCode));
  }
}
