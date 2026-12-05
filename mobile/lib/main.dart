import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/session.dart';
import 'core/theme.dart';
import 'screens/splash_screen.dart';

/// App entry point: providers, theme, splash -> auth flow.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WaterWatchApp());
}

class WaterWatchApp extends StatelessWidget {
  const WaterWatchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => SessionManager()..restore(),
      child: MaterialApp(
        title: 'WaterWatch',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        home: const SplashScreen(),
      ),
    );
  }
}
