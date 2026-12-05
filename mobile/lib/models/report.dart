import 'category.dart';

class ReportImage {
  const ReportImage({required this.id, required this.url});

  final int id;
  final String url; // /api/images/<key>.jpg (absolute via AppConstants.fullUrl)

  factory ReportImage.fromJson(Map<String, dynamic> j) => ReportImage(
        id: j['id'] as int? ?? 0,
        url: j['url'] as String? ?? '',
      );
}

class Confirmation {
  const Confirmation({
    required this.id,
    required this.userId,
    required this.userName,
    this.comment,
    required this.createdAt,
  });

  final int id;
  final int userId;
  final String userName;
  final String? comment;
  final String createdAt;

  factory Confirmation.fromJson(Map<String, dynamic> j) => Confirmation(
        id: j['id'] as int? ?? 0,
        userId: j['user_id'] as int? ?? 0,
        userName: j['user_name'] as String? ?? '',
        comment: j['comment'] as String?,
        createdAt: j['created_at'] as String? ?? '',
      );
}

/// One row of a report's status timeline (GET /api/reports/{id}/history).
class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.oldStatus,
    required this.newStatus,
    this.note,
    this.actorUserId,
    required this.createdAt,
  });

  final int id;
  final String oldStatus;
  final String newStatus;
  final String? note;
  final int? actorUserId;
  final String createdAt;

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        id: j['id'] as int? ?? 0,
        oldStatus: j['old_status'] as String? ?? '',
        newStatus: j['new_status'] as String? ?? '',
        note: j['note'] as String?,
        actorUserId: j['actor_user_id'] as int?,
        createdAt: j['created_at'] as String? ?? '',
      );
}

class Report {
  const Report({
    required this.id,
    required this.reportCode,
    required this.userId,
    required this.authorName,
    required this.categoryId,
    required this.categoryName,
    required this.categoryCode,
    required this.categoryColor,
    this.categoryIcon,
    required this.title,
    required this.description,
    required this.latitude,
    required this.longitude,
    this.locationAddress,
    required this.status,
    required this.isVerified,
    required this.isDuplicate,
    this.departmentId,
    this.departmentName,
    this.resolutionNotes,
    this.resolvedAt,
    required this.confirmationsCount,
    required this.images,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String reportCode;
  final int userId;
  final String authorName;
  final int categoryId;
  final String categoryName;
  final String categoryCode;
  final String categoryColor;
  final String? categoryIcon;
  final String title;
  final String description;
  final double latitude;
  final double longitude;
  final String? locationAddress;
  final String status;
  final bool isVerified;
  final bool isDuplicate;
  final int? departmentId;
  final String? departmentName;
  final String? resolutionNotes;
  final String? resolvedAt;
  final int confirmationsCount;
  final List<ReportImage> images;
  final String createdAt;
  final String updatedAt;

  String get dateLabel {
    try {
      final d = DateTime.parse(createdAt).toLocal();
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      final hh = d.hour.toString().padLeft(2, '0');
      final mm = d.minute.toString().padLeft(2, '0');
      return '${d.day} ${months[d.month - 1]} ${d.year} · $hh:$mm';
    } catch (_) {
      return createdAt;
    }
  }

  factory Report.fromJson(Map<String, dynamic> j) => Report(
        id: j['id'] as int,
        reportCode: j['report_code'] as String? ?? '',
        userId: j['user_id'] as int? ?? 0,
        authorName: j['author_name'] as String? ?? '',
        categoryId: j['category_id'] as int? ?? 0,
        categoryName: j['category_name'] as String? ?? '',
        categoryCode: j['category_code'] as String? ?? '',
        categoryColor: j['category_color'] as String? ?? '#1E88E5',
        categoryIcon: j['category_icon'] as String?,
        title: j['title'] as String? ?? '',
        description: j['description'] as String? ?? '',
        latitude: (j['latitude'] as num).toDouble(),
        longitude: (j['longitude'] as num).toDouble(),
        locationAddress: j['location_address'] as String?,
        status: j['status'] as String? ?? ReportStatus.submitted,
        isVerified: j['is_verified'] as bool? ?? false,
        isDuplicate: j['is_duplicate'] as bool? ?? false,
        departmentId: j['department_id'] as int?,
        departmentName: j['department_name'] as String?,
        resolutionNotes: j['resolution_notes'] as String?,
        resolvedAt: j['resolved_at'] as String?,
        confirmationsCount: j['confirmations_count'] as int? ?? 0,
        images: (j['images'] as List? ?? [])
            .map((e) => ReportImage.fromJson(e as Map<String, dynamic>))
            .toList(),
        createdAt: j['created_at'] as String? ?? '',
        updatedAt: j['updated_at'] as String? ?? '',
      );
}
