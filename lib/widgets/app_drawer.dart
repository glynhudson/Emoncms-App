import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import 'account_avatar.dart';
import 'menu_order_sheet.dart';

/// Modern Material 3 left-hand hamburger navigation drawer with account switcher.
class AppDrawer extends StatelessWidget {
  const AppDrawer({
    super.key,
    required this.appState,
    required this.onSelectDestination,
  });

  final AppState appState;
  final ValueChanged<AppDestination> onSelectDestination;

  NavigationDrawerDestination _buildAppsDashboardsDestination(AppDestination dest) {
    return switch (dest) {
      AppDestination.myElectric => const NavigationDrawerDestination(
          icon: Icon(Icons.electric_bolt_outlined),
          selectedIcon: Icon(Icons.electric_bolt),
          label: Text('My Electric'),
        ),
      AppDestination.myElectricFlow => const NavigationDrawerDestination(
          icon: Icon(Icons.solar_power_outlined),
          selectedIcon: Icon(Icons.solar_power),
          label: Text('My Electric Flow'),
        ),
      AppDestination.myHeatpump => const NavigationDrawerDestination(
          icon: Icon(Icons.heat_pump_outlined),
          selectedIcon: Icon(Icons.heat_pump),
          label: Text('My Heatpump'),
        ),
      AppDestination.apps => NavigationDrawerDestination(
          icon: const Icon(Icons.apps_outlined),
          selectedIcon: const Icon(Icons.apps),
          label: Text(
            appState.apps.isEmpty ? 'All Apps' : 'All Apps (${appState.apps.length})',
          ),
        ),
      AppDestination.dashboards => NavigationDrawerDestination(
          icon: const Icon(Icons.dashboard_outlined),
          selectedIcon: const Icon(Icons.dashboard),
          label: Text(
            appState.dashboards.isEmpty
                ? 'Dashboards'
                : 'Dashboards (${appState.dashboards.length})',
          ),
        ),
      _ => NavigationDrawerDestination(
          icon: Icon(appsDashboardsIcon(dest)),
          label: Text(appsDashboardsLabel(dest)),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = appState.activeAccount;
    final orderedAppsAndDashboards = appState.appsDashboardsOrder;
    final drawerDestinations = <AppDestination>[
      ...orderedAppsAndDashboards,
      AppDestination.allFeeds,
      AppDestination.savedGraphs,
      AppDestination.accounts,
      AppDestination.settings,
    ];
    final selectedIndex = drawerDestinations.indexOf(appState.destination);

    return NavigationDrawer(
      selectedIndex: selectedIndex >= 0 ? selectedIndex : 0,
      onDestinationSelected: (index) {
        Navigator.of(context).pop();
        if (index >= 0 && index < drawerDestinations.length) {
          onSelectDestination(drawerDestinations[index]);
        }
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/images/emoncms_logo.png',
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFF3399FF).withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.bolt_rounded,
                          color: Color(0xFF3399FF),
                          size: 26,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Emoncms',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: active?.id,
                  isDense: true,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Active Account',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  items: appState.accounts
                      .map((a) => DropdownMenuItem(
                            value: a.id,
                            child: Row(
                              children: [
                                AccountAvatar(
                                  account: a,
                                  size: 26,
                                  useBoltDefault: true,
                                  showGravatar: appState.gravatarEnabled,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(a.name, overflow: TextOverflow.ellipsis),
                                ),
                              ],
                            ),
                          ))
                      .toList(),
                  onChanged: (id) {
                    if (id != null) {
                      appState.selectAccount(id);
                    }
                  },
                ),
              ] else if (active != null) ...[
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    Navigator.of(context).pop();
                    onSelectDestination(AppDestination.accounts);
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Active Account',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Row(
                      children: [
                        AccountAvatar(
                          account: active,
                          size: 26,
                          useBoltDefault: true,
                          showGravatar: appState.gravatarEnabled,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            active.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const Divider(indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 4, 12, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'APPS & DASHBOARDS',
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 1.1,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(
                  Icons.swap_vert,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                tooltip: 'Customize menu order',
                visualDensity: VisualDensity.compact,
                onPressed: () => showMenuOrderSheet(context, appState),
              ),
            ],
          ),
        ),
        ...orderedAppsAndDashboards.map(_buildAppsDashboardsDestination),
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
