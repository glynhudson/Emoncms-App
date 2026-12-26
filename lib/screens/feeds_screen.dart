import 'package:material_ui/material_ui.dart';

import '../models/emoncms_feed.dart';
import '../services/app_state.dart';
import '../widgets/stat_card.dart';
import 'feed_graph_screen.dart';

class FeedsScreen extends StatefulWidget {
  const FeedsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<FeedsScreen> createState() => _FeedsScreenState();
}

class _FeedsScreenState extends State<FeedsScreen> {
  String _search = '';
  String? _selectedTag;
  final Set<int> _selectedIds = {};

  @override
  Widget build(BuildContext context) {
    final account = widget.appState.activeAccount;
    if (account == null || !account.isConfigured) {
      return NoAccountNotice(
        onConfigure: () => widget.appState.setDestination(AppDestination.accounts),
      );
    }

    final feeds = widget.appState.feeds;
    final tags = feeds
        .map((f) => f.tag.trim())
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final filtered = feeds.where((f) {
      if (_selectedTag != null && f.tag.trim() != _selectedTag) return false;
      if (_search.isNotEmpty) {
        final q = _search.toLowerCase();
        if (!f.name.toLowerCase().contains(q) &&
            !f.tag.toLowerCase().contains(q) &&
            !'${f.id}'.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search ${feeds.length} feeds by name, tag, or ID...',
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
          if (tags.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: const Text('All'),
                      selected: _selectedTag == null,
                      onSelected: (_) => setState(() => _selectedTag = null),
                    ),
                  ),
                  ...tags.map(
                    (tag) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(tag),
                        selected: _selectedTag == tag,
                        onSelected: (_) => setState(
                          () => _selectedTag = _selectedTag == tag ? null : tag,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (widget.appState.feedsError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: MaterialBanner(
                content: Text(widget.appState.feedsError!),
                actions: [
                  TextButton(
                    onPressed: widget.appState.refreshFeeds,
                    child: const Text('RETRY'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: widget.appState.refreshFeeds,
              child: widget.appState.loadingFeeds && feeds.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 80),
                            Center(child: Text('No matching feeds found.')),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 84),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (context, index) {
                            final feed = filtered[index];
                            final selected = _selectedIds.contains(feed.id);
                            return Card(
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: selected
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context)
                                          .colorScheme
                                          .outlineVariant
                                          .withValues(alpha: 0.35),
                                  width: selected ? 1.5 : 1,
                                ),
                              ),
                              child: ListTile(
                                leading: Checkbox(
                                  value: selected,
                                  onChanged: (v) {
                                    setState(() {
                                      if (v == true) {
                                        _selectedIds.add(feed.id);
                                      } else {
                                        _selectedIds.remove(feed.id);
                                      }
                                    });
                                  },
                                ),
                                title: Text(
                                  feed.name,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  '${feed.tag.isEmpty ? 'No tag' : feed.tag} • #${feed.id} • ${feed.updatedAgo}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      feed.formattedValue,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: Theme.of(context).colorScheme.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.chevron_right, size: 20),
                                  ],
                                ),
                                onTap: () => _openGraph(context, [feed]),
                                onLongPress: () {
                                  setState(() {
                                    if (selected) {
                                      _selectedIds.remove(feed.id);
                                    } else {
                                      _selectedIds.add(feed.id);
                                    }
                                  });
                                },
                              ),
                            );
                          },
                        ),
            ),
          ),
        ],
      ),
      floatingActionButton: _selectedIds.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () {
                final picked = feeds.where((f) => _selectedIds.contains(f.id)).toList();
                _openGraph(context, picked);
              },
              icon: const Icon(Icons.show_chart),
              label: Text('Graph ${_selectedIds.length} Selected'),
            )
          : null,
    );
  }

  void _openGraph(BuildContext context, List<EmoncmsFeed> feeds) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FeedGraphScreen(
          appState: widget.appState,
          initialFeeds: feeds,
        ),
      ),
    );
  }
}
