import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../models/report.dart';
import '../services/report_service.dart';
import '../core/api_client.dart';
import 'common.dart';

/// Bottom-sheet preview of a report with the community
/// "Confirm Problem" action (used from Home, Feed, Map, Notifications).
class ReportPreviewSheet {
  ReportPreviewSheet._();

  static Future<void> show(BuildContext context, Report report) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _SheetBody(report: report),
    );
  }
}

class _SheetBody extends StatefulWidget {
  const _SheetBody({required this.report});

  final Report report;

  @override
  State<_SheetBody> createState() => _SheetBodyState();
}

class _SheetBodyState extends State<_SheetBody> {
  late Report _report;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _report = widget.report;
  }

  Color get _catColor {
    final hex = _report.categoryColor.replaceAll('#', '');
    if (hex.length != 6) return AppColors.primary;
    return Color(int.parse('FF$hex', radix: 16));
  }

  Future<void> _confirm() async {
    final session = context.read<SessionManager>();
    if (!session.isLoggedIn) {
      setState(() => _message = 'Log in to confirm this problem.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final updated =
          await ReportService(ApiClient.instance).confirm(_report.id);
      if (!mounted) return;
      setState(() {
        _report = updated;
        _busy = false;
        _message = 'Thanks! Your confirmation was recorded.';
      });
    } on ApiException catch (e) {
      // 409 = already confirmed, 400 = own report - both shown as message
      if (mounted) {
        setState(() {
          _busy = false;
          _message = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = 'Could not send confirmation. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionManager>();
    final isOwnReport = session.user?.id == _report.userId;
    final color = _catColor;
    final fullUrl = _report.images.isEmpty
        ? null
        : AppConstants.fullUrl(_report.images.first.url);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // drag handle
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // photo
              if (fullUrl != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.network(
                    fullUrl,
                    height: 190,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      height: 120,
                      color: color.withValues(alpha: 0.1),
                      alignment: Alignment.center,
                      child: Icon(Icons.broken_image_outlined,
                          color: color, size: 40),
                    ),
                  ),
                ),
              const SizedBox(height: 16),

              // category + status row
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: AppRadius.chip,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.category, size: 14, color: color),
                        const SizedBox(width: 5),
                        Text(
                          _report.categoryName,
                          style: TextStyle(
                              color: color,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusChip(status: _report.status),
                  const Spacer(),
                  if (_report.isVerified)
                    const Tooltip(
                      message: 'Verified by authority',
                      child:
                          Icon(Icons.verified, color: AppColors.primary, size: 20),
                    ),
                ],
              ),
              const SizedBox(height: 12),

              Text(_report.title, style: AppText.title),
              const SizedBox(height: 6),
              Text(
                '${_report.reportCode}  ·  ${_report.dateLabel}',
                style: AppText.caption,
              ),
              const SizedBox(height: 12),

              // location
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.place,
                      size: 17, color: AppColors.primary),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      _report.locationAddress ??
                          '${_report.latitude.toStringAsFixed(5)}, ${_report.longitude.toStringAsFixed(5)}',
                      style: AppText.body,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              Text(_report.description, style: AppText.body.copyWith(height: 1.5)),
              const SizedBox(height: 14),

              if (_report.departmentName != null) ...[
                Row(
                  children: [
                    const Icon(Icons.apartment,
                        size: 17, color: AppColors.textSecondary),
                    const SizedBox(width: 5),
                    Text('Assigned to ${_report.departmentName}',
                        style: AppText.caption),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (_report.resolutionNotes != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: AppColors.success.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    'Resolution: ${_report.resolutionNotes}',
                    style: const TextStyle(
                        color: AppColors.success, fontSize: 13.5, height: 1.4),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              const Divider(),
              const SizedBox(height: 8),

              // confirmations row
              Row(
                children: [
                  const Icon(Icons.thumb_up_alt_outlined,
                      size: 20, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Text(
                    '${_report.confirmationsCount} neighbour${_report.confirmationsCount == 1 ? '' : 's'} confirmed this problem',
                    style: AppText.caption,
                  ),
                  const Spacer(),
                  if (!isOwnReport)
                    ElevatedButton.icon(
                      onPressed: _busy ? null : _confirm,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.check, size: 18),
                      label: const Text('Confirm Problem'),
                    ),
                ],
              ),
              if (isOwnReport)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('This is your own report',
                      style: AppText.caption),
                ),
              if (_message != null) ...[
                const SizedBox(height: 10),
                Text(
                  _message!,
                  style: TextStyle(
                    fontSize: 13,
                    color: _message!.contains('Thanks')
                        ? AppColors.success
                        : AppColors.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
