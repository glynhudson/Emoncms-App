import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../widgets/app_drawer.dart';
import 'accounts_screen.dart';
import 'feeds_screen.dart';
import 'my_electric_flow_screen.dart';
import 'my_electric_screen.dart';
import 'my_heatpump_screen.dart';
import 'settings_screen.dart';

class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.appState});

  final AppState appState;

  String get _title => switch (appState.destination) {
        AppDestination.myElectric => 'My Electric',
        AppDestination.myElectricFlow => 'My Electric Flow',
        AppDestination.myHeatpump => 'My Heatpump',
        AppDestination.allFeeds => 'All Feeds',
        AppDestination.accounts => 'Accounts & Setup',
        AppDestination.settings => 'Settings',
      };

  Widget _buildBody() => switch (appState.destination) {
        AppDestination.myElectric => MyElectricScreen(appState: appState),
        AppDestination.myElectricFlow => MyElectricFlowScreen(appState: appState),
        AppDestination.myHeatpump => MyHeatpumpScreen(appState: appState),
        AppDestination.allFeeds => FeedsScreen(appState: appState),
        AppDestination.accounts => AccountsScreen(appState: appState),
        AppDestination.settings => SettingsScreen(appState: appState),
      };

  @override
  Widget build(BuildContext context) {
    final account = appState.activeAccount;
    return Scaffold(
      appBar: AppBar(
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
          if (account != null &&
              account.isConfigured &&
              appState.destination != AppDestination.settings)
            IconButton(
              icon: appState.loadingFeeds
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
              tooltip: 'Refresh feeds',
              onPressed: appState.loadingFeeds ? null : appState.refreshFeeds,
            ),
        ],
      ),
      drawer: AppDrawer(
        appState: appState,
        onSelectDestination: appState.setDestination,
      ),
      body: _buildBody(),
    );
  }
}
