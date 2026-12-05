import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';
import '../../models/notification.dart';
import '../../services/notification_service.dart';
import '../../services/report_service.dart';
import '../../widgets/common.dart';
import '../../widgets/report_preview.dart';

/// In-app notification inbox: list, unread styling, mark read,
/// tap-through to the related report.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<AppNotification> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _items = await NotificationService(ApiClient.instance).list();
    } on ApiException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not load notifications.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markAllRead() async {
    try {
      await NotificationService(ApiClient.instance).markAllRead();
      if (mounted) {
        setState(() {
          _items = [
            for (final n in _items)
              AppNotification(
                id: n.id,
                title: n.title,
                body: n.body,
                ntype: n.ntype,
                reportId: n.reportId,
                isRead: true,
                createdAt: n.createdAt,
              ),
          ];
        });
        showAppSnack(context, 'All notifications marked as read');
      }
    } on ApiException catch (e) {
      if (mounted) showAppSnack(context, e.message, error: true);
    }
  }

  Future<void> _open(AppNotification n) async {
    // mark read locally + on server
    if (!n.isRead) {
      setState(() {
        final i = _items.indexOf(n);
        _items[i] = AppNotification(
          id: n.id,
          title: n.title,
          body: n.body,
          ntype: n.ntype,
          reportId: n.reportId,
          isRead: true,
          createdAt: n.createdAt,
        );
      });
      try {
        await NotificationService(ApiClient.instance).markRead(n.id);
      } catch (_) {
        // best-effort
      }
    }
    // open related report if any
    if (n.reportId != null && mounted) {
      try {
        final report =
            await ReportService(ApiClient.instance).byId(n.reportId!);
        if (mounted) await ReportPreviewSheet.show(context, report);
      } on ApiException catch (e) {
        if (e.statusCode == 404) {
          if (mounted) {
            showAppSnack(context, 'That report no longer exists', error: true);
          }
        }
      } catch (_) {
        // ignore - report may be deleted
      }
    }
  }

  IconData _iconFor(String type) {
    switch (type) {
      case 'SUBMITTED':
        return Icons.upload_file;
      case 'REVIEWED':
        return Icons.search;
      case 'STATUS_CHANGED':
        return Icons.sync;
      case 'RESOLVED':
        return Icons.check_circle;
      case 'NEARBY':
        return Icons.near_me;
      default:
        return Icons.info_outline;
    }
  }

  Color _colorFor(String type) {
    switch (type) {
      case 'SUBMITTED':
        return AppColors.primary;
      case 'REVIEWED':
        return AppColors.warning;
      case 'STATUS_CHANGED':
        return const Color(0xFF8E24AA);
      case 'RESOLVED':
        return AppColors.success;
      case 'NEARBY':
        return AppColors.accent;
      default:
        return AppColors.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final unread = _items.where((n) => !n.isRead).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (unread > 0)
            TextButton(
              onPressed: _markAllRead,
              child: const Text('Mark all read',
                  style: TextStyle(color: Colors.white)),
            ),
        ],
      ),
      body: _loading
          ? const FullLoader(message: 'Loading notifications…')
          : _error != null
              ? EmptyState(
                  icon: Icons.cloud_off,
                  title: 'Cannot load notifications',
                  subtitle: _error,
                  action: ElevatedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                )
              : _items.isEmpty
                  ? const EmptyState(
                      icon: Icons.notifications_none,
                      title: 'No notifications yet',
                      subtitle:
                          'You’ll be notified when your reports are reviewed, '
                          'status changes, or a new problem is reported nearby.',
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, i) {
                          final n = _items[i];
                          final color = _colorFor(n.ntype);
                          return Material(
                            color: n.isRead
                                ? AppColors.surface
                                : AppColors.primary.withValues(alpha: 0.05),
                            borderRadius: AppRadius.card,
                            child: InkWell(
                              borderRadius: AppRadius.card,
                              onTap: () => _open(n),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  borderRadius: AppRadius.card,
                                  border: Border.all(
                                    color: n.isRead
                                        ? AppColors.divider
                                        : AppColors.primary
                                            .withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.12),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(_iconFor(n.ntype),
                                          color: color, size: 20),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  n.title,
                                                  style: TextStyle(
                                                    fontSize: 14.5,
                                                    fontWeight: n.isRead
                                                        ? FontWeight.w600
                                                        : FontWeight.w700,
                                                    color:
                                                        AppColors.textPrimary,
                                                  ),
                                                ),
                                              ),
                                              if (!n.isRead)
                                                Container(
                                                  width: 9,
                                                  height: 9,
                                                  decoration:
                                                      const BoxDecoration(
                                                    color: AppColors.primary,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            n.body,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              color: AppColors.textSecondary,
                                              height: 1.4,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Row(
                                            children: [
                                              Text(n.timeLabel,
                                                  style: AppText.caption),
                                              if (n.reportId != null) ...[
                                                const SizedBox(width: 8),
                                                const Icon(
                                                    Icons.chevron_right,
                                                    size: 15,
                                                    color: AppColors
                                                        .textSecondary),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
