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

class MyHeatpumpScreen extends StatefulWidget {
  const MyHeatpumpScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<MyHeatpumpScreen> createState() => _MyHeatpumpScreenState();
}

class _MyHeatpumpScreenState extends State<MyHeatpumpScreen> {
  TimeRangeOption _range = kStandardTimeRanges[3]; // 24H
  bool _loading = false;
  String? _error;

  double? _elecNow;
  double? _heatNow;
  double? _flowT;
  double? _returnT;
  double? _outsideT;
  double? _roomT;

  List<FeedPoint> _elecPts = [];
  List<FeedPoint> _heatPts = [];
  List<FeedPoint> _flowTPts = [];
  List<FeedPoint> _returnTPts = [];
  List<FeedPoint> _outsideTPts = [];
  List<FeedPoint> _roomTPts = [];
  List<DailyEnergyPoint> _dailyElec = [];
  List<DailyEnergyPoint> _dailyHeat = [];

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
    if (!_loading && _elecPts.isEmpty && widget.appState.feeds.isNotEmpty) {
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

  Map<String, EmoncmsFeed?> _resolveFeeds() {
    final ov = widget.appState.activeAccount?.feedOverrides ?? const {};
    final feeds = widget.appState.feeds;
    return {
      'hp_elec': EmoncmsApi.resolveFeed(feeds, overrideId: ov['hp_elec'], candidateNames: const ['heatpump_elec', 'hp_elec', 'heatpump_power']),
      'hp_heat': EmoncmsApi.resolveFeed(feeds, overrideId: ov['hp_heat'], candidateNames: const ['heatpump_heat', 'hp_heat', 'heat_output']),
      'hp_elec_kwh': EmoncmsApi.resolveFeed(feeds, overrideId: ov['hp_elec_kwh'], candidateNames: const ['heatpump_elec_kwh', 'hp_elec_kwh']),
      'hp_heat_kwh': EmoncmsApi.resolveFeed(feeds, overrideId: ov['hp_heat_kwh'], candidateNames: const ['heatpump_heat_kwh', 'hp_heat_kwh']),
      'hp_flowT': EmoncmsApi.resolveFeed(feeds, overrideId: ov['hp_flowT'], candidateNames: const ['heatpump_flowT', 'flowT', 'flow_temp']),
      'hp_returnT': EmoncmsApi.resolveFeed(feeds, overrideId: ov['hp_returnT'], candidateNames: const ['heatpump_returnT', 'returnT', 'return_temp']),
      'hp_outsideT': EmoncmsApi.resolveFeed(feeds, overrideId: ov['hp_outsideT'], candidateNames: const ['heatpump_outsideT', 'outsideT', 'outside_temp']),
      'hp_roomT': EmoncmsApi.resolveFeed(feeds, overrideId: ov['hp_roomT'], candidateNames: const ['heatpump_roomT', 'roomT', 'indoor_temp']),
    };
  }

  Future<void> _loadDashboard({bool silent = false}) async {
    final account = widget.appState.activeAccount;
    if (account == null || !account.isConfigured) return;

    if (widget.appState.feeds.isEmpty) {
      await widget.appState.refreshFeeds();
    }

    final resolved = _resolveFeeds();
    final anyFound = resolved.values.any((f) => f != null);
    if (!anyFound) {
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
      final ids = resolved.values.whereType<EmoncmsFeed>().map((f) => f.id).toSet().toList();
      final latest = await widget.appState.api.fetchLatestValues(account, ids);

      final now = DateTime.now();
      final start = now.subtract(_range.duration);

      Future<List<FeedPoint>> loadSeries(String key) async {
        final f = resolved[key];
        if (f == null) return [];
        return widget.appState.api.fetchFeedData(account, feedId: f.id, start: start, end: now);
      }

      final seriesResults = await Future.wait([
        loadSeries('hp_elec'),
        loadSeries('hp_heat'),
        loadSeries('hp_flowT'),
        loadSeries('hp_returnT'),
        loadSeries('hp_outsideT'),
        loadSeries('hp_roomT'),
      ]);

      final elecKwhFeed = resolved['hp_elec_kwh'];
      final heatKwhFeed = resolved['hp_heat_kwh'];
      final dailyElec = elecKwhFeed != null
          ? await widget.appState.api.fetchDailyDeltas(
              account,
              kwhFeedId: elecKwhFeed.id,
              days: 10,
              currentCumulativeValue: latest[elecKwhFeed.id],
            )
          : <DailyEnergyPoint>[];
      final dailyHeat = heatKwhFeed != null
          ? await widget.appState.api.fetchDailyDeltas(
              account,
              kwhFeedId: heatKwhFeed.id,
              days: 10,
              currentCumulativeValue: latest[heatKwhFeed.id],
            )
          : <DailyEnergyPoint>[];

      double? latestOf(String key) {
        final f = resolved[key];
        if (f == null) return null;
        return latest[f.id] ?? f.value;
      }

      if (!mounted) return;
      setState(() {
        _elecNow = latestOf('hp_elec');
        _heatNow = latestOf('hp_heat');
        _flowT = latestOf('hp_flowT');
        _returnT = latestOf('hp_returnT');
        _outsideT = latestOf('hp_outsideT');
        _roomT = latestOf('hp_roomT');
        _elecPts = seriesResults[0];
        _heatPts = seriesResults[1];
        _flowTPts = seriesResults[2];
        _returnTPts = seriesResults[3];
        _outsideTPts = seriesResults[4];
        _roomTPts = seriesResults[5];
        _dailyElec = dailyElec;
        _dailyHeat = dailyHeat;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openFeedPicker() async {
    final resolved = _resolveFeeds();
    final updated = await showFeedMappingSheet(
      context,
      title: 'My Heatpump',
      appState: widget.appState,
      roles: [
        FeedRoleSpec(roleKey: 'hp_elec', label: 'Electric Input (W)', resolvedFeed: resolved['hp_elec']),
        FeedRoleSpec(roleKey: 'hp_heat', label: 'Heat Output (W)', resolvedFeed: resolved['hp_heat']),
        FeedRoleSpec(roleKey: 'hp_elec_kwh', label: 'Electric Input Cumulative (kWh)', resolvedFeed: resolved['hp_elec_kwh']),
        FeedRoleSpec(roleKey: 'hp_heat_kwh', label: 'Heat Output Cumulative (kWh)', resolvedFeed: resolved['hp_heat_kwh']),
        FeedRoleSpec(roleKey: 'hp_flowT', label: 'Flow Temperature (°C)', resolvedFeed: resolved['hp_flowT']),
        FeedRoleSpec(roleKey: 'hp_returnT', label: 'Return Temperature (°C)', resolvedFeed: resolved['hp_returnT']),
        FeedRoleSpec(roleKey: 'hp_outsideT', label: 'Outside Temperature (°C)', resolvedFeed: resolved['hp_outsideT']),
        FeedRoleSpec(roleKey: 'hp_roomT', label: 'Room Temperature (°C)', resolvedFeed: resolved['hp_roomT']),
      ],
    );
    if (updated) {
      await _loadDashboard();
    }
  }

  double? get _instantCop {
    if (_elecNow == null || _heatNow == null || _elecNow! <= 50) return null;
    final cop = _heatNow! / _elecNow!;
    return cop.isFinite && cop > 0 && cop < 15 ? cop : null;
  }

  double? get _periodCop {
    final totalElec = _dailyElec.fold<double>(0, (s, p) => s + p.kwh);
    final totalHeat = _dailyHeat.fold<double>(0, (s, p) => s + p.kwh);
    if (totalElec <= 0.1 || totalHeat <= 0.1) return null;
    return totalHeat / totalElec;
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.appState.activeAccount;
    if (account == null || !account.isConfigured) {
      return NoAccountNotice(
        onConfigure: () => widget.appState.setDestination(AppDestination.accounts),
      );
    }

    final resolved = _resolveFeeds();
    final hasAnyFeed = resolved.values.any((f) => f != null);
    final deltaT = (_flowT != null && _returnT != null) ? (_flowT! - _returnT!) : null;
    final todayElec = _dailyElec.isNotEmpty ? _dailyElec.last.kwh : null;
    final todayHeat = _dailyHeat.isNotEmpty ? _dailyHeat.last.kwh : null;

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
                icon: const Icon(Icons.tune),
                tooltip: 'Configure MyHeatpump feeds',
                onPressed: _openFeedPicker,
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            ),
          if (!hasAnyFeed && !widget.appState.loadingFeeds)
            Card(
              child: ListTile(
                leading: const Icon(Icons.heat_pump_outlined, color: Color(0xFFFBA050)),
                title: const Text('Configure My Heatpump feeds'),
                subtitle: const Text(
                  'Standard heatpump_* feeds were not auto-detected. Tap to map your feeds.',
                ),
                onTap: _openFeedPicker,
              ),
            ),
          Row(
            children: [
              Expanded(
                child: StatCard(
                  label: 'COP (Live)',
                  value: _instantCop != null ? _instantCop!.toStringAsFixed(2) : '—',
                  unit: '',
                  accentColor: const Color(0xFF4ADE80),
                  icon: Icons.eco_outlined,
                  subtitle: _periodCop != null ? '10d SCOP: ${_periodCop!.toStringAsFixed(2)}' : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatCard(
                  label: 'Electric',
                  value: _elecNow != null ? _elecNow!.toStringAsFixed(0) : '—',
                  unit: 'W',
                  accentColor: const Color(0xFF3399FF),
                  icon: Icons.bolt,
                  subtitle: todayElec != null ? 'Today: ${todayElec.toStringAsFixed(1)} kWh' : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatCard(
                  label: 'Heat Output',
                  value: _heatNow != null ? _heatNow!.toStringAsFixed(0) : '—',
                  unit: 'W',
                  accentColor: const Color(0xFFFBA050),
                  icon: Icons.local_fire_department_outlined,
                  subtitle: todayHeat != null ? 'Today: ${todayHeat.toStringAsFixed(1)} kWh' : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: StatCard(
                  label: 'Flow / Return',
                  value: _flowT != null ? _flowT!.toStringAsFixed(1) : '—',
                  unit: '°C',
                  accentColor: const Color(0xFFF87171),
                  icon: Icons.thermostat,
                  subtitle: _returnT != null
                      ? 'Ret ${_returnT!.toStringAsFixed(1)}°C${deltaT != null ? ' (Δ${deltaT.toStringAsFixed(1)})' : ''}'
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatCard(
                  label: 'Outside / Room',
                  value: _outsideT != null ? _outsideT!.toStringAsFixed(1) : '—',
                  unit: '°C',
                  accentColor: const Color(0xFF38BDF8),
                  icon: Icons.wb_cloudy_outlined,
                  subtitle: _roomT != null ? 'Room: ${_roomT!.toStringAsFixed(1)}°C' : null,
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
                      const Text('Heat Output vs Electric Input (W)', style: TextStyle(fontWeight: FontWeight.bold)),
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
                    height: 210,
                    series: [
                      ChartSeries(
                        label: 'Heat Output',
                        unit: 'W',
                        color: const Color(0xFFFBA050),
                        points: _heatPts,
                        filled: true,
                      ),
                      ChartSeries(
                        label: 'Electric Input',
                        unit: 'W',
                        color: const Color(0xFF3399FF),
                        points: _elecPts,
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
                  const Text('Temperatures (°C)', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  TimeSeriesChart(
                    height: 210,
                    series: [
                      ChartSeries(label: 'Flow', unit: '°C', color: const Color(0xFFF87171), points: _flowTPts),
                      ChartSeries(label: 'Return', unit: '°C', color: const Color(0xFF60A5FA), points: _returnTPts),
                      ChartSeries(label: 'Room', unit: '°C', color: const Color(0xFF4ADE80), points: _roomTPts),
                      ChartSeries(label: 'Outside', unit: '°C', color: const Color(0xFFA78BFA), points: _outsideTPts),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_dailyElec.isNotEmpty || _dailyHeat.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Daily Heat vs Electricity (kWh)', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 190,
                      child: _HeatpumpDailyBarChart(
                        dailyElec: _dailyElec,
                        dailyHeat: _dailyHeat,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HeatpumpDailyBarChart extends StatelessWidget {
  const _HeatpumpDailyBarChart({
    required this.dailyElec,
    required this.dailyHeat,
  });

  final List<DailyEnergyPoint> dailyElec;
  final List<DailyEnergyPoint> dailyHeat;

  @override
  Widget build(BuildContext context) {
    final count = dailyHeat.isNotEmpty ? dailyHeat.length : dailyElec.length;
    final dayFmt = DateFormat('d/M');
    double maxY = 1.0;
    for (final p in dailyHeat) {
      if (p.kwh > maxY) maxY = p.kwh;
    }
    for (final p in dailyElec) {
      if (p.kwh > maxY) maxY = p.kwh;
    }

    return BarChart(
      BarChartData(
        maxY: maxY * 1.15,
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
              getTitlesWidget: (val, _) {
                final i = val.toInt();
                if (i < 0 || i >= count) return const SizedBox.shrink();
                final dt = i < dailyHeat.length ? dailyHeat[i].date : dailyElec[i].date;
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(dayFmt.format(dt), style: Theme.of(context).textTheme.labelSmall),
                );
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final i = group.x.toInt();
              final e = i < dailyElec.length ? dailyElec[i].kwh : 0.0;
              final h = i < dailyHeat.length ? dailyHeat[i].kwh : 0.0;
              final cop = e > 0.1 ? ' • COP ${(h / e).toStringAsFixed(2)}' : '';
              return BarTooltipItem(
                'Heat: ${h.toStringAsFixed(1)} kWh\nElec: ${e.toStringAsFixed(1)} kWh$cop',
                const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12),
              );
            },
          ),
        ),
        barGroups: List.generate(count, (i) {
          final e = i < dailyElec.length ? dailyElec[i].kwh : 0.0;
          final h = i < dailyHeat.length ? dailyHeat[i].kwh : 0.0;
          return BarChartGroupData(
            x: i,
            barsSpace: 3,
            barRods: [
              BarChartRodData(
                toY: e,
                width: 9,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                color: const Color(0xFF3399FF),
              ),
              BarChartRodData(
                toY: h,
                width: 9,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                color: const Color(0xFFFBA050),
              ),
            ],
          );
        }),
      ),
    );
  }
}
