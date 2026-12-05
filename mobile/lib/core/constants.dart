/// App-wide constants: API base URL, storage keys, map settings.
class AppConstants {
  AppConstants._();

  /// Backend base URL.
  ///
  /// Override at run time without editing code:
  ///   flutter run --dart-define=API_BASE_URL=http://192.168.1.50:8000
  ///
  /// Defaults:
  ///   - Android emulator -> 10.0.2.2 (host machine loopback)
  ///   - iOS simulator / desktop / web -> localhost
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  /// Extra backend URLs tried automatically when the primary is unreachable.
  ///
  /// The PC's LAN IP is assigned by DHCP and can change between builds, which
  /// would otherwise brick every installed APK. Build with e.g.
  ///   --dart-define=API_FALLBACKS=http://192.168.0.102:8000
  /// (comma separated). The app probes /health on each and uses the first
  /// one that answers.
  static const String apiFallbackUrls = String.fromEnvironment(
    'API_FALLBACKS',
    defaultValue: '',
  );

  /// Primary first, then fallbacks, duplicates removed.
  static List<String> get apiBaseCandidates {
    final list = <String>[apiBaseUrl];
    for (final raw in apiFallbackUrls.split(',')) {
      final url = raw.trim();
      if (url.isNotEmpty && !list.contains(url)) list.add(url);
    }
    return list;
  }

  /// Base URL currently in use - updated by ApiClient once a reachable
  /// backend is found. Image URLs (fullUrl) follow it.
  static String activeBaseUrl = apiBaseUrl;

  /// Map tile layer.
  ///
  /// Esri World Street Map: a clean, light, Google-Maps-like basemap with
  /// clear roads and labels, free without an API key.
  /// (CartoDB began returning an "API KEY REQUIRED" placeholder tile, so it
  /// was dropped.) Attribution is required and shown on the map.
  static const String mapTileUrl =
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}';
  static const List<String> mapTileSubdomains = ['server'];
  static const String mapAttribution = '© OpenStreetMap · © Esri · HERE';

  /// Fallback plain OpenStreetMap tiles.
  static const String osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String osmUserAgent = 'com.waterwatch.app';

  /// Default map centre (Hyderabad - demo data region).
  static const double defaultLat = 17.3850;
  static const double defaultLng = 78.4867;
  static const double defaultZoom = 12.0;

  /// "Nearby" radius in metres.
  static const double nearbyRadiusM = 5000;

  // SharedPreferences keys
  static const String keyToken = 'auth_token';
  static const String keyUser = 'auth_user';

  /// Build an absolute URL for paths the API returns (e.g. /api/images/x.jpg).
  static String fullUrl(String path) {
    if (path.startsWith('http')) return path;
    return '$activeBaseUrl$path';
  }
}
