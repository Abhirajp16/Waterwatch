import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../map/map_screen.dart';
import '../my_reports/my_reports_screen.dart';
import '../notifications/notifications_screen.dart';
import '../profile/profile_screen.dart';
import '../report/report_form_screen.dart';
import '../welcome_screen.dart';
import 'home_screen.dart';

/// App shell with the 5-tab bottom navigation bar.
/// Tab bodies: Home (Stage 3), Map + Report (Stage 4), My Reports
/// (Stage 5), Profile (Stage 6).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  bool _redirecting = false;

  static const _titles = ['WaterWatch', 'Problem Map', 'Report', 'My Reports', 'Profile'];

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionManager>();

    // The session was invalidated by the server (401) or logged out from
    // elsewhere - leave for the welcome screen instead of showing errors.
    if (!session.isLoggedIn) {
      if (!_redirecting) {
        _redirecting = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final messenger = ScaffoldMessenger.of(context);
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute<void>(builder: (_) => const WelcomeScreen()),
            (route) => false,
          );
          messenger
            ..clearSnackBars()
            ..showSnackBar(
              const SnackBar(
                content: Text('Your session has expired. Please log in again.'),
              ),
            );
        });
      }
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_index]),
        actions: [
          IconButton(
            icon: const Icon(Icons.notifications_none),
            tooltip: 'Notifications',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const NotificationsScreen(),
              ),
            ),
          ),
          if (session.user != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: CircleAvatar(
                radius: 15,
                backgroundColor: Colors.white,
                child: Text(
                  session.user!.initials,
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary),
                ),
              ),
            ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: [
          HomeScreen(onNavigate: (i) => setState(() => _index = i)),
          const MapScreen(),
          const ReportFormScreen(),
          MyReportsScreen(onNavigate: (i) => setState(() => _index = i)),
          const ProfileScreen(),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_outlined), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.map_outlined), label: 'Map'),
          BottomNavigationBarItem(
              icon: Icon(Icons.add_circle_outline), label: 'Report'),
          BottomNavigationBarItem(icon: Icon(Icons.list_alt), label: 'My Reports'),
          BottomNavigationBarItem(icon: Icon(Icons.person_outline), label: 'Profile'),
        ],
      ),
    );
  }
}

