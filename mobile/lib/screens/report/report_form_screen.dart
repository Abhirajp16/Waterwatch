import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/category.dart';
import '../../services/location_service.dart';
import '../../services/report_service.dart';
import '../../widgets/common.dart';
import '../../widgets/map_tiles.dart';

/// Submit a new water problem: category, details, photo and GPS/map location.
///
/// Used as the "Report" tab of the home shell, so it has no Scaffold of its
/// own - the shell provides the app bar and bottom navigation.
class ReportFormScreen extends StatefulWidget {
  const ReportFormScreen({super.key});

  @override
  State<ReportFormScreen> createState() => _ReportFormScreenState();
}

class _ReportFormScreenState extends State<ReportFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _mapController = MapController();

  List<Category> _categories = const [];
  bool _loadingCats = true;
  String? _catError;

  int? _categoryId;
  String? _photoPath;
  double? _lat;
  double? _lng;
  bool _locating = false;
  bool _submitting = false;
  String? _successCode;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _addressCtrl.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    setState(() {
      _loadingCats = true;
      _catError = null;
    });
    try {
      final cats = await ReportService(ApiClient.instance).categories();
      if (!mounted) return;
      setState(() {
        _categories = cats;
        _loadingCats = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _catError = e.message;
        _loadingCats = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _catError = 'Could not load categories. Check your connection.';
        _loadingCats = false;
      });
    }
  }

  Future<void> _useGps() async {
    setState(() => _locating = true);
    try {
      final pos = await LocationService.current();
      final addr = await LocationService.addressOf(pos.latitude, pos.longitude);
      if (!mounted) return;
      setState(() {
        _lat = pos.latitude;
        _lng = pos.longitude;
        if (addr.isNotEmpty) _addressCtrl.text = addr;
      });
      _mapController.move(LatLng(pos.latitude, pos.longitude), 16);
      if (mounted) showAppSnack(context, 'Location captured from GPS');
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

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1400,
      );
      if (picked != null && mounted) {
        setState(() => _photoPath = picked.path);
      }
    } on PlatformException catch (e) {
      if (mounted) {
        showAppSnack(context, e.message ?? 'Could not open the camera.',
            error: true);
      }
    } catch (_) {
      if (mounted) {
        showAppSnack(context, 'Could not select a photo.', error: true);
      }
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_categoryId == null) {
      showAppSnack(context, 'Choose a problem category first', error: true);
      return;
    }
    if (_lat == null || _lng == null) {
      showAppSnack(
        context,
        'Set the location - use GPS or tap the map',
        error: true,
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final report = await ReportService(ApiClient.instance).create(
        categoryId: _categoryId!,
        title: _titleCtrl.text,
        description: _descCtrl.text,
        latitude: _lat!,
        longitude: _lng!,
        locationAddress: _addressCtrl.text.trim(),
        imagePath: _photoPath,
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _successCode = report.reportCode;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showAppSnack(context, e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showAppSnack(
        context,
        'Submission failed. Check your connection and try again.',
        error: true,
      );
    }
  }

  void _resetForm() {
    setState(() {
      _successCode = null;
      _categoryId = null;
      _photoPath = null;
      _lat = null;
      _lng = null;
      _titleCtrl.clear();
      _descCtrl.clear();
      _addressCtrl.clear();
    });
  }

  void _done() {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      _resetForm();
    }
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    if (_successCode != null) return _successView();

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ---------------------------------------------------- category
          _section(
            icon: Icons.category_outlined,
            title: 'Problem category',
            child: _categoryPicker(),
          ),
          const SizedBox(height: 14),

          // ---------------------------------------------------- details
          _section(
            icon: Icons.edit_outlined,
            title: 'Details',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _titleCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    hintText: 'e.g. Burst pipe near the bus stand',
                    prefixIcon: Icon(Icons.title),
                  ),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.length < 5) return 'Title must be at least 5 characters';
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _descCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  maxLines: 4,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText:
                        'What is the problem? Since when? How bad is it?',
                    counterText: '',
                    prefixIcon: Icon(Icons.notes),
                  ),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.length < 10) {
                      return 'Please describe the problem in at least 10 characters';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ---------------------------------------------------- photo
          _section(
            icon: Icons.photo_camera_outlined,
            title: 'Photo',
            trailing: const Text('optional', style: AppText.caption),
            child: _photoPicker(),
          ),
          const SizedBox(height: 14),

          // ---------------------------------------------------- location
          _section(
            icon: Icons.place_outlined,
            title: 'Location',
            child: _locationPicker(),
          ),
          const SizedBox(height: 22),

          // ---------------------------------------------------- submit
          ElevatedButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.send, size: 18),
                      SizedBox(width: 8),
                      Text('Submit Report'),
                    ],
                  ),
          ),
          const SizedBox(height: 10),
          const Center(
            child: Text(
              'Your report gets a unique ID and is reviewed by the authority.',
              style: AppText.caption,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // -------------------------------------------------------------- sections
  Widget _section({
    required IconData icon,
    required String title,
    required Widget child,
    Widget? trailing,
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
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: AppColors.primary),
              ),
              const SizedBox(width: 10),
              Text(title, style: AppText.subtitle),
              const Spacer(),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _categoryPicker() {
    if (_loadingCats) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      );
    }
    if (_catError != null) {
      return Row(
        children: [
          const Icon(Icons.cloud_off, size: 18, color: AppColors.error),
          const SizedBox(width: 8),
          Expanded(child: Text(_catError!, style: AppText.caption)),
          TextButton(
            onPressed: _loadCategories,
            child: const Text('Retry'),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final c in _categories)
          _categoryChip(c),
      ],
    );
  }

  Widget _categoryChip(Category c) {
    final selected = _categoryId == c.id;
    final color = c.markerColor;
    return InkWell(
      onTap: () => setState(() => _categoryId = c.id),
      borderRadius: AppRadius.chip,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? color : AppColors.surface,
          borderRadius: AppRadius.chip,
          border: Border.all(color: color, width: 1.4),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.35),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? Icons.check_circle : c.materialIcon,
              size: 15,
              color: selected ? Colors.white : color,
            ),
            const SizedBox(width: 6),
            Text(
              c.name,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photoPicker() {
    if (_photoPath == null) {
      return Row(
        children: [
          Expanded(
            child: _photoButton(
              icon: Icons.photo_camera_outlined,
              label: 'Take photo',
              source: ImageSource.camera,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _photoButton(
              icon: Icons.photo_library_outlined,
              label: 'Choose from gallery',
              source: ImageSource.gallery,
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.file(
            File(_photoPath!),
            height: 180,
            width: double.infinity,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton.icon(
              onPressed: () => _pickPhoto(ImageSource.camera),
              icon: const Icon(Icons.cameraswitch_outlined, size: 18),
              label: const Text('Replace'),
            ),
            const SizedBox(width: 4),
            TextButton.icon(
              onPressed: () => setState(() => _photoPath = null),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Remove'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _photoButton({
    required IconData icon,
    required String label,
    required ImageSource source,
  }) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(64),
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      onPressed: () => _pickPhoto(source),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(fontSize: 12.5),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _locationPicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _locating ? null : _useGps,
            icon: _locating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.my_location, size: 18),
            label: Text(
              _locating
                  ? 'Getting GPS position…'
                  : (_lat == null
                      ? 'Use my current location'
                      : 'Update from GPS'),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _addressCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Address / landmark',
            hintText: 'e.g. Near the metro station, Block B',
            prefixIcon: Icon(Icons.place_outlined),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Tap the map to fine-tune the exact spot',
          style: AppText.caption,
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 200,
            child: Stack(
              fit: StackFit.expand,
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: LatLng(
                      _lat ?? AppConstants.defaultLat,
                      _lng ?? AppConstants.defaultLng,
                    ),
                    initialZoom:
                        _lat != null ? 16 : AppConstants.defaultZoom,
                    onTap: (_, point) => setState(() {
                      _lat = point.latitude;
                      _lng = point.longitude;
                    }),
                  ),
                  children: [
                    ...baseMapLayers(),
                    if (_lat != null && _lng != null)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: LatLng(_lat!, _lng!),
                            width: 46,
                            height: 46,
                            child: const Icon(
                              Icons.location_pin,
                              size: 46,
                              color: AppColors.primary,
                              shadows: [
                                Shadow(
                                  color: Colors.black45,
                                  blurRadius: 6,
                                  offset: Offset(0, 3),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                if (_lat == null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.92),
                            borderRadius: AppRadius.chip,
                          ),
                          child: const Text(
                            'Tap to set the location',
                            style: AppText.caption,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_lat != null && _lng != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '📍 ${_lat!.toStringAsFixed(5)}, ${_lng!.toStringAsFixed(5)}',
              style: AppText.caption,
            ),
          ),
      ],
    );
  }

  // -------------------------------------------------------------- success
  Widget _successView() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle,
                size: 62,
                color: AppColors.success,
              ),
            ),
            const SizedBox(height: 20),
            const Text('Report submitted!', style: AppText.title),
            const SizedBox(height: 6),
            const Text(
              'Your unique report ID',
              style: AppText.caption,
            ),
            const SizedBox(height: 16),
            InkWell(
              borderRadius: AppRadius.card,
              onTap: () {
                Clipboard.setData(ClipboardData(text: _successCode!));
                showAppSnack(context, 'Report ID copied to clipboard');
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: AppRadius.card,
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _successCode!,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Icon(
                      Icons.copy,
                      size: 17,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Tap the ID to copy it.\nTrack progress in "My Reports" - you will '
              'get notifications when the status changes.',
              textAlign: TextAlign.center,
              style: AppText.caption,
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _resetForm,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Submit another report'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _done,
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
