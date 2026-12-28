import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/emoncms_extras.dart';
import '../services/app_state.dart';
import '../services/emoncms_api.dart';
import '../widgets/emoncms_web_view.dart';
import '../widgets/stat_card.dart';

/// Displays an Emoncms web app (such as MyHeatpump or MyElectricFlow) inside a WebView,
/// e.g. `https://emoncms.org/app/view?name=MyHeatpump&readkey=YOUR_KEY`
class EmoncmsAppWebViewScreen extends StatefulWidget {
  const EmoncmsAppWebViewScreen({
    super.key,
    required this.appState,
    required this.appType,
    required this.defaultAppName,
  });

  final AppState appState;

  /// Canonical Emoncms app slug, e.g. 'myheatpump' or 'myelectricflow'.
  final String appType;

  /// Default app name fallback, e.g. 'MyHeatpump' or 'MyElectricFlow'.
  final String defaultAppName;

  @override
  State<EmoncmsAppWebViewScreen> createState() => _EmoncmsAppWebViewScreenState();
}

class _EmoncmsAppWebViewScreenState extends State<EmoncmsAppWebViewScreen> {
  String? _selectedAppName;
  WebViewController? _webController;

  List<EmoncmsAppEntry> _matchingApps() {
    final target = widget.appType.toLowerCase();
    return widget.appState.apps.where((a) {
      final slug = a.app.toLowerCase().replaceAll(' ', '');
      final name = a.name.toLowerCase().replaceAll(' ', '');
      return slug == target || name.contains(target);
    }).toList();
  }

  String _resolvedAppName() {
    if (_selectedAppName != null && _selectedAppName!.trim().isNotEmpty) {
      return _selectedAppName!.trim();
    }
    final matches = _matchingApps();
    if (matches.isNotEmpty) {
      return matches.first.name;
    }
    return widget.defaultAppName;
  }

  Future<void> _pickOrEnterAppName() async {
    final allApps = widget.appState.apps;
    final current = _resolvedAppName();
    final ctrl = TextEditingController(text: current);

    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Select Emoncms App',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            if (allApps.isNotEmpty) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: allApps.length,
                  itemBuilder: (_, i) {
                    final item = allApps[i];
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.web_asset_outlined),
                      title: Text(item.name),
                      subtitle: Text(item.app),
                      trailing: item.name == current
                          ? const Icon(Icons.check, color: Color(0xFF3399FF))
                          : null,
                      onTap: () => Navigator.pop(ctx, item.name),
                    );
                  },
                ),
              ),
              const Divider(height: 20),
            ],
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Custom App Name',
                hintText: 'e.g. MyHeatpump or MyElectricFlow',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                child: const Text('Load App'),
              ),
            ),
          ],
        ),
      ),
    );

    ctrl.dispose();
    if (chosen != null && chosen.isNotEmpty && mounted) {
      setState(() => _selectedAppName = chosen);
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

    final matches = _matchingApps();
    final appName = _resolvedAppName();
    final url = EmoncmsApi.buildAppViewUrl(account, appName);

    return Column(
      children: [
        if (!widget.appState.isFullScreen)
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  if (matches.length > 1)
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: matches
                              .map((m) => Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(m.name),
                                      selected: m.name == appName,
                                      visualDensity: VisualDensity.compact,
                                      onSelected: (_) =>
                                          setState(() => _selectedAppName = m.name),
                                    ),
                                  ))
                              .toList(),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: Text(
                        '$appName • ${account.normalizedHost}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: 'Choose Emoncms app name',
                    visualDensity: VisualDensity.compact,
                    onPressed: _pickOrEnterAppName,
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 18),
                    tooltip: 'Reload WebView',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _webController?.reload(),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: EmoncmsWebView(
            url: url,
            onControllerReady: (c) => _webController = c,
          ),
        ),
      ],
    );
  }
}
