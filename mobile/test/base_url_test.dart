import 'package:flutter_test/flutter_test.dart';
import 'package:waterwatch/core/constants.dart';

void main() {
  test('base candidates: primary first, fallbacks appended, no duplicates', () {
    final list = AppConstants.apiBaseCandidates;
    expect(list, isNotEmpty);
    expect(list.first, AppConstants.apiBaseUrl);
    expect(list.toSet().length, list.length, reason: 'duplicates removed');
    for (final url in list) {
      expect(url, startsWith('http'));
      expect(url, endsWith(':8000'));
    }
  });

  test('active base URL follows fullUrl for relative image paths', () {
    final before = AppConstants.activeBaseUrl;
    addTearDown(() => AppConstants.activeBaseUrl = before);
    AppConstants.activeBaseUrl = 'http://192.168.0.105:8000';
    expect(
      AppConstants.fullUrl('/api/images/x.jpg'),
      'http://192.168.0.105:8000/api/images/x.jpg',
    );
    // absolute URLs pass through untouched
    expect(
      AppConstants.fullUrl('http://other/img.png'),
      'http://other/img.png',
    );
  });
}
