import 'package:material_ui/material_ui.dart';

import '../models/emoncms_extras.dart';
import '../models/emoncms_feed.dart';
import '../services/app_state.dart';
import '../widgets/stat_card.dart';
import '../widgets/time_series_chart.dart';

const _seriesPalette = [
  Color(0xFF3399FF),
  Color(0xFFFBA050),
  Color(0xFF4ADE80),
  Color(0xFFA78BFA),
  Color(0xFFF87171),
  Color(0xFF2DD4BF),
];

class FeedGraphScreen extends StatefulWidget {
  const FeedGraphScreen({
    super.key,
    required this.appState,
    required this.initialFeeds,
    this.graphTitle,
    this.savedFeedConfigs = const {},
    this.initialRange,
  });

  final AppState appState;
  final List<EmoncmsFeed> initialFeeds;
  final String? graphTitle;
  final Map<int, SavedGraphFeed> savedFeedConfigs;
  final TimeRangeOption? initialRange;

  @override
  State<FeedGraphScreen> createState() => _FeedGraphScreenState();
}

class _FeedGraphScreenState extends State<FeedGraphScreen> {
  late List<EmoncmsFeed> _selectedFeeds;
  late TimeRangeOption _range;
  Map<int, List<FeedPoint>> _data = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedFeeds = List<EmoncmsFeed>.from(widget.initialFeeds);
    _range = widget.initialRange ?? kStandardTimeRanges[3]; // D (24h)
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
          final cfg = widget.savedFeedConfigs[f.id];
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
        _error = e.toString();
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
                            'Compare Feeds',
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

  Color _colorForFeed(int index, EmoncmsFeed feed) {
    final savedColor = widget.savedFeedConfigs[feed.id]?.parsedColor;
    if (savedColor != null) return savedColor;
    return _seriesPalette[index % _seriesPalette.length];
  }

  @override
  Widget build(BuildContext context) {
    final series = <ChartSeries>[];
    for (var i = 0; i < _selectedFeeds.length; i++) {
      final f = _selectedFeeds[i];
      final cfg = widget.savedFeedConfigs[f.id];
      series.add(ChartSeries(
        label: cfg != null && cfg.name.isNotEmpty ? cfg.name : f.name,
        unit: f.unit,
        color: _colorForFeed(i, f),
        points: _data[f.id] ?? const [],
        filled: cfg?.fill ?? (_selectedFeeds.length == 1),
      ));
    }

    final title = widget.graphTitle ??
        (_selectedFeeds.length == 1
            ? _selectedFeeds.first.name
            : '${_selectedFeeds.length} Feeds Graph');

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            icon: const Icon(Icons.compare_arrows),
            tooltip: 'Add / compare feeds',
            onPressed: _pickCompareFeeds,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _loadData,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TimeRangeBar(
              selected: _range,
              onSelected: (opt) {
                setState(() => _range = opt);
                _loadData();
              },
            ),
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
                    height: 300,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            ...List.generate(_selectedFeeds.length, (i) {
              final f = _selectedFeeds[i];
              final cfg = widget.savedFeedConfigs[f.id];
              final pts = _data[f.id] ?? const [];
              final color = _colorForFeed(i, f);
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
                              cfg != null && cfg.name.isNotEmpty ? cfg.name : f.name,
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
    );
  }

  static String _fmt(double v) => v.abs() >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}
