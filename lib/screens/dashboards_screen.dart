import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/app_state.dart';
import '../services/emoncms_api.dart';
import '../widgets/emoncms_web_view.dart';
import '../widgets/full_screen_overlay.dart';
import '../widgets/stat_card.dart';

/// Lists all Emoncms Dashboards in the account and opens any dashboard in a WebView.
class DashboardsScreen extends StatelessWidget {
  const DashboardsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final account = appState.activeAccount;
    if (account == null || !account.isConfigured) {
      return NoAccountNotice(
        onConfigure: () => appState.setDestination(AppDestination.accounts),
      );
    }

    final dashboards = appState.dashboards;

    return RefreshIndicator(
      onRefresh: appState.refreshFeeds,
      child: appState.loadingFeeds && dashboards.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : dashboards.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(28),
                  children: [
                    const SizedBox(height: 60),
                    Icon(
                      Icons.dashboard_outlined,
                      size: 56,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No Dashboards Found',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Create a dashboard in Emoncms on the web and pull down to refresh.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(14),
                  itemCount: dashboards.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final dash = dashboards[index];
                    return Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF3399FF).withValues(alpha: 0.16),
                          child: const Icon(
                            Icons.dashboard_rounded,
                            color: Color(0xFF3399FF),
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                dash.name,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (dash.isMain)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF3399FF).withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Main',
                                  style: TextStyle(fontSize: 11, color: Color(0xFF3399FF)),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          dash.description.isNotEmpty
                              ? dash.description
                              : 'Dashboard #${dash.id}${dash.isPublic ? ' • Public' : ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          final url = EmoncmsApi.buildDashboardViewUrl(account, dash);
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => DashboardWebViewScreen(
                                appState: appState,
                                title: dash.name,
                                url: url,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
    );
  }
}

class DashboardWebViewScreen extends StatefulWidget {
  const DashboardWebViewScreen({
    super.key,
    required this.appState,
    required this.title,
    required this.url,
  });

  final AppState appState;
  final String title;
  final Uri url;

  @override
  State<DashboardWebViewScreen> createState() => _DashboardWebViewScreenState();
}

class _DashboardWebViewScreenState extends State<DashboardWebViewScreen> {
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
                      tooltip: 'Reload dashboard',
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
