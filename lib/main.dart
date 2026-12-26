import 'package:material_ui/material_ui.dart';

import 'screens/home_shell.dart';
import 'services/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appState = AppState();
  await appState.init();
  runApp(EmoncmsApp(appState: appState));
}

class EmoncmsApp extends StatelessWidget {
  const EmoncmsApp({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF3399FF);

    final darkScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
      surface: const Color(0xFF12161C),
    );
    final lightScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
    );

    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        return MaterialApp(
          title: 'Emoncms',
          debugShowCheckedModeBanner: false,
          themeMode: appState.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: lightScheme,
            appBarTheme: const AppBarTheme(centerTitle: false),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: darkScheme,
            scaffoldBackgroundColor: const Color(0xFF12161C),
            cardTheme: CardThemeData(
              color: const Color(0xFF1C232D),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF1C232D),
              centerTitle: false,
              elevation: 0,
            ),
          ),
          home: HomeShell(appState: appState),
        );
      },
    );
  }
}
