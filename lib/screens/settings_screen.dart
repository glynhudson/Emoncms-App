import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../widgets/full_screen_overlay.dart';
import '../widgets/menu_order_sheet.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.reorder_outlined),
                title: const Text('Menu Order & Startup Screen'),
                subtitle: Text(
                  'Opens first to: ${appsDashboardsLabel(appState.initialDestination)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showMenuOrderSheet(context, appState),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.fullscreen_outlined),
                title: const Text('Full Screen View'),
                subtitle: const Text('Hide bars, keep screen on, swipe down from top to exit'),
                value: appState.isFullScreen,
                onChanged: (enabled) {
                  if (enabled) {
                    showFullScreenEnabledMessage(context);
                  }
                  appState.setFullScreen(enabled);
                },
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.screen_lock_portrait_outlined),
                title: const Text('Keep Screen On'),
                subtitle: Text(
                  appState.isFullScreen && !appState.keepScreenOn
                      ? 'Automatically active while in Full Screen View'
                      : 'Prevent screen sleep while viewing live dashboards',
                ),
                value: appState.keepScreenOn,
                onChanged: appState.setKeepScreenOn,
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.label_outlined),
                title: const Text('Show Feed Tag on Graphs'),
                subtitle: const Text('Display feed tag next to feed name in graph legend & tooltip'),
                value: appState.showFeedTagOnGraphs,
                onChanged: appState.setShowFeedTagOnGraphs,
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.account_circle_outlined),
                title: const Text('Show Gravatar Avatars'),
                subtitle: const Text('Load account avatars from gravatar.com using SHA-256 email hash'),
                value: appState.gravatarEnabled,
                onChanged: appState.setGravatarEnabled,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.refresh_outlined),
                title: const Text('Auto-Refresh Interval'),
                subtitle: Text(
                  appState.refreshSeconds == 0
                      ? 'Manual refresh only'
                      : 'Every ${appState.refreshSeconds} seconds',
                ),
                trailing: DropdownButton<int>(
                  value: appState.refreshSeconds,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 5, child: Text('5s')),
                    DropdownMenuItem(value: 10, child: Text('10s')),
                    DropdownMenuItem(value: 30, child: Text('30s')),
                    DropdownMenuItem(value: 60, child: Text('60s')),
                    DropdownMenuItem(value: 0, child: Text('Off')),
                  ],
                  onChanged: (v) {
                    if (v != null) appState.setRefreshSeconds(v);
                  },
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('Theme'),
                trailing: DropdownButton<ThemeMode>(
                  value: appState.themeMode,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark')),
                    DropdownMenuItem(value: ThemeMode.light, child: Text('Light')),
                    DropdownMenuItem(value: ThemeMode.system, child: Text('System')),
                  ],
                  onChanged: (v) {
                    if (v != null) appState.setThemeMode(v);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Card(
          child: ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Emoncms App'),
            subtitle: Text('Version 3.5.0 (212) • OpenEnergyMonitor\nCross-platform Flutter (Android & iOS)'),
            isThreeLine: true,
          ),
        ),
      ],
    );
  }
}
