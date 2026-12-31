import 'package:material_ui/material_ui.dart';

import '../models/emoncms_extras.dart';
import '../models/emoncms_feed.dart';
import '../services/app_state.dart';
import '../services/emoncms_api.dart';
import '../widgets/stat_card.dart';
import '../widgets/write_access_dialog.dart';
import 'feed_graph_screen.dart';

enum _SavedGraphCardAction { rename, delete }

/// Displays all Emoncms Saved Graphs (/graph/getall.json), opens them in the
/// native grapher, and allows creating, renaming, and deleting saved graphs.
class SavedGraphsScreen extends StatefulWidget {
  const SavedGraphsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<SavedGraphsScreen> createState() => _SavedGraphsScreenState();
}

class _SavedGraphsScreenState extends State<SavedGraphsScreen> {
  String _search = '';

  TimeRangeOption _bestRangeForGraph(EmoncmsSavedGraph graph) {
    final span = graph.savedSpan;
    if (span == null) return kStandardTimeRanges[3]; // 24H default
    var best = kStandardTimeRanges[3];
    var bestDiff = (span - best.duration).abs();
    for (final opt in kStandardTimeRanges) {
      final diff = (span - opt.duration).abs();
      if (diff < bestDiff) {
        best = opt;
        bestDiff = diff;
      }
    }
    return best;
  }

  void _openSavedGraph(BuildContext context, EmoncmsSavedGraph graph) {
    final feedById = {for (final f in widget.appState.feeds) f.id: f};
    final feedsToPlot = <EmoncmsFeed>[];
    final configs = <int, SavedGraphFeed>{};

    for (final savedFeed in graph.feeds) {
      configs[savedFeed.feedId] = savedFeed;
      final existing = feedById[savedFeed.feedId];
      feedsToPlot.add(
        existing ??
            EmoncmsFeed(
              id: savedFeed.feedId,
              name: savedFeed.name,
              tag: savedFeed.tag,
              unit: savedFeed.unit,
              engine: 5,
            ),
      );
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FeedGraphScreen(
          appState: widget.appState,
          initialFeeds: feedsToPlot,
          savedGraph: graph,
          graphTitle: graph.name,
          savedFeedConfigs: configs,
          initialRange: _bestRangeForGraph(graph),
        ),
      ),
    );
  }

  Future<void> _createNewGraph(BuildContext context) async {
    final allFeeds = widget.appState.feeds;
    if (allFeeds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No feeds loaded yet. Pull down to refresh first.')),
      );
      return;
    }

    final picked = await showModalBottomSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final selectedIds = <int>{};
        var query = '';
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final filtered = allFeeds.where((f) {
              if (query.isEmpty) return true;
              final q = query.toLowerCase();
              return f.name.toLowerCase().contains(q) ||
                  f.tag.toLowerCase().contains(q) ||
                  '${f.id}'.contains(q);
            }).toList();
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              maxChildSize: 0.94,
              builder: (_, scrollCtrl) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'New Graph — Select Feeds',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                        FilledButton(
                          onPressed:
                              selectedIds.isEmpty ? null : () => Navigator.pop(ctx, selectedIds),
                          child: Text('Graph (${selectedIds.length})'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Filter feeds by name, tag, or ID...',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setModalState(() => query = v),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollCtrl,
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final f = filtered[i];
                        final checked = selectedIds.contains(f.id);
                        return CheckboxListTile(
                          value: checked,
                          title: Text(f.name),
                          subtitle: Text(
                            '${f.tag.isEmpty ? 'Untagged' : f.tag} • #${f.id} • ${f.formattedValue}',
                          ),
                          onChanged: (v) {
                            setModalState(() {
                              if (v == true) {
                                selectedIds.add(f.id);
                              } else {
                                selectedIds.remove(f.id);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (picked == null || picked.isEmpty || !context.mounted) return;
    final feedsToPlot = allFeeds.where((f) => picked.contains(f.id)).toList();

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FeedGraphScreen(
          appState: widget.appState,
          initialFeeds: feedsToPlot,
        ),
      ),
    );
  }

  Future<void> _renameGraph(BuildContext context, EmoncmsSavedGraph graph) async {
    final hasWrite = await ensureWriteAccess(
      context,
      widget.appState,
      actionDescription: 'rename graphs',
    );
    if (!hasWrite || !context.mounted) return;

    final ctrl = TextEditingController(text: graph.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Graph'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'New Graph Name',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (newName == null || newName.isEmpty || newName == graph.name || !context.mounted) return;
    final account = widget.appState.activeAccount;
    if (account == null) return;

    try {
      await widget.appState.api.updateSavedGraph(
        account,
        graph.id,
        graph.toRenamePayload(newName),
      );
      await widget.appState.refreshFeeds();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Renamed graph to "$newName"')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to rename graph: ${EmoncmsApi.sanitizeErrorMessage(e)}')),
      );
    }
  }

  Future<void> _deleteGraph(BuildContext context, EmoncmsSavedGraph graph) async {
    final hasWrite = await ensureWriteAccess(
      context,
      widget.appState,
      actionDescription: 'delete graphs',
    );
    if (!hasWrite || !context.mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Saved Graph'),
        content: Text('Delete "${graph.name}" from Emoncms? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final account = widget.appState.activeAccount;
    if (account == null) return;

    try {
      await widget.appState.api.deleteSavedGraph(account, graph.id);
      await widget.appState.refreshFeeds();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted "${graph.name}"')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete graph: ${EmoncmsApi.sanitizeErrorMessage(e)}')),
      );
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

    final graphs = widget.appState.savedGraphs;
    final filtered = graphs.where((g) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return g.name.toLowerCase().contains(q) ||
          g.feeds.any((f) => f.name.toLowerCase().contains(q));
    }).toList();

    return Scaffold(
      body: Column(
        children: [
          if (graphs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search ${graphs.length} saved graphs...',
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
              child: widget.appState.loadingFeeds && graphs.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.all(28),
                          children: [
                            const SizedBox(height: 60),
                            Icon(
                              Icons.auto_graph_outlined,
                              size: 56,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              graphs.isEmpty ? 'No Saved Graphs Found' : 'No Matching Saved Graphs',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Tap "New Graph" below to pick feeds and save a graph, or pull down to refresh graphs saved on the web.',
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
                            final graph = filtered[index];
                            return Card(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => _openSavedGraph(context, graph),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(14, 10, 6, 14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.auto_graph_rounded,
                                            color: Color(0xFF3399FF),
                                            size: 20,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              graph.name,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '${graph.feeds.length} ${graph.feeds.length == 1 ? 'feed' : 'feeds'}',
                                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                          PopupMenuButton<_SavedGraphCardAction>(
                                            iconSize: 20,
                                            onSelected: (action) {
                                              switch (action) {
                                                case _SavedGraphCardAction.rename:
                                                  _renameGraph(context, graph);
                                                case _SavedGraphCardAction.delete:
                                                  _deleteGraph(context, graph);
                                              }
                                            },
                                            itemBuilder: (_) => const [
                                              PopupMenuItem(
                                                value: _SavedGraphCardAction.rename,
                                                child: ListTile(
                                                  dense: true,
                                                  contentPadding: EdgeInsets.zero,
                                                  leading: Icon(Icons.drive_file_rename_outline),
                                                  title: Text('Rename'),
                                                ),
                                              ),
                                              PopupMenuItem(
                                                value: _SavedGraphCardAction.delete,
                                                child: ListTile(
                                                  dense: true,
                                                  contentPadding: EdgeInsets.zero,
                                                  leading: Icon(
                                                    Icons.delete_outline,
                                                    color: Colors.redAccent,
                                                  ),
                                                  title: Text(
                                                    'Delete',
                                                    style: TextStyle(color: Colors.redAccent),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: graph.feeds.take(6).map((f) {
                                            final dotColor =
                                                f.parsedColor ?? const Color(0xFF3399FF);
                                            return Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .surfaceContainerHighest
                                                    .withValues(alpha: 0.7),
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 8,
                                                    height: 8,
                                                    decoration: BoxDecoration(
                                                      color: dotColor,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    f.name,
                                                    style: const TextStyle(fontSize: 12),
                                                  ),
                                                ],
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _createNewGraph(context),
        icon: const Icon(Icons.add),
        label: const Text('New Graph'),
      ),
    );
  }
}
