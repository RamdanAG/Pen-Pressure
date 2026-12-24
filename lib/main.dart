import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/main_studio_page.dart';
import 'screens/settings_page.dart';
import 'screens/sound_library_page.dart';
import 'services/settings_db.dart';
import 'state/studio_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    SettingsDb.ensureInitialized();
  } catch (e) {
    debugPrint('SQLite FFI init warning: $e');
  }

  final controller = StudioController();
  try {
    await controller.initialize();
  } catch (e) {
    debugPrint('Controller init warning: $e');
  }

  runApp(
    ChangeNotifierProvider<StudioController>.value(
      value: controller,
      child: const PressurePlayApp(),
    ),
  );
}

class PressurePlayApp extends StatelessWidget {
  const PressurePlayApp({super.key});

  @override
  Widget build(BuildContext context) {
    final darkMode = context.select<StudioController, bool>(
      (c) => c.settings.darkMode,
    );

    return MaterialApp(
      title: 'PressurePlay',
      debugShowCheckedModeBanner: false,
      themeMode: darkMode ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF6C63FF),
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF6C63FF),
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101218),
      ),
      home: const _HomeShell(),
    );
  }
}

class _HomeShell extends StatefulWidget {
  const _HomeShell();

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  int _selectedIndex = 0;

  static const _pages = [
    MainStudioPage(),
    SoundLibraryPage(),
    SettingsPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
            labelType: NavigationRailLabelType.all,
            leading: const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Icon(Icons.waves_rounded, size: 30),
            ),
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.tune_rounded),
                label: Text('Studio'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.library_music_rounded),
                label: Text('Library'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.settings_rounded),
                label: Text('Settings'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: IndexedStack(
              index: _selectedIndex,
              children: _pages,
            ),
          ),
        ],
      ),
    );
  }
}
