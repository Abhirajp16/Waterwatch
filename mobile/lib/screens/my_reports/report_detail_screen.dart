import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../core/constants.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../models/category.dart';
import '../../models/report.dart';
import '../../services/report_service.dart';
import '../../widgets/common.dart';
import '../../widgets/map_tiles.dart';

/// Full detail view of one report: photo, map, description, department,
/// community confirmations and the status timeline.
class ReportDetailScreen extends StatefulWidget {
  const ReportDetailScreen({
    super.key,
    required this.reportId,
    this.initialReport,
  });

  final int reportId;

  /// Already-loaded copy so the screen paints instantly, then refreshes.
  final Report? initialReport;

  @override
  State<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends State<ReportDetailScreen> {
  Report? _report;
  List<HistoryEntry> _history = const [];
  List<Confirmation> _confirmations = const [];
  bool _loading = true;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _report = widget.initialReport;
    _load();
  }

  bool _completing = false;

  // ------------------------------------------- work completion (option B)
  Future<String?> _pickProof(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1400,
      );
      return picked?.path;
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'Could not select a photo. Please try again.',
            error: true);
      }
      return null;
    }
  }

  /// Bottom sheet: pick the proof photo + optional comment, then submit.
  Future<void> _openCompleteSheet() async {
    final commentCtrl = TextEditingController();
    String? proofPath;

    final result = await showModalBottomSheet<({String path, String comment})>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.verified_user, color: AppColors.success),
                  SizedBox(width: 8),
                  Text('Mark work as completed', style: AppText.title),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Upload a photo of the fixed problem as proof. The authority '
                'reviews it and resolves the report.',
                style: AppText.caption,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final p = await _pickProof(ImageSource.camera);
                        if (p != null) setSheet(() => proofPath = p);
                      },
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: const Text('Camera'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final p = await _pickProof(ImageSource.gallery);
                        if (p != null) setSheet(() => proofPath = p);
                      },
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Gallery'),
                    ),
                  ),
                ],
              ),
              if (proofPath != null) ...[
                const SizedBox(height: 10),
                const Row(
                  children: [
                    Icon(Icons.check_circle,
                        color: AppColors.success, size: 18),
                    SizedBox(width: 6),
                    Expanded(child: Text('Photo attached', style: AppText.caption)),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: commentCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText:
                      'Optional comment (e.g. drain cleared, water flowing)',
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: proofPath == null
                      ? null
                      : () => Navigator.of(sheetCtx).pop(
                            (path: proofPath!, comment: commentCtrl.text),
                          ),
                  icon: const Icon(Icons.upload_rounded),
                  label: const Text('Submit proof'),
                ),
              ),
              if (proofPath == null)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('A proof photo is required', style: AppText.caption),
                ),
            ],
          ),
        ),
      ),
    );
    commentCtrl.dispose();

    if (result != null) await _submitCompletion(result.path, result.comment);
  }

  Future<void> _submitCompletion(String path, String comment) async {
    setState(() => _completing = true);
    try {
      await ReportService(ApiClient.instance).complete(
        widget.reportId,
        imagePath: path,
        comment: comment.trim().isEmpty ? null : comment.trim(),
      );
      if (!mounted) return;
      setState(() => _completing = false);
      showAppSnack(context, 'Proof sent to the authority for review ✔');
      await _load(); // refresh report + timeline
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _completing = false);
      showAppSnack(context, e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _completing = false);
      showAppSnack(
        context,
        'Could not submit the proof. Check your connection and try again.',
        error: true,
      );
    }
  }

  Future<void> _load() async {
    if (_report == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final svc = ReportService(ApiClient.instance);
    try {
      final res = await Future.wait<dynamic>([
        svc.byId(widget.reportId),
        svc.history(widget.reportId),
        svc.confirmations(widget.reportId),
      ]);
      _report = res[0] as Report;
      _history = res[1] as List<HistoryEntry>;
      _confirmations = res[2] as List<Confirmation>;
      _error = null;
    } on ApiException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not load this report. Check your connection.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleConfirm() async {
    final svc = ReportService(ApiClient.instance);
    setState(() => _busy = true);
    try {
      final updated = _iConfirmed
          ? await svc.unconfirm(widget.reportId)
          : await svc.confirm(widget.reportId);
      if (!mounted) return;
      setState(() {
        _report = updated;
        _busy = false;
      });
      await _reloadConfirmations();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showAppSnack(context, e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showAppSnack(context, 'Could not update your confirmation.', error: true);
    }
  }

  Future<void> _reloadConfirmations() async {
    try {
      final list =
          await ReportService(ApiClient.instance).confirmations(widget.reportId);
      if (mounted) setState(() => _confirmations = list);
    } catch (_) {
      // best-effort
    }
  }

  // ------------------------------------------------------------- helpers
  bool get _isOwnReport {
    final me = context.watch<SessionManager>().user;
    return me != null && _report != null && me.id == _report!.userId;
  }

  bool get _iConfirmed {
    final me = context.watch<SessionManager>().user;
    if (me == null) return false;
    for (final c in _confirmations) {
      if (c.userId == me.id) return true;
    }
    return false;
  }

  Color get _catColor {
    final hex = (_report?.categoryColor ?? '#1565C0').replaceAll('#', '');
    if (hex.length != 6) return AppColors.primary;
    return Color(int.parse('FF$hex', radix: 16));
  }

  IconData get _catIcon {
    switch (_report?.categoryIcon) {
      case 'plumbing':
        return Icons.plumbing;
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

  /// Green call-to-action shown while work is In Progress on the user's
  /// own report: tap -> proof photo sheet -> status becomes Citizen Confirmed.
  Widget _completeCallToAction() {
    const teal = Color(0xFF00897B);
    return Material(
      color: teal.withValues(alpha: 0.07),
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: _completing ? null : _openCompleteSheet,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: AppRadius.card,
            border: Border.all(color: teal.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              const Icon(Icons.verified_user, color: teal),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _completing ? 'Sending proof…' : 'Work completed?',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: teal,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Upload a photo of the fixed problem for the authority '
                      'to verify',
                      style: AppText.caption,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: teal),
            ],
          ),
        ),
      ),
    );
  }

  /// Teal banner once the proof is uploaded, waiting for admin review.
  Widget _awaitingReviewBanner() {
    const teal = Color(0xFF00897B);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: teal.withValues(alpha: 0.07),
        borderRadius: AppRadius.card,
        border: Border.all(color: teal.withValues(alpha: 0.45)),
      ),
      child: const Row(
        children: [
          Icon(Icons.hourglass_top, color: teal, size: 20),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Proof sent for review',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: teal,
                    fontSize: 14.5,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'The authority is verifying your photo and will resolve the '
                  'report shortly.',
                  style: TextStyle(fontSize: 12.5, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _timeLabel(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      final hh = d.hour.toString().padLeft(2, '0');
      final mm = d.minute.toString().padLeft(2, '0');
      return '${d.day} ${months[d.month - 1]} ${d.year} · $hh:$mm';
    } catch (_) {
      return iso;
    }
  }

  // ---------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    if (_loading && _report == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Report')),
        body: const FullLoader(message: 'Loading report…'),
      );
    }
    if (_report == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Report')),
        body: EmptyState(
          icon: Icons.error_outline,
          title: 'Report unavailable',
          subtitle: _error,
          action: ElevatedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ),
      );
    }

    final r = _report!;
    final color = _catColor;

    return Scaffold(
      appBar: AppBar(
        title: Text(r.reportCode),
        actions: [
          if (r.isVerified)
            const Padding(
              padding: EdgeInsets.only(right: 14),
              child: Tooltip(
                message: 'Verified by authority',
                child: Icon(Icons.verified, color: Colors.white),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ------------------------------------------------ photo
            ClipRRect(
              borderRadius: AppRadius.card,
              child: r.images.isNotEmpty
                  ? Image.network(
                      AppConstants.fullUrl(r.images.first.url),
                      height: 200,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _photoPlaceholder(color),
                    )
                  : _photoPlaceholder(color),
            ),
            const SizedBox(height: 14),

            // ------------------------------------------- status row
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
                      Icon(_catIcon, size: 14, color: color),
                      const SizedBox(width: 5),
                      Text(
                        r.categoryName,
                        style: TextStyle(
                          color: color,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StatusChip(status: r.status),
              ],
            ),
            const SizedBox(height: 12),
            Text(r.title, style: AppText.title),
            const SizedBox(height: 6),
            Text('${r.reportCode}  ·  ${r.dateLabel}', style: AppText.caption),
            const SizedBox(height: 16),

            // ------------------------------------ work completed (own report)
            if (_isOwnReport && r.status == ReportStatus.inProgress) ...[
              _completeCallToAction(),
              const SizedBox(height: 14),
            ],
            if (_isOwnReport && r.status == ReportStatus.citizenConfirmed) ...[
              _awaitingReviewBanner(),
              const SizedBox(height: 14),
            ],

            // ---------------------------------------------- location
            _card(
              icon: Icons.place_outlined,
              title: 'Location',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      height: 150,
                      child: FlutterMap(
                        options: MapOptions(
                          initialCenter: LatLng(r.latitude, r.longitude),
                          initialZoom: 16,
                        ),
                        children: [
                          ...baseMapLayers(),
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: LatLng(r.latitude, r.longitude),
                                width: 46,
                                height: 46,
                                alignment: Alignment.topCenter,
                                child: Icon(
                                  Icons.location_pin,
                                  size: 46,
                                  color: color,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black.withValues(alpha: 0.35),
                                      blurRadius: 6,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    r.locationAddress ??
                        '${r.latitude.toStringAsFixed(5)}, ${r.longitude.toStringAsFixed(5)}',
                    style: AppText.body,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'GPS: ${r.latitude.toStringAsFixed(5)}, ${r.longitude.toStringAsFixed(5)}',
                    style: AppText.caption,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // --------------------------------------------- description
            _card(
              icon: Icons.notes,
              title: 'Description',
              child: Text(r.description, style: AppText.body.copyWith(height: 1.5)),
            ),
            const SizedBox(height: 14),

            // ----------------------------------------------- timeline
            _card(
              icon: Icons.timeline,
              title: 'Status timeline',
              child: _timeline(r),
            ),
            const SizedBox(height: 14),

            // -------------------------------------- department / resolution
            if (r.departmentName != null || r.resolutionNotes != null)
              _card(
                icon: Icons.apartment,
                title: 'Authority action',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (r.departmentName != null)
                      Text('Assigned to ${r.departmentName}',
                          style: AppText.body),
                    if (r.departmentName != null && r.resolutionNotes != null)
                      const SizedBox(height: 8),
                    if (r.resolutionNotes != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.success.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          'Resolution: ${r.resolutionNotes}',
                          style: const TextStyle(
                            color: AppColors.success,
                            fontSize: 13.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                    if (r.resolvedAt != null) ...[
                      const SizedBox(height: 8),
                      Text('Resolved on ${_timeLabel(r.resolvedAt!)}',
                          style: AppText.caption),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 14),

            // ------------------------------------------ confirmations
            _card(
              icon: Icons.thumb_up_alt_outlined,
              title: 'Community confirmations',
              child: _confirmationsSection(r),
            ),
            const SizedBox(height: 14),

            // ------------------------------------------------ footer
            Center(
              child: Text(
                'Reported by ${r.authorName.isEmpty ? 'a neighbour' : r.authorName}',
                style: AppText.caption,
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _photoPlaceholder(Color color) {
    return Container(
      height: 160,
      width: double.infinity,
      color: color.withValues(alpha: 0.10),
      child: Icon(_catIcon, size: 56, color: color),
    );
  }

  Widget _card({
    required IconData icon,
    required String title,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Text(title, style: AppText.subtitle),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  // ------------------------------------------------------------- timeline
  Widget _timeline(Report r) {
    final events = <_Event>[
      _Event(
        time: r.createdAt,
        title: 'Report submitted',
        subtitle: 'Report ID ${r.reportCode} created',
        color: AppColors.primary,
        icon: Icons.upload_file,
      ),
      for (final h in _history)
        _Event(
          time: h.createdAt,
          title: h.newStatus,
          subtitle: h.note?.isNotEmpty == true
              ? h.note!
              : (h.oldStatus.isEmpty || h.oldStatus == h.newStatus
                  ? 'Status updated to ${h.newStatus}'
                  : 'Status changed from ${h.oldStatus} to ${h.newStatus}'),
          color: ReportStatus.colorOf(h.newStatus),
          icon: ReportStatus.iconOf(h.newStatus),
        ),
    ];

    if (events.length == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _timelineTile(events.first, isLast: true),
          const SizedBox(height: 6),
          const Text(
            'No status changes yet - the authority has not reviewed it.',
            style: AppText.caption,
          ),
        ],
      );
    }

    return Column(
      children: [
        for (var i = 0; i < events.length; i++)
          _timelineTile(
            events[i],
            isLast: i == events.length - 1,
            // highlight the newest event
            highlight: i == events.length - 1,
          ),
      ],
    );
  }

  Widget _timelineTile(
    _Event e, {
    required bool isLast,
    bool highlight = false,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: highlight
                      ? e.color
                      : e.color.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(color: e.color, width: 1.6),
                ),
                child: Icon(e.icon, size: 14, color: Colors.white),
              ),
              if (!isLast)
                Expanded(
                  child: Container(width: 2, color: AppColors.divider),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: highlight ? e.color : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(e.subtitle, style: AppText.caption),
                  const SizedBox(height: 2),
                  Text(_timeLabel(e.time), style: AppText.caption),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------- confirmations
  Widget _confirmationsSection(Report r) {
    final count = r.confirmationsCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '$count neighbour${count == 1 ? '' : 's'} confirmed this problem',
              style: AppText.body,
            ),
            const Spacer(),
            if (!_isOwnReport)
              ElevatedButton.icon(
                onPressed: _busy ? null : _toggleConfirm,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        _iConfirmed ? Icons.how_to_reg : Icons.thumb_up,
                        size: 17,
                      ),
                label: Text(_iConfirmed ? 'Confirmed' : 'Confirm'),
              ),
          ],
        ),
        if (_isOwnReport) ...[
          const SizedBox(height: 4),
          const Text(
            'This is your own report - neighbours can confirm it.',
            style: AppText.caption,
          ),
        ],
        if (_confirmations.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Divider(),
          const SizedBox(height: 6),
          for (final c in _confirmations.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Icon(Icons.person_outline,
                      size: 16, color: AppColors.textSecondary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(c.userName, style: AppText.body),
                  ),
                  if (c.comment != null && c.comment!.isNotEmpty)
                    Expanded(
                      child: Text(
                        '"${c.comment}"',
                        style: AppText.caption,
                        textAlign: TextAlign.right,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
          if (_confirmations.length > 6)
            Text('+ ${_confirmations.length - 6} more',
                style: AppText.caption),
        ],
      ],
    );
  }
}

class _Event {
  const _Event({
    required this.time,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.icon,
  });

  final String time;
  final String title;
  final String subtitle;
  final Color color;
  final IconData icon;
}
