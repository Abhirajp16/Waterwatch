import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';
import '../../models/category.dart';
import '../../models/report.dart';
import '../../services/report_service.dart';
import '../../widgets/common.dart';
import '../../widgets/report_card.dart';
import '../../widgets/report_preview.dart';

/// "View Water Problems" feed: search + category filter + tappable list.
class ProblemFeedScreen extends StatefulWidget {
  const ProblemFeedScreen({super.key});

  @override
  State<ProblemFeedScreen> createState() => _ProblemFeedScreenState();
}

class _ProblemFeedScreenState extends State<ProblemFeedScreen> {
  List<Report> _all = [];
  List<Category> _categories = [];
  List<Report> _shown = [];
  int? _categoryId;
  String _query = '';
  bool _loading = true;
  String? _error;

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
      _error = 'Could not load reports.';
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _apply();
        });
      }
    }
  }

  void _apply() {
    final q = _query.trim().toLowerCase();
    _shown = _all.where((r) {
      if (_categoryId != null && r.categoryId != _categoryId) return false;
      if (q.isEmpty) return true;
      return r.title.toLowerCase().contains(q) ||
          r.reportCode.toLowerCase().contains(q) ||
          (r.locationAddress ?? '').toLowerCase().contains(q) ||
          r.description.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Water Problems')),
      body: Column(
        children: [
          // search + filters
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() {
                _query = v;
                _apply();
              }),
              decoration: const InputDecoration(
                hintText: 'Search title, place or report ID…',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _FilterChip(
                  label: 'All',
                  color: AppColors.primary,
                  selected: _categoryId == null,
                  onTap: () => setState(() {
                    _categoryId = null;
                    _apply();
                  }),
                ),
                const SizedBox(width: 8),
                ..._categories.map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _FilterChip(
                      label: c.name,
                      color: c.markerColor,
                      selected: _categoryId == c.id,
                      onTap: () => setState(() {
                        _categoryId = _categoryId == c.id ? null : c.id;
                        _apply();
                      }),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),

          // list
          Expanded(
            child: _loading
                ? const FullLoader(message: 'Loading reports…')
                : _error != null
                    ? EmptyState(
                        icon: Icons.cloud_off,
                        title: 'Cannot load reports',
                        subtitle: _error,
                        action: ElevatedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: _shown.isEmpty
                            ? ListView(
                                children: const [
                                  SizedBox(height: 120),
                                  EmptyState(
                                    icon: Icons.search_off,
                                    title: 'No matching problems',
                                    subtitle:
                                        'Try a different search or category filter.',
                                  ),
                                ],
                              )
                            : ListView.builder(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 4, 16, 16),
                                itemCount: _shown.length,
                                itemBuilder: (context, i) {
                                  final r = _shown[i];
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: ReportCard(
                                      report: r,
                                      showAuthor: true,
                                      onTap: () =>
                                          ReportPreviewSheet.show(context, r),
                                    ),
                                  );
                                },
                              ),
                      ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.chip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? color : AppColors.surface,
          borderRadius: AppRadius.chip,
          border: Border.all(color: color, width: 1.2),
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
}
