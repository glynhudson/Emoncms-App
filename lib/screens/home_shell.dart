import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../widgets/app_drawer.dart';
import '../widgets/full_screen_overlay.dart';
import 'accounts_screen.dart';
import 'apps_screen.dart';
import 'dashboards_screen.dart';
import 'emoncms_app_webview_screen.dart';
import 'feeds_screen.dart';
import 'my_electric_screen.dart';
import 'saved_graphs_screen.dart';
import 'settings_screen.dart';

class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.appState});

  final AppState appState;

  String get _title => switch (appState.destination) {
        AppDestination.myElectric => 'My Electric',
        AppDestination.apps => 'Emoncms Apps',
        AppDestination.myElectricFlow => 'My Electric Flow',
        AppDestination.myHeatpump => 'My Heatpump',
        AppDestination.dashboards => 'Dashboards',
        AppDestination.allFeeds => 'All Feeds',
        AppDestination.savedGraphs => 'Saved Graphs',
        AppDestination.accounts => 'Accounts & Setup',
        AppDestination.settings => 'Settings',
      };

  Widget _buildBody() => switch (appState.destination) {
        AppDestination.myElectric => MyElectricScreen(appState: appState),
        AppDestination.apps => AppsScreen(appState: appState),
        AppDestination.myElectricFlow => EmoncmsAppWebViewScreen(
            key: const ValueKey('app_myelectricflow'),
            appState: appState,
            appType: 'myelectricflow',
            defaultAppName: 'MyElectricFlow',
          ),
        AppDestination.myHeatpump => EmoncmsAppWebViewScreen(
            key: const ValueKey('app_myheatpump'),
            appState: appState,
            appType: 'myheatpump',
            defaultAppName: 'MyHeatpump',
          ),
        AppDestination.dashboards => DashboardsScreen(appState: appState),
        AppDestination.allFeeds => FeedsScreen(appState: appState),
        AppDestination.savedGraphs => SavedGraphsScreen(appState: appState),
        AppDestination.accounts => AccountsScreen(appState: appState),
        AppDestination.settings => SettingsScreen(appState: appState),
      };

  @override
  Widget build(BuildContext context) {
    final account = appState.activeAccount;
    final isFullScreen = appState.isFullScreen;
    final showFullScreenAction = appState.destination != AppDestination.accounts &&
        appState.destination != AppDestination.settings;

    return Scaffold(
      appBar: isFullScreen
          ? null
          : AppBar(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_title),
                  if (account != null &&
                      appState.destination != AppDestination.accounts &&
                      appState.destination != AppDestination.settings)
                    Text(
                      account.name,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                ],
              ),
              actions: [
                if (showFullScreenAction) FullScreenToggleButton(appState: appState),
                if (account != null &&
                    account.isConfigured &&
                    appState.destination != AppDestination.settings &&
                    appState.destination != AppDestination.myElectricFlow &&
                    appState.destination != AppDestination.myHeatpump)
                  IconButton(
                    icon: appState.loadingFeeds
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    tooltip: 'Refresh data',
                    onPressed: appState.loadingFeeds ? null : appState.refreshFeeds,
                  ),
              ],
            ),
      drawer: isFullScreen
          ? null
          : AppDrawer(
              appState: appState,
              onSelectDestination: appState.setDestination,
            ),
      body: FullScreenExitOverlay(
        appState: appState,
        interceptBack: true,
        child: _buildBody(),
      ),
    );
  }
}
