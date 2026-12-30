import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';

/// Human-readable display label for items in the Apps & Dashboards burger menu section.
String appsDashboardsLabel(AppDestination dest) => switch (dest) {
      AppDestination.myElectric => 'My Electric',
      AppDestination.myElectricFlow => 'My Electric Flow',
      AppDestination.myHeatpump => 'My Heatpump',
      AppDestination.apps => 'All Apps',
      AppDestination.dashboards => 'Dashboards',
      AppDestination.allFeeds => 'All Feeds',
      AppDestination.savedGraphs => 'Saved Graphs',
      AppDestination.accounts => 'Accounts & Setup',
      AppDestination.settings => 'Settings',
    };

IconData appsDashboardsIcon(AppDestination dest) => switch (dest) {
      AppDestination.myElectric => Icons.electric_bolt_outlined,
      AppDestination.myElectricFlow => Icons.solar_power_outlined,
      AppDestination.myHeatpump => Icons.heat_pump_outlined,
      AppDestination.apps => Icons.apps_outlined,
      AppDestination.dashboards => Icons.dashboard_outlined,
      AppDestination.allFeeds => Icons.show_chart_outlined,
      AppDestination.savedGraphs => Icons.auto_graph_outlined,
      AppDestination.accounts => Icons.dns_outlined,
      AppDestination.settings => Icons.settings_outlined,
    };

Future<void> showMenuOrderSheet(BuildContext context, AppState appState) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => MenuOrderSheet(appState: appState),
  );
}

/// Interactive drag-and-drop & button-accessible sheet for customizing the order
/// of Apps & Dashboards in the burger menu. The first item is always the startup screen.
class MenuOrderSheet extends StatelessWidget {
  const MenuOrderSheet({super.key, required this.appState});

  final AppState appState;

  bool _isDefaultOrder(List<AppDestination> current) {
    const def = AppState.defaultAppsDashboardsOrder;
    if (current.length != def.length) return false;
    for (var i = 0; i < def.length; i++) {
      if (current[i] != def[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final order = appState.appsDashboardsOrder;
          final isDefault = _isDefaultOrder(order);
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Customize Menu Order',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: isDefault ? null : appState.resetAppsDashboardsOrder,
                      child: const Text('Reset'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Drag items or use the arrows to reorder Apps & Dashboards. '
                  'The top item opens automatically when the app starts.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    itemCount: order.length,
                    onReorderItem: appState.reorderAppsDashboards,
                    itemBuilder: (context, index) {
                      final dest = order[index];
                      final isFirst = index == 0;
                      final isLast = index == order.length - 1;
                      return Card(
                        key: ValueKey('menu_order_${dest.name}'),
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: isFirst
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
                            width: isFirst ? 1.5 : 1,
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
                          leading: Icon(
                            appsDashboardsIcon(dest),
                            color: isFirst ? theme.colorScheme.primary : null,
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  appsDashboardsLabel(dest),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              if (isFirst) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Startup',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.arrow_upward, size: 18),
                                tooltip: 'Move ${appsDashboardsLabel(dest)} up',
                                visualDensity: VisualDensity.compact,
                                onPressed: isFirst
                                    ? null
                                    : () => appState.reorderAppsDashboards(index, index - 1),
                              ),
                              IconButton(
                                icon: const Icon(Icons.arrow_downward, size: 18),
                                tooltip: 'Move ${appsDashboardsLabel(dest)} down',
                                visualDensity: VisualDensity.compact,
                                onPressed: isLast
                                    ? null
                                    : () => appState.reorderAppsDashboards(index, index + 1),
                              ),
                              ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                  child: Icon(Icons.drag_handle),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
