import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';

/// Modern Material 3 left-hand hamburger navigation drawer with account switcher.
class AppDrawer extends StatelessWidget {
  const AppDrawer({
    super.key,
    required this.appState,
    required this.onSelectDestination,
  });

  final AppState appState;
  final ValueChanged<AppDestination> onSelectDestination;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = appState.activeAccount;
    final selectedIndex = AppDestination.values.indexOf(appState.destination);

    return NavigationDrawer(
      selectedIndex: selectedIndex,
      onDestinationSelected: (index) {
        Navigator.of(context).pop();
        onSelectDestination(AppDestination.values[index]);
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFF3399FF).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      color: Color(0xFF3399FF),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Emoncms',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          active != null ? active.normalizedHost : 'No server configured',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (appState.accounts.length > 1) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: active?.id,
                  isDense: true,
                  decoration: InputDecoration(
                    labelText: 'Active Account',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  items: appState.accounts
                      .map((a) => DropdownMenuItem(
                            value: a.id,
                            child: Text(a.name, overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (id) {
                    if (id != null) {
                      appState.selectAccount(id);
                    }
                  },
                ),
              ],
            ],
          ),
        ),
        const Divider(indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 10, 16, 6),
          child: Text(
            'APPS & DASHBOARDS',
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 1.1,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.electric_bolt_outlined),
          selectedIcon: Icon(Icons.electric_bolt),
          label: Text('My Electric'),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.apps_outlined),
          selectedIcon: const Icon(Icons.apps),
          label: Text(
            appState.apps.isEmpty ? 'All Apps' : 'All Apps (${appState.apps.length})',
          ),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.solar_power_outlined),
          selectedIcon: Icon(Icons.solar_power),
          label: Text('My Electric Flow'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.heat_pump_outlined),
          selectedIcon: Icon(Icons.heat_pump),
          label: Text('My Heatpump'),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.dashboard_outlined),
          selectedIcon: const Icon(Icons.dashboard),
          label: Text(
            appState.dashboards.isEmpty
                ? 'Dashboards'
                : 'Dashboards (${appState.dashboards.length})',
          ),
        ),
        const Divider(indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 10, 16, 6),
          child: Text(
            'FEEDS & GRAPHS',
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 1.1,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.show_chart_outlined),
          selectedIcon: const Icon(Icons.show_chart),
          label: Text(
            appState.feeds.isEmpty ? 'All Feeds' : 'All Feeds (${appState.feeds.length})',
          ),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.auto_graph_outlined),
          selectedIcon: const Icon(Icons.auto_graph),
          label: Text(
            appState.savedGraphs.isEmpty
                ? 'Saved Graphs'
                : 'Saved Graphs (${appState.savedGraphs.length})',
          ),
        ),
        const Divider(indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 10, 16, 6),
          child: Text(
            'CONFIGURATION',
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 1.1,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.dns_outlined),
          selectedIcon: Icon(Icons.dns),
          label: Text('Accounts & Setup'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: Text('Settings'),
        ),
      ],
    );
  }
}
