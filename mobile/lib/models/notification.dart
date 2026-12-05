class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.ntype,
    this.reportId,
    required this.isRead,
    required this.createdAt,
  });

  final int id;
  final String title;
  final String body;
  final String ntype; // SUBMITTED | REVIEWED | STATUS_CHANGED | RESOLVED | NEARBY | SYSTEM
  final int? reportId;
  final bool isRead;
  final String createdAt;

  String get timeLabel {
    try {
      final d = DateTime.parse(createdAt).toLocal();
      final diff = DateTime.now().difference(d);
      if (diff.inMinutes < 1) return 'just now';
      if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
      if (diff.inHours < 24) return '${diff.inHours}h ago';
      if (diff.inDays < 7) return '${diff.inDays}d ago';
      return '${d.day}/${d.month}/${d.year}';
    } catch (_) {
      return createdAt;
    }
  }

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id'] as int,
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        ntype: j['ntype'] as String? ?? 'SYSTEM',
        reportId: j['report_id'] as int?,
        isRead: j['is_read'] as bool? ?? false,
        createdAt: j['created_at'] as String? ?? '',
      );
}

/// Home-screen counters.
class Summary {
  const Summary({
    required this.totalReports,
    required this.pendingReports,
    required this.resolvedReports,
    required this.rejectedReports,
    required this.nearbyReports,
  });

  final int totalReports;
  final int pendingReports;
  final int resolvedReports;
  final int rejectedReports;
  final int nearbyReports;

  factory Summary.fromJson(Map<String, dynamic> j) => Summary(
        totalReports: j['total_reports'] as int? ?? 0,
        pendingReports: j['pending_reports'] as int? ?? 0,
        resolvedReports: j['resolved_reports'] as int? ?? 0,
        rejectedReports: j['rejected_reports'] as int? ?? 0,
        nearbyReports: j['nearby_reports'] as int? ?? 0,
      );
}
