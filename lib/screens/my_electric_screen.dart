import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../models/emoncms_feed.dart';
import '../services/app_state.dart';
import '../services/emoncms_api.dart';
import '../widgets/feed_mapping_sheet.dart';
import '../widgets/stat_card.dart';
import '../widgets/time_series_chart.dart';

class MyElectricScreen extends StatefulWidget {
  const MyElectricScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<MyElectricScreen> createState() => _MyElectricScreenState();
}

class _MyElectricScreenState extends State<MyElectricScreen> {
  TimeRangeOption _range = kStandardTimeRanges[2]; // 6H
  bool _showCost = false;
  bool _loading = false;
  String? _error;

  double _powerNow = 0;
  double _todayKwh = 0;
  List<FeedPoint> _powerHistory = [];
  List<DailyEnergyPoint> _dailyHistory = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.appState.addListener(_onStateChanged);
    _loadDashboard();
    _restartTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.appState.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    _restartTimer();
    if (!_loading && _powerHistory.isEmpty && widget.appState.feeds.isNotEmpty) {
      _loadDashboard();
    }
  }

  void _restartTimer() {
    _timer?.cancel();
    final sec = widget.appState.refreshSeconds;
    if (sec > 0) {
      _timer = Timer.periodic(Duration(seconds: sec), (_) => _loadDashboard(silent: true));
    }
  }

  (EmoncmsFeed?, EmoncmsFeed?) _resolveFeeds() {
    final account = widget.appState.activeAccount;
    final feeds = widget.appState.feeds;
    final powerFeed = EmoncmsApi.resolveFeed(
      feeds,
      overrideId: account?.feedOverrides['me_power'],
      candidateNames: const ['use', 'power', 'grid', 'house_use'],
    );
    final kwhFeed = EmoncmsApi.resolveFeed(
      feeds,
      overrideId: account?.feedOverrides['me_kwh'],
      candidateNames: const ['use_kwh', 'kwh', 'grid_kwh'],
    );
    return (powerFeed, kwhFeed);
  }

  Future<void> _loadDashboard({bool silent = false}) async {
    final account = widget.appState.activeAccount;
    if (account == null || !account.isConfigured) return;

    if (widget.appState.feeds.isEmpty) {
      await widget.appState.refreshFeeds();
    }

    final (powerFeed, kwhFeed) = _resolveFeeds();
    if (powerFeed == null && kwhFeed == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final ids = <int>[
        if (powerFeed != null) powerFeed.id,
        if (kwhFeed != null) kwhFeed.id,
      ];
      final latest = await widget.appState.api.fetchLatestValues(account, ids);
      final now = DateTime.now();

      final powerPts = powerFeed != null
          ? await widget.appState.api.fetchFeedData(
              account,
              feedId: powerFeed.id,
              start: now.subtract(_range.duration),
              end: now,
            )
          : <FeedPoint>[];

      final currentKwh = kwhFeed != null ? latest[kwhFeed.id] : null;
      final daily = kwhFeed != null
          ? await widget.appState.api.fetchDailyDeltas(
              account,
              kwhFeedId: kwhFeed.id,
              days: 10,
              currentCumulativeValue: currentKwh,
            )
          : <DailyEnergyPoint>[];

      if (!mounted) return;
      setState(() {
        _powerNow = (powerFeed != null ? latest[powerFeed.id] : null) ?? powerFeed?.value ?? 0;
        _powerHistory = powerPts;
        _dailyHistory = daily;
        _todayKwh = daily.isNotEmpty ? daily.last.kwh : 0;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = EmoncmsApi.sanitizeErrorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _openFeedPicker() async {
    final (powerFeed, kwhFeed) = _resolveFeeds();
    final updated = await showFeedMappingSheet(
      context,
      title: 'My Electric',
      appState: widget.appState,
      roles: [
        FeedRoleSpec(roleKey: 'me_power', label: 'Power Feed (Watts)', resolvedFeed: powerFeed),
        FeedRoleSpec(roleKey: 'me_kwh', label: 'Cumulative Energy Feed (kWh)', resolvedFeed: kwhFeed),
      ],
    );
    if (updated) {
      await _loadDashboard();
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

    final (powerFeed, kwhFeed) = _resolveFeeds();
    final unitCost = account.unitCost;
    final currency = account.currencySymbol;

    final powerVal = _showCost
        ? ((_powerNow * 0.001) * unitCost).toStringAsFixed(2)
        : _powerNow.toStringAsFixed(0);
    final powerUnit = _showCost ? '$currency/h' : 'W';

    final todayVal = _showCost
        ? (_todayKwh * unitCost).toStringAsFixed(2)
        : _todayKwh.toStringAsFixed(1);
    final todayUnit = _showCost ? currency : 'kWh';

    return RefreshIndicator(
      onRefresh: _loadDashboard,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TimeRangeBar(
                  selected: _range,
                  onSelected: (opt) {
                    setState(() => _range = opt);
                    _loadDashboard();
                  },
                ),
              ),
              IconButton(
                icon: Icon(_showCost ? Icons.currency_pound : Icons.bolt),
                tooltip: _showCost ? 'Showing cost (tap for W / kWh)' : 'Showing W / kWh (tap for cost)',
                onPressed: () => setState(() => _showCost = !_showCost),
              ),
              IconButton(
                icon: const Icon(Icons.tune),
                tooltip: 'Configure feeds',
                onPressed: _openFeedPicker,
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            ),
          if (powerFeed == null && kwhFeed == null && !widget.appState.loadingFeeds)
            Card(
              child: ListTile(
                leading: const Icon(Icons.tune),
                title: const Text('Select My Electric feeds'),
                subtitle: const Text('Default "use" / "use_kwh" feeds were not found. Tap to choose feeds.'),
                onTap: _openFeedPicker,
              ),
            ),
          Row(
            children: [
              Expanded(
                child: StatCard(
                  label: 'Power Now',
                  value: powerVal,
                  unit: powerUnit,
                  accentColor: const Color(0xFF3399FF),
                  icon: Icons.bolt,
                  subtitle: powerFeed?.name,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatCard(
                  label: 'Use Today',
                  value: todayVal,
                  unit: todayUnit,
                  accentColor: const Color(0xFF38BDF8),
                  icon: Icons.today,
                  subtitle: kwhFeed?.name,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('Power History', style: TextStyle(fontWeight: FontWeight.bold)),
                      const Spacer(),
                      if (_loading)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TimeSeriesChart(
                    height: 220,
                    showLegend: false,
                    showFeedTag: widget.appState.showFeedTagOnGraphs,
                    series: [
                      ChartSeries(
                        label: powerFeed?.name ?? 'Power',
                        tag: powerFeed?.tag ?? '',
                        unit: 'W',
                        color: const Color(0xFF3399FF),
                        points: _powerHistory,
                        filled: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _showCost ? 'Daily Cost ($currency)' : 'Daily Usage (kWh)',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 190,
                    child: _dailyHistory.isEmpty
                        ? Center(
                            child: Text(
                              'No daily kWh data available',
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          )
                        : _DailyBarChart(
                            points: _dailyHistory,
                            multiplier: _showCost ? unitCost : 1.0,
                            unit: _showCost ? currency : 'kWh',
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyBarChart extends StatelessWidget {
  const _DailyBarChart({
    required this.points,
    required this.multiplier,
    required this.unit,
  });

  final List<DailyEnergyPoint> points;
  final double multiplier;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final dayFmt = DateFormat('E');
    final maxY = points
            .map((p) => p.kwh * multiplier)
            .fold<double>(1.0, (a, b) => b > a ? b : a) *
        1.18;

    return BarChart(
      BarChartData(
        maxY: maxY,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 0 || idx >= points.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    dayFmt.format(points[idx].date).substring(0, 2),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                );
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final pt = points[group.x.toInt()];
              final label = DateFormat('EEE d MMM').format(pt.date);
              return BarTooltipItem(
                '$label\n${rod.toY.toStringAsFixed(1)} $unit',
                const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12),
              );
            },
          ),
        ),
        barGroups: List.generate(points.length, (i) {
          final pt = points[i];
          final isWeekend = pt.date.weekday == DateTime.saturday || pt.date.weekday == DateTime.sunday;
          return BarChartGroupData(
            x: i,
            barRods: [
              BarChartRodData(
                toY: pt.kwh * multiplier,
                width: 16,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                color: isWeekend ? const Color(0xFF0779C1) : const Color(0xFF3399FF),
              ),
            ],
          );
        }),
      ),
    );
  }
}
