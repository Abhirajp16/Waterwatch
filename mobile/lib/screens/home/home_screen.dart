import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../models/notification.dart';
import '../../models/report.dart';
import '../../services/notification_service.dart';
import '../../services/report_service.dart';
import '../../widgets/common.dart';
import '../../widgets/report_card.dart';
import '../../widgets/report_preview.dart';
import '../notifications/notifications_screen.dart';
import 'problem_feed_screen.dart';

/// Home tab: welcome header, stats, quick actions, recent reports.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onNavigate});

  /// Switches the shell to another bottom-nav tab (0..4).
  final ValueChanged<int> onNavigate;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Summary? _summary;
  List<Report> _recent = [];
  int _unread = 0;
  String? _error;
  int? _errorStatus;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _errorStatus = null;
    });
    final reports = ReportService(ApiClient.instance);
    final notifs = NotificationService(ApiClient.instance);
    try {
      final res = await Future.wait<dynamic>([
        reports.summary(),
        reports.list(),
        notifs.unreadCount(),
      ]);
      _summary = res[0] as Summary;
      _recent = (res[1] as List<Report>).take(4).toList();
      _unread = res[2] as int;
    } on ApiException catch (e) {
      _error = e.message;
      _errorStatus = e.statusCode;
    } catch (_) {
      _error = 'Could not load the dashboard. Is the backend running?';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()),
    );
    if (!mounted) return;
    try {
      _unread = await NotificationService(ApiClient.instance).unreadCount();
    } catch (_) {
      // badge refresh is best-effort
    }
    if (mounted) setState(() {});
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionManager>();
    final firstName = session.user?.fullName.split(' ').first ?? 'there';

    if (_loading) {
      return const FullLoader(message: 'Loading your dashboard…');
    }
    if (_error != null) {
      // 401 is not a connectivity problem - the session is gone and the
      // shell is about to bounce us back to the login screen.
      final expired = _errorStatus == 401;
      return EmptyState(
        icon: expired ? Icons.lock_outline : Icons.cloud_off,
        title: expired ? 'Session expired' : 'Cannot reach the server',
        subtitle: _error,
        action: ElevatedButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      );
    }

    final s = _summary;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ------------------------------------------------ welcome card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.primaryLight],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: AppRadius.card,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$_greeting, $firstName 👋',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Let’s keep your community’s water safe today.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                // notification bell with unread badge
                InkWell(
                  onTap: _openNotifications,
                  borderRadius: BorderRadius.circular(24),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(Icons.notifications_none,
                            color: Colors.white, size: 26),
                        if (_unread > 0)
                          Positioned(
                            right: -4,
                            top: -4,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Color(0xFFE53935),
                                shape: BoxShape.circle,
                              ),
                              constraints: const BoxConstraints(
                                  minWidth: 18, minHeight: 18),
                              child: Text(
                                _unread > 9 ? '9+' : '$_unread',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // ------------------------------------------------ stats grid
          if (s != null)
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.35,
              children: [
                StatCard(
                  label: 'Total reports',
                  value: '${s.totalReports}',
                  icon: Icons.assignment_outlined,
                  color: AppColors.primary,
                ),
                StatCard(
                  label: 'Pending',
                  value: '${s.pendingReports}',
                  icon: Icons.pending_actions_outlined,
                  color: AppColors.warning,
                ),
                StatCard(
                  label: 'Resolved',
                  value: '${s.resolvedReports}',
                  icon: Icons.check_circle_outline,
                  color: AppColors.success,
                ),
                StatCard(
                  label: 'Nearby (5 km)',
                  value: '${s.nearbyReports}',
                  icon: Icons.near_me_outlined,
                  color: AppColors.accent,
                ),
              ],
            ),
          const SizedBox(height: 20),

          // ------------------------------------------------ quick actions
          const Text('Quick actions', style: AppText.subtitle),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.55,
            children: [
              _ActionCard(
                icon: Icons.add_alert_outlined,
                label: 'Report a Water Problem',
                color: const Color(0xFFE53935),
                onTap: () => widget.onNavigate(2),
              ),
              _ActionCard(
                icon: Icons.view_list_outlined,
                label: 'View Water Problems',
                color: AppColors.primary,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const ProblemFeedScreen()),
                ),
              ),
              _ActionCard(
                icon: Icons.map_outlined,
                label: 'Interactive Map',
                color: const Color(0xFF00ACC1),
                onTap: () => widget.onNavigate(1),
              ),
              _ActionCard(
                icon: Icons.list_alt,
                label: 'My Reports',
                color: const Color(0xFF8E24AA),
                onTap: () => widget.onNavigate(3),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ------------------------------------------------ recent reports
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Recent reports', style: AppText.subtitle),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const ProblemFeedScreen()),
                ),
                child: const Text('See all'),
              ),
            ],
          ),
          if (_recent.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text('No reports yet - be the first to report!',
                    style: AppText.caption),
              ),
            )
          else
            ..._recent.map(
              (r) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ReportCard(
                  report: r,
                  onTap: () => ReportPreviewSheet.show(context, r),
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: AppRadius.card,
      elevation: 2,
      shadowColor: color.withValues(alpha: 0.2),
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.card,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 26),
              ),
              const SizedBox(height: 10),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
