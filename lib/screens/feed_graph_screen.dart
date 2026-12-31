import 'package:material_ui/material_ui.dart';

import '../models/emoncms_extras.dart';
import '../models/emoncms_feed.dart';
import '../services/app_state.dart';
import '../services/emoncms_api.dart';
import '../widgets/full_screen_overlay.dart';
import '../widgets/stat_card.dart';
import '../widgets/time_series_chart.dart';
import '../widgets/write_access_dialog.dart';

const _seriesPalette = [
  Color(0xFF3399FF),
  Color(0xFFFBA050),
  Color(0xFF4ADE80),
  Color(0xFFA78BFA),
  Color(0xFFF87171),
  Color(0xFF2DD4BF),
];

enum _GraphMenuAction { toggleFeedTag, rename, saveAsNew, delete }

class FeedGraphScreen extends StatefulWidget {
  const FeedGraphScreen({
    super.key,
    required this.appState,
    required this.initialFeeds,
    this.graphTitle,
    this.savedGraph,
    this.savedFeedConfigs = const {},
    this.initialRange,
  });

  final AppState appState;
  final List<EmoncmsFeed> initialFeeds;
  final String? graphTitle;
  final EmoncmsSavedGraph? savedGraph;
  final Map<int, SavedGraphFeed> savedFeedConfigs;
  final TimeRangeOption? initialRange;

  @override
  State<FeedGraphScreen> createState() => _FeedGraphScreenState();
}

class _FeedGraphScreenState extends State<FeedGraphScreen> {
  late List<EmoncmsFeed> _selectedFeeds;
  late TimeRangeOption _range;
  late Map<int, SavedGraphFeed> _savedFeedConfigs;
  EmoncmsSavedGraph? _savedGraph;
  String? _graphTitle;
  Map<int, List<FeedPoint>> _data = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedFeeds = List<EmoncmsFeed>.from(widget.initialFeeds);
    _range = widget.initialRange ?? kStandardTimeRanges[3]; // D (24h)
    _savedGraph = widget.savedGraph;
    _graphTitle = widget.graphTitle ?? widget.savedGraph?.name;
    _savedFeedConfigs = Map<int, SavedGraphFeed>.from(widget.savedFeedConfigs);
    if (_savedFeedConfigs.isEmpty && widget.savedGraph != null) {
      for (final f in widget.savedGraph!.feeds) {
        _savedFeedConfigs[f.feedId] = f;
      }
    }
    _loadData();
  }

  Future<void> _loadData() async {
    final account = widget.appState.activeAccount;
    if (account == null || _selectedFeeds.isEmpty) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    final end = DateTime.now();
    final start = end.subtract(_range.duration);

    try {
      final results = await Future.wait(
        _selectedFeeds.map((f) {
          final cfg = _savedFeedConfigs[f.id];
          return widget.appState.api.fetchFeedData(
            account,
            feedId: f.id,
            start: start,
            end: end,
            scale: cfg?.scale ?? 1.0,
            delta: cfg?.delta ?? false,
          );
        }),
      );
      if (!mounted) return;
      final map = <int, List<FeedPoint>>{};
      for (var i = 0; i < _selectedFeeds.length; i++) {
        map[_selectedFeeds[i].id] = results[i];
      }
      setState(() {
        _data = map;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = EmoncmsApi.sanitizeErrorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _pickCompareFeeds() async {
    final allFeeds = widget.appState.feeds;
    final selectedIds = _selectedFeeds.map((f) => f.id).toSet();

    final picked = await showModalBottomSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final temp = Set<int>.from(selectedIds);
        var query = '';
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final filtered = allFeeds.where((f) {
              if (query.isEmpty) return true;
              final q = query.toLowerCase();
              return f.name.toLowerCase().contains(q) || f.tag.toLowerCase().contains(q);
            }).toList();
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              maxChildSize: 0.92,
              builder: (_, scrollCtrl) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Select Feeds to Graph',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                        FilledButton(
                          onPressed: temp.isEmpty ? null : () => Navigator.pop(ctx, temp),
                          child: Text('Plot (${temp.length})'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Filter feeds...',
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
                        final checked = temp.contains(f.id);
                        return CheckboxListTile(
                          value: checked,
                          title: Text(f.name),
                          subtitle: Text('${f.tag.isEmpty ? 'Untagged' : f.tag} • ${f.formattedValue}'),
                          onChanged: (v) {
                            setModalState(() {
                              if (v == true) {
                                temp.add(f.id);
                              } else {
                                temp.remove(f.id);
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

    if (picked != null && picked.isNotEmpty) {
      setState(() {
        _selectedFeeds = allFeeds.where((f) => picked.contains(f.id)).toList();
      });
      await _loadData();
    }
  }

  static String _colorToHex(Color c) {
    final r = (c.r * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '$r$g$b';
  }

  List<SavedGraphFeed> _buildCurrentFeedConfigs() {
    final configs = <SavedGraphFeed>[];
    for (var i = 0; i < _selectedFeeds.length; i++) {
      final f = _selectedFeeds[i];
      final existing = _savedFeedConfigs[f.id];
      final colorHex = existing?.colorHex?.trim().isNotEmpty == true
          ? existing!.colorHex!
          : _colorToHex(_colorForFeed(i, f));
      configs.add(SavedGraphFeed(
        feedId: f.id,
        name: existing != null && existing.name.isNotEmpty ? existing.name : f.name,
        tag: f.tag.isNotEmpty ? f.tag : (existing?.tag ?? ''),
        unit: f.unit.isNotEmpty ? f.unit : (existing?.unit ?? ''),
        colorHex: colorHex,
        fill: existing?.fill ?? (_selectedFeeds.length == 1),
        scale: existing?.scale ?? 1.0,
        delta: existing?.delta ?? false,
        yAxis: existing?.yAxis ?? 1,
        type: existing?.type ?? 'lines',
      ));
    }
    return configs;
  }

  Future<void> _saveGraph({bool forceSaveAsNew = false}) async {
    if (_selectedFeeds.isEmpty || _saving) return;

    final hasWrite = await ensureWriteAccess(
      context,
      widget.appState,
      actionDescription: 'save graphs',
    );
    if (!hasWrite || !mounted) return;

    final existing = forceSaveAsNew ? null : _savedGraph;
    final defaultName = existing?.name ??
        (_selectedFeeds.length == 1
            ? _selectedFeeds.first.name
            : _selectedFeeds.take(2).map((f) => f.name).join(' & '));
    final nameCtrl = TextEditingController(text: defaultName);

    final choice = await showDialog<({String name, bool updateExisting})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing != null ? 'Save Graph' : 'Save New Graph'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Graph Name',
                hintText: 'e.g. Heatpump & Solar',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) {
                final trimmed = nameCtrl.text.trim();
                if (trimmed.isNotEmpty) {
                  Navigator.pop(ctx, (name: trimmed, updateExisting: existing != null));
                }
              },
            ),
            const SizedBox(height: 10),
            Text(
              '${_selectedFeeds.length} ${_selectedFeeds.length == 1 ? 'feed' : 'feeds'} • ${_range.label} window',
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          if (existing != null)
            TextButton(
              onPressed: () {
                final trimmed = nameCtrl.text.trim();
                if (trimmed.isNotEmpty) {
                  Navigator.pop(ctx, (name: trimmed, updateExisting: false));
                }
              },
              child: const Text('Save as New'),
            ),
          FilledButton(
            onPressed: () {
              final trimmed = nameCtrl.text.trim();
              if (trimmed.isNotEmpty) {
                Navigator.pop(ctx, (name: trimmed, updateExisting: existing != null));
              }
            },
            child: Text(existing != null ? 'Update' : 'Save'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();

    if (choice == null || !mounted) return;
    final account = widget.appState.activeAccount;
    if (account == null) return;

    setState(() => _saving = true);
    try {
      final now = DateTime.now();
      final endMs = now.millisecondsSinceEpoch;
      final startMs = now.subtract(_range.duration).millisecondsSinceEpoch;
      final feedConfigs = _buildCurrentFeedConfigs();

      if (choice.updateExisting && existing != null) {
        final payload = EmoncmsSavedGraph.buildPayload(
          id: existing.id,
          name: choice.name,
          feeds: feedConfigs,
          startMs: startMs,
          endMs: endMs,
          floatingTime: existing.floatingTime,
          baseRawData: existing.rawData,
        );
        await widget.appState.api.updateSavedGraph(account, existing.id, payload);
        await widget.appState.refreshFeeds();
        if (!mounted) return;
        setState(() {
          _graphTitle = choice.name;
          _savedGraph = widget.appState.savedGraphs.firstWhere(
            (g) => g.id == existing.id,
            orElse: () => EmoncmsSavedGraph(
              id: existing.id,
              name: choice.name,
              feeds: feedConfigs,
              startMs: startMs,
              endMs: endMs,
              rawData: payload,
            ),
          );
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Updated graph "${choice.name}"')),
        );
      } else {
        final payload = EmoncmsSavedGraph.buildPayload(
          name: choice.name,
          feeds: feedConfigs,
          startMs: startMs,
          endMs: endMs,
          floatingTime: true,
        );
        final createdId = await widget.appState.api.createSavedGraph(account, payload);
        await widget.appState.refreshFeeds();
        if (!mounted) return;
        setState(() {
          _graphTitle = choice.name;
          if (createdId != null && createdId > 0) {
            _savedGraph = widget.appState.savedGraphs.firstWhere(
              (g) => g.id == createdId,
              orElse: () => EmoncmsSavedGraph(
                id: createdId,
                name: choice.name,
                feeds: feedConfigs,
                startMs: startMs,
                endMs: endMs,
                rawData: payload,
              ),
            );
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved graph "${choice.name}"')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save graph: ${EmoncmsApi.sanitizeErrorMessage(e)}')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _renameSavedGraph() async {
    final graph = _savedGraph;
    if (graph == null || _saving) return;

    final hasWrite = await ensureWriteAccess(
      context,
      widget.appState,
      actionDescription: 'rename graphs',
    );
    if (!hasWrite || !mounted) return;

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

    if (newName == null || newName.isEmpty || newName == graph.name || !mounted) return;
    final account = widget.appState.activeAccount;
    if (account == null) return;

    setState(() => _saving = true);
    try {
      final payload = graph.toRenamePayload(newName);
      await widget.appState.api.updateSavedGraph(account, graph.id, payload);
      await widget.appState.refreshFeeds();
      if (!mounted) return;
      setState(() {
        _graphTitle = newName;
        _savedGraph = widget.appState.savedGraphs.firstWhere(
          (g) => g.id == graph.id,
          orElse: () => EmoncmsSavedGraph(
            id: graph.id,
            name: newName,
            feeds: graph.feeds,
            startMs: graph.startMs,
            endMs: graph.endMs,
            floatingTime: graph.floatingTime,
            rawData: payload,
          ),
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Renamed graph to "$newName"')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to rename graph: ${EmoncmsApi.sanitizeErrorMessage(e)}')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteSavedGraph() async {
    final graph = _savedGraph;
    if (graph == null || _saving) return;

    final hasWrite = await ensureWriteAccess(
      context,
      widget.appState,
      actionDescription: 'delete graphs',
    );
    if (!hasWrite || !mounted) return;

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
    if (confirmed != true || !mounted) return;

    final account = widget.appState.activeAccount;
    if (account == null) return;

    setState(() => _saving = true);
    try {
      await widget.appState.api.deleteSavedGraph(account, graph.id);
      await widget.appState.refreshFeeds();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted "${graph.name}"')),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete graph: ${EmoncmsApi.sanitizeErrorMessage(e)}')),
      );
      setState(() => _saving = false);
    }
  }

  Color _colorForFeed(int index, EmoncmsFeed feed) {
    final savedColor = _savedFeedConfigs[feed.id]?.parsedColor;
    if (savedColor != null) return savedColor;
    return _seriesPalette[index % _seriesPalette.length];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final isFull = widget.appState.isFullScreen;
        final showFeedTag = widget.appState.showFeedTagOnGraphs;

        final series = <ChartSeries>[];
        for (var i = 0; i < _selectedFeeds.length; i++) {
          final f = _selectedFeeds[i];
          final cfg = _savedFeedConfigs[f.id];
          final baseName = cfg != null && cfg.name.isNotEmpty ? cfg.name : f.name;
          final tag = f.tag.trim().isNotEmpty ? f.tag.trim() : (cfg?.tag.trim() ?? '');
          series.add(ChartSeries(
            label: baseName,
            tag: tag,
            unit: f.unit,
            color: _colorForFeed(i, f),
            points: _data[f.id] ?? const [],
            filled: cfg?.fill ?? (_selectedFeeds.length == 1),
          ));
        }

        final title = _graphTitle ??
            (_selectedFeeds.length == 1
                ? ChartSeries.formatLabel(
                    name: _selectedFeeds.first.name,
                    tag: _selectedFeeds.first.tag,
                    showTag: showFeedTag,
                  )
                : '${_selectedFeeds.length} Feeds Graph');

        return Scaffold(
          appBar: isFull
              ? null
              : AppBar(
                  title: Text(title),
                  actions: [
                    FullScreenToggleButton(appState: widget.appState),
                    IconButton(
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      tooltip: _savedGraph != null ? 'Save / update graph' : 'Save as new graph',
                      onPressed: _saving ? null : () => _saveGraph(),
                    ),
                    IconButton(
                      icon: const Icon(Icons.compare_arrows),
                      tooltip: 'Add / select feeds',
                      onPressed: _saving ? null : _pickCompareFeeds,
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      tooltip: 'Refresh',
                      onPressed: _loadData,
                    ),
                    PopupMenuButton<_GraphMenuAction>(
                      onSelected: (action) {
                        switch (action) {
                          case _GraphMenuAction.toggleFeedTag:
                            widget.appState.setShowFeedTagOnGraphs(!showFeedTag);
                          case _GraphMenuAction.rename:
                            _renameSavedGraph();
                          case _GraphMenuAction.saveAsNew:
                            _saveGraph(forceSaveAsNew: true);
                          case _GraphMenuAction.delete:
                            _deleteSavedGraph();
                        }
                      },
                      itemBuilder: (_) => [
                        CheckedPopupMenuItem(
                          value: _GraphMenuAction.toggleFeedTag,
                          checked: showFeedTag,
                          child: const Text('Show feed tags'),
                        ),
                        if (_savedGraph != null) ...const [
                          PopupMenuDivider(),
                          PopupMenuItem(
                            value: _GraphMenuAction.rename,
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.drive_file_rename_outline),
                              title: Text('Rename graph'),
                            ),
                          ),
                          PopupMenuItem(
                            value: _GraphMenuAction.saveAsNew,
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.copy_outlined),
                              title: Text('Save as new copy'),
                            ),
                          ),
                          PopupMenuItem(
                            value: _GraphMenuAction.delete,
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.delete_outline, color: Colors.redAccent),
                              title: Text('Delete graph', style: TextStyle(color: Colors.redAccent)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
          body: FullScreenExitOverlay(
            appState: widget.appState,
            interceptBack: true,
            child: RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, isFull ? 24 : 16, 16, 16),
                children: [
                  TimeRangeBar(
                    selected: _range,
                    onSelected: (opt) {
                      setState(() => _range = opt);
                      _loadData();
                    },
                  ),
                  if (!isFull) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        selected: showFeedTag,
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(
                          showFeedTag ? Icons.label : Icons.label_outline,
                          size: 16,
                        ),
                        label: const Text('Show feed tags', style: TextStyle(fontSize: 12)),
                        onSelected: widget.appState.setShowFeedTagOnGraphs,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (_loading)
                    const SizedBox(
                      height: 280,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                      ),
                    )
                  else
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 16, 16, 12),
                        child: TimeSeriesChart(
                          series: series,
                          height: isFull ? 360 : 300,
                          showFeedTag: showFeedTag,
                          alwaysShowLegend: showFeedTag,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  ...List.generate(_selectedFeeds.length, (i) {
                    final f = _selectedFeeds[i];
                    final cfg = _savedFeedConfigs[f.id];
                    final pts = _data[f.id] ?? const [];
                    final color = _colorForFeed(i, f);
                    final baseName = cfg != null && cfg.name.isNotEmpty ? cfg.name : f.name;
                    final tag = f.tag.trim().isNotEmpty ? f.tag.trim() : (cfg?.tag.trim() ?? '');
                    final displayName = ChartSeries.formatLabel(
                      name: baseName,
                      tag: tag,
                      showTag: showFeedTag,
                    );
                    double? minV, maxV, avgV;
                    if (pts.isNotEmpty) {
                      minV = pts.map((p) => p.value).reduce((a, b) => a < b ? a : b);
                      maxV = pts.map((p) => p.value).reduce((a, b) => a > b ? a : b);
                      avgV = pts.map((p) => p.value).reduce((a, b) => a + b) / pts.length;
                    }
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    displayName,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                  ),
                                ),
                                Text(
                                  f.formattedValue,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: color,
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              pts.isEmpty
                                  ? 'Feed #${f.id} • No samples in range'
                                  : 'Min: ${_fmt(minV!)}  •  Avg: ${_fmt(avgV!)}  •  Max: ${_fmt(maxV!)} ${f.unit}  (${pts.length} pts)',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static String _fmt(double v) => v.abs() >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}
