import 'package:material_ui/material_ui.dart';

import '../models/emoncms_extras.dart';
import '../models/emoncms_feed.dart';
import '../services/app_state.dart';
import '../widgets/stat_card.dart';
import 'feed_graph_screen.dart';

/// Displays all Emoncms Saved Graphs (/graph/getall.json) and opens them in the native grapher.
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
              tag: '',
              engine: 5,
            ),
      );
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FeedGraphScreen(
          appState: widget.appState,
          initialFeeds: feedsToPlot,
          graphTitle: graph.name,
          savedFeedConfigs: configs,
          initialRange: _bestRangeForGraph(graph),
        ),
      ),
    );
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

    return Column(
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
                            'Save a graph in Emoncms Graph view on the web and pull down to refresh — it will open natively right here.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(14),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final graph = filtered[index];
                          return Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _openSavedGraph(context, graph),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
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
                                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                                              ),
                                        ),
                                        const SizedBox(width: 4),
                                        const Icon(Icons.chevron_right, size: 20),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: graph.feeds.take(6).map((f) {
                                        final dotColor = f.parsedColor ?? const Color(0xFF3399FF);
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
    );
  }
}
