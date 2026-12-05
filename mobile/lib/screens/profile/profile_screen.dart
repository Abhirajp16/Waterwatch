import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../core/constants.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../models/category.dart';
import '../../models/report.dart';
import '../../models/user.dart';
import '../../services/auth_service.dart';
import '../../services/report_service.dart';
import '../../widgets/common.dart';
import '../notifications/notifications_screen.dart';
import '../welcome_screen.dart';

/// Profile tab: account header, live account stats, edit profile,
/// change password, notifications and logout.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _loading = true;
  String? _error;

  int _total = 0;
  int _active = 0;
  int _resolved = 0;
  int _confirmations = 0;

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
      final results = await Future.wait<dynamic>([
        AuthService(ApiClient.instance).me(),
        ReportService(ApiClient.instance).mine(),
      ]);
      final me = results[0] as User;
      final reports = results[1] as List<Report>;
      if (!mounted) return;
      await context.read<SessionManager>().updateUser(me);
      if (!mounted) return;
      setState(() {
        _total = reports.length;
        _active = reports
            .where((r) =>
                r.status != ReportStatus.resolved &&
                r.status != ReportStatus.rejected)
            .length;
        _resolved =
            reports.where((r) => r.status == ReportStatus.resolved).length;
        _confirmations =
            reports.fold<int>(0, (sum, r) => sum + r.confirmationsCount);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load your profile. Is the backend running?';
        _loading = false;
      });
    }
  }

  // ---------------------------------------------------------- edit profile
  Future<void> _editProfile() async {
    final session = context.read<SessionManager>();
    final user = session.user;
    if (user == null) return;

    final nameCtrl = TextEditingController(text: user.fullName);
    final mobileCtrl = TextEditingController(text: user.mobile);
    final formKey = GlobalKey<FormState>();
    var saving = false;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 18,
            bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Edit profile', style: AppText.title),
                const SizedBox(height: 4),
                const Text(
                  'Update your name and mobile number',
                  style: AppText.caption,
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.length < 2) return 'Name is too short';
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: mobileCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  validator: (v) {
                    final t = (v ?? '').replaceAll(RegExp(r'[\s\-]'), '');
                    if (!RegExp(r'^\+?[0-9]{7,15}$').hasMatch(t)) {
                      return 'Enter a valid mobile number';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: saving
                        ? null
                        : () async {
                            if (!(formKey.currentState?.validate() ?? false)) {
                              return;
                            }
                            setSheet(() => saving = true);
                            try {
                              final updated = await AuthService(ApiClient.instance)
                                  .updateProfile({
                                'full_name': nameCtrl.text.trim(),
                                'mobile': mobileCtrl.text.trim(),
                              });
                              await session.updateUser(updated);
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop(true);
                              }
                            } on ApiException catch (e) {
                              if (sheetCtx.mounted) {
                                setSheet(() => saving = false);
                                showAppSnack(sheetCtx, e.message, error: true);
                              }
                            } catch (_) {
                              if (sheetCtx.mounted) {
                                setSheet(() => saving = false);
                                showAppSnack(sheetCtx,
                                    'Could not save your changes.', error: true);
                              }
                            }
                          },
                    child: saving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save changes'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    nameCtrl.dispose();
    mobileCtrl.dispose();
    if (saved == true && mounted) {
      showAppSnack(context, 'Profile updated');
      await _load();
    }
  }

  // ------------------------------------------------------- change password
  Future<void> _changePassword() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var saving = false;

    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 18,
            bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Change password', style: AppText.title),
                const SizedBox(height: 4),
                const Text(
                  'Your new password must be at least 8 characters',
                  style: AppText.caption,
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: currentCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Current password',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                  validator: (v) => (v == null || v.isEmpty)
                      ? 'Current password is required'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: newCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'New password',
                    prefixIcon: Icon(Icons.lock_reset),
                  ),
                  validator: (v) {
                    final t = v ?? '';
                    if (t.length < 8) return 'Must be at least 8 characters';
                    if (t == currentCtrl.text) {
                      return 'New password must be different';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm new password',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                  validator: (v) =>
                      v != newCtrl.text ? 'Passwords do not match' : null,
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: saving
                        ? null
                        : () async {
                            if (!(formKey.currentState?.validate() ?? false)) {
                              return;
                            }
                            setSheet(() => saving = true);
                            try {
                              await AuthService(ApiClient.instance)
                                  .changePassword(
                                currentPassword: currentCtrl.text,
                                newPassword: newCtrl.text,
                              );
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop(true);
                              }
                            } on ApiException catch (e) {
                              if (sheetCtx.mounted) {
                                setSheet(() => saving = false);
                                showAppSnack(sheetCtx, e.message, error: true);
                              }
                            } catch (_) {
                              if (sheetCtx.mounted) {
                                setSheet(() => saving = false);
                                showAppSnack(sheetCtx,
                                    'Could not change the password.', error: true);
                              }
                            }
                          },
                    child: saving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Update password'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
    if (changed == true && mounted) {
      showAppSnack(context, 'Password changed successfully');
    }
  }

  // ---------------------------------------------------------------- logout
  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogCtx) => AlertDialog(
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(18)),
            ),
            title: const Text('Log out?'),
            content: const Text(
              'You will need to log in again to report and track problems.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(true),
                child: const Text(
                  'Log out',
                  style: TextStyle(color: AppColors.error),
                ),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;

    await context.read<SessionManager>().logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const WelcomeScreen()),
      (route) => false,
    );
  }

  // ---------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionManager>();
    final user = session.user;

    if (user == null) {
      return Center(
        child: ElevatedButton(
          onPressed: () => Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute<void>(builder: (_) => const WelcomeScreen()),
            (route) => false,
          ),
          child: const Text('Log In'),
        ),
      );
    }

    if (_loading && _total == 0 && _error == null) {
      return const FullLoader(message: 'Loading your profile…');
    }
    if (_error != null && _total == 0) {
      return EmptyState(
        icon: Icons.cloud_off,
        title: 'Cannot load your profile',
        subtitle: _error,
        action: ElevatedButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // -------------------------------------------------- header
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.primaryLight],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: AppRadius.card,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor: Colors.white,
                  child: Text(
                    user.initials,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              user.fullName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: AppRadius.chip,
                            ),
                            child: Text(
                              user.isAdmin ? 'ADMIN' : 'CITIZEN',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        user.email,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (user.createdAt != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Member since ${_dateLabel(user.createdAt!)}',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // -------------------------------------------------- stats
          Container(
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
                _stat('$_total', 'Reports', AppColors.primary,
                    Icons.assignment_outlined),
                _sep(),
                _stat('$_active', 'Active', AppColors.warning,
                    Icons.pending_actions_outlined),
                _sep(),
                _stat('$_resolved', 'Resolved', AppColors.success,
                    Icons.check_circle_outline),
                _sep(),
                _stat('$_confirmations', 'Confirms', AppColors.accent,
                    Icons.thumb_up_alt_outlined),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // -------------------------------------------------- account
          _menuCard([
            ListTile(
              leading: _menuIcon(Icons.person_outline),
              title: const Text('Edit profile'),
              subtitle: const Text('Name and mobile number'),
              trailing: const Icon(Icons.chevron_right,
                  color: AppColors.textSecondary),
              onTap: _editProfile,
            ),
            const Divider(height: 1),
            ListTile(
              leading: _menuIcon(Icons.lock_reset),
              title: const Text('Change password'),
              subtitle: const Text('Requires your current password'),
              trailing: const Icon(Icons.chevron_right,
                  color: AppColors.textSecondary),
              onTap: _changePassword,
            ),
            const Divider(height: 1),
            ListTile(
              leading: _menuIcon(Icons.notifications_none),
              title: const Text('Notifications'),
              subtitle: const Text('Status updates on your reports'),
              trailing: const Icon(Icons.chevron_right,
                  color: AppColors.textSecondary),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const NotificationsScreen(),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 14),

          // -------------------------------------------------- about
          _menuCard([
            ListTile(
              leading: _menuIcon(Icons.dns_outlined),
              title: const Text('API server'),
              subtitle: const Text(AppConstants.apiBaseUrl),
              trailing: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: AppRadius.chip,
                ),
                child: const Text(
                  'CONNECTED',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: AppColors.success,
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            const ListTile(
              leading: Icon(Icons.info_outline, color: AppColors.textSecondary),
              title: Text('WaterWatch'),
              subtitle: Text('v1.0.0 · Community Water Problem Mapping'),
            ),
          ]),
          const SizedBox(height: 18),

          // -------------------------------------------------- logout
          OutlinedButton.icon(
            onPressed: _logout,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              side: const BorderSide(color: AppColors.error, width: 1.4),
            ),
            icon: const Icon(Icons.logout, size: 18),
            label: const Text('Log out'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  String _dateLabel(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      return '${d.day} ${months[d.month - 1]} ${d.year}';
    } catch (_) {
      return iso;
    }
  }

  Widget _stat(String value, String label, Color color, IconData icon) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(height: 5),
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(label, style: AppText.caption),
        ],
      ),
    );
  }

  Widget _sep() => Container(
        width: 1,
        height: 36,
        color: AppColors.divider,
        margin: const EdgeInsets.symmetric(horizontal: 2),
      );

  Widget _menuIcon(IconData icon) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: AppColors.primary),
    );
  }

  Widget _menuCard(List<Widget> children) {
    return Container(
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
      child: Column(children: children),
    );
  }
}
