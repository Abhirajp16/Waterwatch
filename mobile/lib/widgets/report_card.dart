import 'package:material_ui/material_ui.dart';

import '../core/constants.dart';
import '../core/theme.dart';
import '../models/report.dart';
import 'common.dart';

/// List-row card used in My Reports and admin lists.
class ReportCard extends StatelessWidget {
  const ReportCard({super.key, required this.report, this.onTap, this.showAuthor = false});

  final Report report;
  final VoidCallback? onTap;
  final bool showAuthor;

  Color get _catColor {
    final hex = report.categoryColor.replaceAll('#', '');
    if (hex.length != 6) return AppColors.primary;
    return Color(int.parse('FF$hex', radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    final color = _catColor;
    final thumbUrl =
        report.images.isNotEmpty ? AppConstants.fullUrl(report.images.first.url) : null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Thumbnail or category-colour placeholder
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: thumbUrl != null
                    ? Image.network(
                        thumbUrl,
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _placeholder(color),
                      )
                    : _placeholder(color),
              ),
              const SizedBox(width: 12),
              // Details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            report.title,
                            style: AppText.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (report.isVerified)
                          const Icon(Icons.verified, size: 16, color: AppColors.primary),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.place, size: 13, color: color),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            report.locationAddress ??
                                '${report.latitude.toStringAsFixed(4)}, ${report.longitude.toStringAsFixed(4)}',
                            style: AppText.caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        StatusChip(status: report.status, small: true),
                        const SizedBox(width: 8),
                        Text(report.dateLabel, style: AppText.caption),
                        const Spacer(),
                        if (report.confirmationsCount > 0) ...[
                          const Icon(Icons.thumb_up_alt_outlined,
                              size: 13, color: AppColors.textSecondary),
                          const SizedBox(width: 3),
                          Text('${report.confirmationsCount}', style: AppText.caption),
                        ],
                      ],
                    ),
                    if (showAuthor && report.authorName.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text('by ${report.authorName}', style: AppText.caption),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _placeholder(Color color) {
    return Container(
      width: 64,
      height: 64,
      color: color.withValues(alpha: 0.12),
      child: Icon(_iconFor(report.categoryIcon), color: color, size: 30),
    );
  }

  IconData _iconFor(String? icon) {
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
}
