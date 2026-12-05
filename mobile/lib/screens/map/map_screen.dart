import 'dart:math';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/category.dart';
import '../../models/report.dart';
import '../../services/location_service.dart';
import '../../services/report_service.dart';
import '../../widgets/common.dart';
import '../../widgets/map_tiles.dart';
import '../../widgets/report_preview.dart';

/// Interactive OpenStreetMap of every reported water problem.
///
/// Used as the "Map" tab of the home shell (no Scaffold of its own).
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _mapController = MapController();
  final _searchCtrl = TextEditingController();

  List<Report> _all = const [];
  List<Category> _categories = const [];
  List<Report> _shown = const [];
  bool _loading = true;
  String? _error;

  int? _categoryId;
  String _status = '';
  bool _verifiedOnly = false;
  bool _nearbyOnly = false;
  String _query = '';

  double? _myLat;
  double? _myLng;
  bool _locating = false;
  int? _selectedId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final service = ReportService(ApiClient.instance);
    try {
      final res = await Future.wait<dynamic>([
        service.list(),
        service.categories(),
      ]);
      _all = res[0] as List<Report>;
      _categories = res[1] as List<Category>;
    } on ApiException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Is the backend running?';
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _apply();
        });
      }
    }
  }

  // -------------------------------------------------------------- filtering
  void _apply() {
    final q = _query.trim().toLowerCase();
    _shown = _all.where((r) {
      if (_categoryId != null && r.categoryId != _categoryId) return false;
      if (_status.isNotEmpty && r.status != _status) return false;
      if (_verifiedOnly && !r.isVerified) return false;
      if (_nearbyOnly &&
          _myLat != null &&
          _myLng != null &&
          _distanceM(r.latitude, r.longitude) > AppConstants.nearbyRadiusM) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${r.title} ${r.reportCode} ${r.locationAddress ?? ''} ${r.description}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  bool get _filtersActive =>
      _categoryId != null ||
      _status.isNotEmpty ||
      _verifiedOnly ||
      _nearbyOnly ||
      _query.trim().isNotEmpty;

  void _clearFilters() {
    setState(() {
      _categoryId = null;
      _status = '';
      _verifiedOnly = false;
      _nearbyOnly = false;
      _query = '';
      _searchCtrl.clear();
      _apply();
    });
  }

  double _distanceM(double lat, double lng) {
    const r = 6371000.0;
    final dLat = _rad(lat - _myLat!);
    final dLng = _rad(lng - _myLng!);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_rad(_myLat!)) * cos(_rad(lat)) * sin(dLng / 2) * sin(dLng / 2);
    return 2 * r * asin(sqrt(a));
  }

  double _rad(double d) => d * pi / 180;

  // -------------------------------------------------------------- actions
  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    try {
      final pos = await LocationService.current();
      if (!mounted) return;
      setState(() {
        _myLat = pos.latitude;
        _myLng = pos.longitude;
      });
      _mapController.move(LatLng(pos.latitude, pos.longitude), 14);
      if (mounted) showAppSnack(context, 'Centred on your location');
    } on LocationException catch (e) {
      if (mounted) showAppSnack(context, e.message, error: true);
    } catch (_) {
      if (mounted) {
        showAppSnack(context, 'Could not get your GPS position.', error: true);
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _toggleNearby() async {
    if (_nearbyOnly) {
      setState(() {
        _nearbyOnly = false;
        _apply();
      });
      return;
    }
    if (_myLat == null || _myLng == null) {
      setState(() => _locating = true);
      try {
        final pos = await LocationService.current();
        if (!mounted) return;
        setState(() {
          _myLat = pos.latitude;
          _myLng = pos.longitude;
          _nearbyOnly = true;
          _apply();
        });
        _mapController.move(LatLng(pos.latitude, pos.longitude), 13);
      } on LocationException catch (e) {
        if (mounted) showAppSnack(context, e.message, error: true);
      } catch (_) {
        if (mounted) {
          showAppSnack(context, 'Could not get your GPS position.',
              error: true);
        }
      } finally {
        if (mounted) setState(() => _locating = false);
      }
      return;
    }
    setState(() {
      _nearbyOnly = true;
      _apply();
    });
  }

  void _recenter() {
    _mapController.move(
      const LatLng(AppConstants.defaultLat, AppConstants.defaultLng),
      AppConstants.defaultZoom,
    );
  }

  Future<void> _openFilters() async {
    var status = _status;
    var verified = _verifiedOnly;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Filter problems', style: AppText.title),
                const SizedBox(height: 14),
                const Text('Status', style: AppText.caption),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _sheetChip(
                      label: 'All',
                      color: AppColors.primary,
                      selected: status.isEmpty,
                      onTap: () => setSheet(() => status = ''),
                    ),
                    for (final s in ReportStatus.all)
                      _sheetChip(
                        label: s,
                        color: ReportStatus.colorOf(s),
                        selected: status == s,
                        onTap: () => setSheet(
                          () => status = status == s ? '' : s,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Verified by authority only',
                    style: AppText.body,
                  ),
                  value: verified,
                  onChanged: (v) => setSheet(() => verified = v),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      setState(() {
                        _status = status;
                        _verifiedOnly = verified;
                        _apply();
                      });
                      Navigator.of(sheetCtx).pop();
                    },
                    child: const Text('Apply filters'),
                  ),
                ),
                if (_status.isNotEmpty ||
                    _verifiedOnly ||
                    _categoryId != null ||
                    _nearbyOnly)
                  TextButton(
                    onPressed: () {
                      _clearFilters();
                      Navigator.of(sheetCtx).pop();
                    },
                    child: const Text('Clear all filters'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------- markers
  Color _colorOf(Report r) {
    final hex = r.categoryColor.replaceAll('#', '');
    if (hex.length != 6) return AppColors.primary;
    return Color(int.parse('FF$hex', radix: 16));
  }

  IconData _iconOf(Report r) {
    switch (r.categoryIcon) {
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

  Widget _pin(Report r) {
    final color = _colorOf(r);
    final selected = _selectedId == r.id;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          setState(() => _selectedId = r.id);
          ReportPreviewSheet.show(context, r);
        },
        child: AnimatedScale(
          scale: selected ? 1.18 : 1,
          duration: const Duration(milliseconds: 180),
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Icon(
                Icons.place,
                size: 44,
                color: color,
                shadows: [
                  Shadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              Icon(_iconOf(r), size: 17, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }

  List<Marker> get _markers => [
        // Google-style blue "you are here" dot
        if (_myLat != null && _myLng != null)
          Marker(
            point: LatLng(_myLat!, _myLng!),
            width: 52,
            height: 52,
            alignment: Alignment.center,
            child: IgnorePointer(child: _myLocationDot()),
          ),
        for (final r in _shown)
          Marker(
            point: LatLng(r.latitude, r.longitude),
            width: 46,
            height: 46,
            alignment: Alignment.topCenter,
            child: _pin(r),
          ),
      ];

  /// Google-Maps style current-position dot (blue centre, white ring, halo).
  Widget _myLocationDot() {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.primary.withValues(alpha: 0.16),
          ),
        ),
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.primary,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 5,
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _zoom(double delta) {
    final cam = _mapController.camera;
    _mapController.move(cam.center, (cam.zoom + delta).clamp(2.0, 19.0));
  }

  // -------------------------------------------------------------- widgets
  Widget _searchCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          const SizedBox(width: 8),
          const Icon(Icons.search, color: AppColors.textSecondary, size: 20),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() {
                _query = v;
                _apply();
              }),
              decoration: const InputDecoration(
                hintText: 'Search place, title or report ID…',
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          if (_query.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.close, size: 18),
              onPressed: () {
                _searchCtrl.clear();
                setState(() {
                  _query = '';
                  _apply();
                });
              },
            ),
          IconButton(
            tooltip: 'Filters',
            icon: Badge(
              isLabelVisible: _status.isNotEmpty || _verifiedOnly,
              label: const Text(''),
              child: const Icon(Icons.tune, color: AppColors.primary),
            ),
            onPressed: _openFilters,
          ),
        ],
      ),
    );
  }

  Widget _chipRow() {
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          _mapChip(
            label: 'All',
            color: AppColors.primary,
            selected: _categoryId == null,
            onTap: () => setState(() {
              _categoryId = null;
              _apply();
            }),
          ),
          const SizedBox(width: 8),
          for (final c in _categories) ...[
            _mapChip(
              label: c.name,
              color: c.markerColor,
              selected: _categoryId == c.id,
              onTap: () => setState(() {
                _categoryId = _categoryId == c.id ? null : c.id;
                _apply();
              }),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _mapChip({
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.chip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? color : AppColors.surface,
          borderRadius: AppRadius.chip,
          border: Border.all(color: color, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.10),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : color,
          ),
        ),
      ),
    );
  }

  Widget _sheetChip({
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.chip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color : AppColors.surface,
          borderRadius: AppRadius.chip,
          border: Border.all(color: color, width: 1.3),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : color,
          ),
        ),
      ),
    );
  }

  Widget _countPill() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.chip,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.place, size: 16, color: AppColors.primary),
          const SizedBox(width: 6),
          Text(
            _shown.length == 1
                ? '1 problem shown'
                : '${_shown.length} problems shown',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          if (_filtersActive) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _clearFilters,
              child: const Text(
                'Clear',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _circleButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool active = false,
    bool busy = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: Container(
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.surface,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: busy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: active ? Colors.white : AppColors.primary,
                      ),
                    )
                  : Icon(
                      icon,
                      size: 22,
                      color: active ? Colors.white : AppColors.primary,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    if (_loading) return const FullLoader(message: 'Loading the map…');
    if (_error != null) {
      return EmptyState(
        icon: Icons.cloud_off,
        title: 'Cannot load the map',
        subtitle: _error,
        action: ElevatedButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      );
    }

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: const MapOptions(
            initialCenter: LatLng(
              AppConstants.defaultLat,
              AppConstants.defaultLng,
            ),
            initialZoom: AppConstants.defaultZoom,
          ),
          children: [
            ...baseMapLayers(),
            MarkerLayer(markers: _markers),
          ],
        ),

        // search + filter card
        Positioned(top: 12, left: 12, right: 12, child: _searchCard()),

        // category chips
        Positioned(top: 68, left: 0, right: 0, child: _chipRow()),

        // no-results hint
        if (_shown.isEmpty)
          Positioned(
            left: 24,
            right: 24,
            bottom: 92,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: AppRadius.card,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.search_off,
                    size: 34,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'No problems match your filters',
                    style: AppText.subtitle,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: _clearFilters,
                    child: const Text('Clear filters'),
                  ),
                ],
              ),
            ),
          ),

        // count pill
        Positioned(left: 12, bottom: 16, child: _countPill()),

        // map attribution (required by OpenStreetMap / CARTO)
        Positioned(
          right: 66,
          bottom: 2,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                AppConstants.mapAttribution,
                style: TextStyle(
                  fontSize: 9.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),

        // right-hand controls (Google-style floating action buttons)
        Positioned(
          right: 12,
          bottom: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _circleButton(
                icon: Icons.add,
                tooltip: 'Zoom in',
                onPressed: () => _zoom(1),
              ),
              const SizedBox(height: 10),
              _circleButton(
                icon: Icons.remove,
                tooltip: 'Zoom out',
                onPressed: () => _zoom(-1),
              ),
              const SizedBox(height: 14),
              _circleButton(
                icon: Icons.my_location,
                tooltip: 'My location',
                busy: _locating,
                onPressed: _useMyLocation,
              ),
              const SizedBox(height: 10),
              _circleButton(
                icon: Icons.near_me,
                tooltip: _nearbyOnly ? 'Show all problems' : 'Nearby only (5 km)',
                active: _nearbyOnly,
                onPressed: _toggleNearby,
              ),
              const SizedBox(height: 10),
              _circleButton(
                icon: Icons.tune,
                tooltip: 'Filters',
                active: _status.isNotEmpty || _verifiedOnly,
                onPressed: _openFilters,
              ),
              const SizedBox(height: 10),
              _circleButton(
                icon: Icons.center_focus_strong,
                tooltip: 'Recentre map',
                onPressed: _recenter,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
