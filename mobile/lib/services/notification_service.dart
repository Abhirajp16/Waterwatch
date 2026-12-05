import '../core/api_client.dart';
import '../models/notification.dart';

/// Notification API calls (in-app push inbox).
class NotificationService {
  NotificationService(this._api);
  final ApiClient _api;

  Future<List<AppNotification>> list({bool unreadOnly = false}) async {
    final body = await _api.get(
      '/api/notifications',
      query: {if (unreadOnly) 'unread_only': true},
    );
    return (body as List)
        .map((e) => AppNotification.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<int> unreadCount() async {
    final body = await _api.get('/api/notifications/unread-count');
    return (body as Map)['unread'] as int? ?? 0;
  }

  Future<void> markRead(int id) async {
    await _api.post('/api/notifications/$id/read');
  }

  Future<void> markAllRead() async {
    await _api.post('/api/notifications/read-all');
  }
}
