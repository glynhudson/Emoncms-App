import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/emoncms_extras.dart';
import '../services/app_state.dart';
import '../services/emoncms_api.dart';
import '../widgets/emoncms_web_view.dart';
import '../widgets/full_screen_overlay.dart';
import '../widgets/stat_card.dart';

/// Lists all Emoncms Apps in the active account (/app/list.json) and opens any
/// app inside an embedded WebView without the Emoncms site header bar.
class AppsScreen extends StatefulWidget {
  const AppsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<AppsScreen> createState() => _AppsScreenState();
}

class _AppsScreenState extends State<AppsScreen> {
  String _search = '';

  IconData _iconForAppType(String appType) {
    final slug = appType.toLowerCase();
    if (slug.contains('heatpump') || slug.contains('heat')) {
      return Icons.heat_pump_rounded;
    }
    if (slug.contains('solar') || slug.contains('flow') || slug.contains('pv')) {
      return Icons.solar_power_rounded;
    }
    if (slug.contains('electric')) {
      return Icons.electric_bolt_rounded;
    }
    if (slug.contains('ev') || slug.contains('charge') || slug.contains('car')) {
      return Icons.ev_station_rounded;
    }
    if (slug.contains('battery') || slug.contains('storage')) {
      return Icons.battery_charging_full_rounded;
    }
    if (slug.contains('time') || slug.contains('tariff')) {
      return Icons.schedule_rounded;
    }
    return Icons.apps_rounded;
  }

  Color _colorForAppType(String appType) {
    final slug = appType.toLowerCase();
    if (slug.contains('heatpump') || slug.contains('heat')) {
      return const Color(0xFFF97316);
    }
    if (slug.contains('solar') || slug.contains('flow') || slug.contains('pv')) {
      return const Color(0xFFFACC15);
    }
    if (slug.contains('ev') || slug.contains('charge') || slug.contains('battery')) {
      return const Color(0xFF4ADE80);
    }
    return const Color(0xFF3399FF);
  }

  void _openApp(BuildContext context, String appName) {
    final account = widget.appState.activeAccount;
    if (account == null) return;
    final url = EmoncmsApi.buildAppViewUrl(account, appName);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EmoncmsSingleAppWebViewPage(
          appState: widget.appState,
          title: appName,
          url: url,
        ),
      ),
    );
  }

  Future<void> _promptCustomAppName(BuildContext context) async {
    final ctrl = TextEditingController();
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open Emoncms App'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'App Name',
            hintText: 'e.g. MySolar, MyHeatpump, MyElectricFlow',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (chosen != null && chosen.isNotEmpty && context.mounted) {
      _openApp(context, chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.appState.activeAccount;
    if (account == null || !account.isConfigured) {
      return NoAccountNotice(
        onConfigure: () => widget.appState.setDestination(AppDestination.accounts),
      );
    }

    final apps = widget.appState.apps;
    final filtered = apps.where((a) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return a.name.toLowerCase().contains(q) || a.app.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      body: Column(
        children: [
          if (apps.length > 4)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search ${apps.length} Emoncms apps...',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: _search.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() => _search = ''),
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: widget.appState.refreshFeeds,
              child: widget.appState.loadingFeeds && apps.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.all(28),
                          children: [
                            const SizedBox(height: 60),
                            Icon(
                              Icons.apps_outlined,
                              size: 56,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              apps.isEmpty ? 'No Emoncms Apps Found' : 'No Matching Apps',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Configure an app in Emoncms on the web and pull down to refresh, or open any app by name below.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 88),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final EmoncmsAppEntry entry = filtered[index];
                            final color = _colorForAppType(entry.app);
                            return Card(
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                leading: CircleAvatar(
                                  backgroundColor: color.withValues(alpha: 0.16),
                                  child: Icon(_iconForAppType(entry.app), color: color),
                                ),
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        entry.name,
                                        style: const TextStyle(fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    if (entry.isPublic)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF3399FF).withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Text(
                                          'Public',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF3399FF),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                subtitle: Text(
                                  entry.app.isNotEmpty
                                      ? '${entry.app} • ${account.normalizedHost}'
                                      : account.normalizedHost,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _openApp(context, entry.name),
                              ),
                            );
                          },
                        ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _promptCustomAppName(context),
        icon: const Icon(Icons.open_in_browser),
        label: const Text('Open App by Name'),
      ),
    );
  }
}

/// Full-screen embedded WebView page for any selected Emoncms App.
class EmoncmsSingleAppWebViewPage extends StatefulWidget {
  const EmoncmsSingleAppWebViewPage({
    super.key,
    required this.appState,
    required this.title,
    required this.url,
  });

  final AppState appState;
  final String title;
  final Uri url;

  @override
  State<EmoncmsSingleAppWebViewPage> createState() => _EmoncmsSingleAppWebViewPageState();
}

class _EmoncmsSingleAppWebViewPageState extends State<EmoncmsSingleAppWebViewPage> {
  WebViewController? _controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final isFull = widget.appState.isFullScreen;
        return Scaffold(
          appBar: isFull
              ? null
              : AppBar(
                  title: Text(widget.title),
                  actions: [
                    FullScreenToggleButton(appState: widget.appState),
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      tooltip: 'Reload app',
                      onPressed: () => _controller?.reload(),
                    ),
                  ],
                ),
          body: FullScreenExitOverlay(
            appState: widget.appState,
            interceptBack: true,
            child: EmoncmsWebView(
              url: widget.url,
              onControllerReady: (c) => _controller = c,
            ),
          ),
        );
      },
    );
  }
}
