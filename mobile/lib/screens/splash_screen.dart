import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../services/auth_service.dart';
import 'home/home_shell.dart';
import 'welcome_screen.dart';

/// Shows the brand while the saved session is restored, then routes:
/// logged in -> home shell, otherwise -> welcome screen.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  late final Future<void> _ready;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    final session = context.read<SessionManager>();
    _ready = Future.wait([
      // Restore the saved session, then immediately ask the server whether
      // the token is still good (runs in parallel with the brand delay). A
      // rejected token is dropped by ApiClient/SessionManager, so routing
      // lands straight on the welcome screen instead of erroring on Home.
      session.restore().then((_) => _verifySession(session)),
      Future<void>.delayed(const Duration(milliseconds: 1200)),
    ]);
  }

  /// Best-effort check of the restored token via GET /auth/me.
  Future<void> _verifySession(SessionManager session) async {
    if (!session.isLoggedIn) return; // no saved session - nothing to check
    try {
      await AuthService(ApiClient.instance)
          .me()
          .timeout(const Duration(seconds: 10));
    } on ApiException {
      // 401 already wiped the session; other API errors are left for Home.
    } on TimeoutException {
      // Backend waking up / offline - don't block the splash, Home waits.
    } catch (_) {
      // Never let session verification break startup routing.
    }
  }

  Future<void> _decide(SessionManager session) async {
    await _ready;
    if (!mounted || _navigated) return;
    _navigated = true;
    final target = session.isLoggedIn ? const HomeShell() : const WelcomeScreen();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => target),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionManager>();
    // Kick off routing once the restore future settles.
    _decide(session);

    return Scaffold(
      backgroundColor: AppColors.primary,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28),
              ),
              child: const Icon(Icons.water_drop,
                  size: 64, color: AppColors.primary),
            ),
            const SizedBox(height: 20),
            const Text(
              'WaterWatch',
              style: TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Community Water Problem Mapping',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 32),
            const CircularProgressIndicator(color: Colors.white),
          ],
        ),
      ),
    );
  }
}
