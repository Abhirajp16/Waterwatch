import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';
import '../../models/category.dart';
import '../../models/report.dart';
import '../../services/report_service.dart';
import '../../widgets/common.dart';
import '../../widgets/report_card.dart';
import 'report_detail_screen.dart';

/// "My Reports" tab: summary strip, status filter chips and the user's own
/// reports with live counts.
class MyReportsScreen extends StatefulWidget {
  const MyReportsScreen({super.key, required this.onNavigate});

  /// Switches the shell to another bottom-nav tab (0..4).
  final ValueChanged<int> onNavigate;

  @override
  State<MyReportsScreen> createState() => _MyReportsScreenState();
}

class _MyReportsScreenState extends State<MyReportsScreen> {
  List<Report> _all = const [];
  bool _loading = true;
  String? _error;
  String _status = ''; // '' = all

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
      _all = await ReportService(ApiClient.instance).mine();
    } on ApiException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not load your reports. Is the backend running?';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(Report r) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportDetailScreen(reportId: r.id, initialReport: r),
      ),
    );
    // Status may have changed while the detail screen was open.
    if (!mounted) return;
    try {
      final fresh = await ReportService(ApiClient.instance).mine();
      if (mounted) {
        setState(() => _all = fresh);
      }
    } catch (_) {
      // keep the stale list rather than failing the refresh
    }
  }

  int _count(String status) =>
      _all.where((r) => r.status == status).length;

  List<Report> get _filtered => _status.isEmpty
      ? _all
      : _all.where((r) => r.status == _status).toList();

  int get _active => _all
      .where((r) =>
          r.status == ReportStatus.submitted ||
          r.status == ReportStatus.underReview ||
          r.status == ReportStatus.inProgress ||
          r.status == ReportStatus.citizenConfirmed)
      .length;

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    if (_loading) return const FullLoader(message: 'Loading your reports…');
    if (_error != null) {
      return EmptyState(
        icon: Icons.cloud_off,
        title: 'Cannot load your reports',
        subtitle: _error,
        action: ElevatedButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      );
    }

    if (_all.isEmpty) {
      return EmptyState(
        icon: Icons.assignment_outlined,
        title: 'You have not reported anything yet',
        subtitle:
            'Spot a water problem? Report it and track how the authority '
            'handles it - you get a unique ID and status updates.',
        action: ElevatedButton.icon(
          onPressed: () => widget.onNavigate(2),
          icon: const Icon(Icons.add_alert_outlined),
          label: const Text('Report a problem'),
        ),
      );
    }

    final shown = _filtered;

    return Column(
      children: [
        // ------------------------------------------------------ summary
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.card,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                _summaryCell(
                  value: '${_all.length}',
                  label: 'Total',
                  color: AppColors.primary,
                  icon: Icons.assignment_outlined,
                ),
                _divider(),
                _summaryCell(
                  value: '$_active',
                  label: 'In progress',
                  color: AppColors.warning,
                  icon: Icons.pending_actions_outlined,
                ),
                _divider(),
                _summaryCell(
                  value: '${_count(ReportStatus.resolved)}',
                  label: 'Resolved',
                  color: AppColors.success,
                  icon: Icons.check_circle_outline,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // --------------------------------------------------- status chips
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _chip('All', AppColors.primary, _all.length, _status.isEmpty,
                  () => setState(() => _status = '')),
              const SizedBox(width: 8),
              for (final s in ReportStatus.all) ...[
                _chip(
                  s,
                  ReportStatus.colorOf(s),
                  _count(s),
                  _status == s,
                  () => setState(() => _status = _status == s ? '' : s),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // -------------------------------------------------------- list
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: shown.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 60),
                      EmptyState(
                        icon: Icons.filter_alt_off_outlined,
                        title: 'No "$_status" reports',
                        subtitle: 'Try another status filter.',
                        action: TextButton(
                          onPressed: () => setState(() => _status = ''),
                          child: const Text('Show all'),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final r = shown[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: ReportCard(
                          report: r,
                          onTap: () => _open(r),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _divider() => Container(
        width: 1,
        height: 34,
        color: AppColors.divider,
        margin: const EdgeInsets.symmetric(horizontal: 4),
      );

  Widget _summaryCell({
    required String value,
    required String label,
    required Color color,
    required IconData icon,
  }) {
    return Expanded(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 7),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(label, style: AppText.caption),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(
    String label,
    Color color,
    int count,
    bool selected,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.chip,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? color : AppColors.surface,
          borderRadius: AppRadius.chip,
          border: Border.all(color: color, width: 1.2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : color,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white.withValues(alpha: 0.25)
                    : color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
