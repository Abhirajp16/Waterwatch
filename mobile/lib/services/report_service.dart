import '../core/api_client.dart';
import '../models/category.dart';
import '../models/notification.dart';
import '../models/report.dart';

/// Water problem report API calls.
class ReportService {
  ReportService(this._api);
  final ApiClient _api;

  Future<List<Category>> categories() async {
    final body = await _api.get('/api/categories', auth: false);
    return (body as List)
        .map((e) => Category.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Summary> summary({double? lat, double? lng}) async {
    final body = await _api.get(
      '/api/reports/stats/summary',
      query: {
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'radius_m': 5000,
      },
      auth: false,
    );
    return Summary.fromJson(body as Map<String, dynamic>);
  }

  Future<List<Report>> list({
    int? categoryId,
    String? status,
    String? q,
    double? lat,
    double? lng,
    double radiusM = 5000,
    bool verifiedOnly = false,
  }) async {
    final body = await _api.get(
      '/api/reports',
      query: {
        if (categoryId != null) 'category_id': categoryId,
        if (status != null && status.isNotEmpty) 'status': status,
        if (q != null && q.isNotEmpty) 'q': q,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'radius_m': radiusM,
        if (verifiedOnly) 'verified_only': true,
      },
      auth: false,
    );
    return (body as List)
        .map((e) => Report.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<Report>> mine({String? status}) async {
    final body = await _api.get(
      '/api/reports/mine',
      query: {if (status != null && status.isNotEmpty) 'status': status},
    );
    return (body as List)
        .map((e) => Report.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Report> byId(int id) async {
    final body = await _api.get('/api/reports/$id');
    return Report.fromJson(body as Map<String, dynamic>);
  }

  /// Submit a new problem. [imagePath] is a local file path (optional).
  Future<Report> create({
    required int categoryId,
    required String title,
    required String description,
    required double latitude,
    required double longitude,
    String? locationAddress,
    String? imagePath,
  }) async {
    final body = await _api.postMultipart(
      '/api/reports',
      fields: {
        'category_id': '$categoryId',
        'title': title.trim(),
        'description': description.trim(),
        'latitude': '$latitude',
        'longitude': '$longitude',
        if (locationAddress != null && locationAddress.isNotEmpty)
          'location_address': locationAddress,
      },
      filePath: imagePath,
    );
    return Report.fromJson(body as Map<String, dynamic>);
  }

  Future<Report> confirm(int reportId, {String? comment}) async {
    final body = await _api.post(
      '/api/reports/$reportId/confirm',
      body: {if (comment != null && comment.isNotEmpty) 'comment': comment},
    );
    return Report.fromJson(body as Map<String, dynamic>);
  }

  /// Reporter declares the work finished, attaching a proof photo.
  /// Moves the report to "Citizen Confirmed" for admin review (option B).
  Future<Report> complete(
    int reportId, {
    required String imagePath,
    String? comment,
  }) async {
    final body = await _api.postMultipart(
      '/api/reports/$reportId/complete',
      fields: {
        if (comment != null && comment.isNotEmpty) 'comment': comment,
      },
      filePath: imagePath,
    );
    return Report.fromJson(body as Map<String, dynamic>);
  }

  Future<Report> unconfirm(int reportId) async {
    final body = await _api.delete('/api/reports/$reportId/confirm');
    return Report.fromJson(body as Map<String, dynamic>);
  }

  Future<List<Confirmation>> confirmations(int reportId) async {
    final body = await _api.get('/api/reports/$reportId/confirmations');
    return (body as List)
        .map((e) => Confirmation.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Status timeline of a report (oldest first).
  Future<List<HistoryEntry>> history(int reportId) async {
    final body = await _api.get('/api/reports/$reportId/history');
    return (body as List)
        .map((e) => HistoryEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
