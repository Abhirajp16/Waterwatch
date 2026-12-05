import 'package:material_ui/material_ui.dart';

/// Problem category (from GET /api/categories).
class Category {
  const Category({
    required this.id,
    required this.code,
    required this.name,
    required this.color,
    this.description,
    this.icon,
    this.sortOrder = 0,
  });

  final int id;
  final String code;
  final String name;
  final String color; // hex, e.g. #E53935 - also the marker colour
  final String? description;
  final String? icon; // material icon name
  final int sortOrder;

  Color get markerColor {
    final hex = color.replaceAll('#', '');
    if (hex.length != 6) return const Color(0xFF1E88E5);
    return Color(int.parse('FF$hex', radix: 16));
  }

  IconData get materialIcon {
    switch (icon) {
      case 'plumbing':
        return Icons.plumbing;
      case 'water_drop':
        return Icons.water_drop;
      case 'science':
        return Icons.science;
      case 'construction':
        return Icons.construction;
      case 'flood':
        return Icons.flood;
      case 'hardware':
        return Icons.hardware;
      case 'grain':
        return Icons.grain;
      default:
        return Icons.water_drop;
    }
  }

  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: j['id'] as int,
        code: j['code'] as String? ?? '',
        name: j['name'] as String? ?? '',
        color: j['color'] as String? ?? '#1E88E5',
        description: j['description'] as String?,
        icon: j['icon'] as String?,
        sortOrder: j['sort_order'] as int? ?? 0,
      );
}

/// Report lifecycle statuses (mirror of backend enum).
class ReportStatus {
  static const submitted = 'Submitted';
  static const underReview = 'Under Review';
  static const inProgress = 'In Progress';
  static const citizenConfirmed = 'Citizen Confirmed';
  static const resolved = 'Resolved';
  static const rejected = 'Rejected';

  static const all = [
    submitted,
    underReview,
    inProgress,
    citizenConfirmed,
    resolved,
    rejected,
  ];

  static Color colorOf(String status) {
    switch (status) {
      case submitted:
        return const Color(0xFF1E88E5);
      case underReview:
        return const Color(0xFFF57F17);
      case inProgress:
        return const Color(0xFF8E24AA);
      case citizenConfirmed:
        return const Color(0xFF00897B);
      case resolved:
        return const Color(0xFF43A047);
      case rejected:
        return const Color(0xFFC62828);
      default:
        return const Color(0xFF5A7A99);
    }
  }

  static IconData iconOf(String status) {
    switch (status) {
      case submitted:
        return Icons.upload_file;
      case underReview:
        return Icons.search;
      case inProgress:
        return Icons.engineering;
      case citizenConfirmed:
        return Icons.verified_user;
      case resolved:
        return Icons.check_circle;
      case rejected:
        return Icons.cancel;
      default:
        return Icons.info_outline;
    }
  }
}
