import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/emoncms_feed.dart';
import '../services/app_state.dart';
import '../services/emoncms_api.dart';
import '../widgets/energy_flow_diagram.dart';
import '../widgets/feed_mapping_sheet.dart';
import '../widgets/stat_card.dart';
import '../widgets/time_series_chart.dart';

class MyElectricFlowScreen extends StatefulWidget {
  const MyElectricFlowScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<MyElectricFlowScreen> createState() => _MyElectricFlowScreenState();
}

class _MyElectricFlowScreenState extends State<MyElectricFlowScreen> {
  TimeRangeOption _range = kStandardTimeRanges[3]; // D (24h)
  bool _loading = false;
  String? _error;

  double _useNow = 0;
  double _solarNow = 0;
  double _gridNow = 0;
  double? _batteryNow;
  double? _batterySoc;

  List<FeedPoint> _usePts = [];
  List<FeedPoint> _solarPts = [];
  List<FeedPoint> _gridPts = [];
  List<FeedPoint> _batteryPts = [];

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
    if (!_loading && _usePts.isEmpty && widget.appState.feeds.isNotEmpty) {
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
      'flow_use': EmoncmsApi.resolveFeed(feeds, overrideId: ov['flow_use'], candidateNames: const ['use', 'house_use', 'load']),
      'flow_solar': EmoncmsApi.resolveFeed(feeds, overrideId: ov['flow_solar'], candidateNames: const ['solar', 'solar_pv', 'pv', 'generation']),
      'flow_grid': EmoncmsApi.resolveFeed(feeds, overrideId: ov['flow_grid'], candidateNames: const ['grid', 'import', 'grid_power']),
      'flow_battery': EmoncmsApi.resolveFeed(feeds, overrideId: ov['flow_battery'], candidateNames: const ['battery_power', 'battery', 'bat_power']),
      'flow_soc': EmoncmsApi.resolveFeed(feeds, overrideId: ov['flow_soc'], candidateNames: const ['battery_soc', 'soc', 'bat_soc']),
    };
  }

  Future<void> _loadDashboard({bool silent = false}) async {
    final account = widget.appState.activeAccount;
    if (account == null || !account.isConfigured) return;

    if (widget.appState.feeds.isEmpty) {
      await widget.appState.refreshFeeds();
    }

    final resolved = _resolveFeeds();
    if (!resolved.values.any((f) => f != null)) {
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
        loadSeries('flow_use'),
        loadSeries('flow_solar'),
        loadSeries('flow_grid'),
        loadSeries('flow_battery'),
      ]);

      double? latestOf(String key) {
        final f = resolved[key];
        if (f == null) return null;
        return latest[f.id] ?? f.value;
      }

      final solarVal = latestOf('flow_solar') ?? 0;
      final useVal = latestOf('flow_use');
      final gridVal = latestOf('flow_grid');
      final batVal = latestOf('flow_battery');

      // Derive missing grid or use value using power balance: use = solar + grid + battery
      final effectiveUse = useVal ?? math.max(0, solarVal + (gridVal ?? 0) + (batVal ?? 0));
      final effectiveGrid = gridVal ?? (effectiveUse - solarVal - (batVal ?? 0));

      if (!mounted) return;
      setState(() {
        _solarNow = solarVal;
        _useNow = effectiveUse;
        _gridNow = effectiveGrid;
        _batteryNow = batVal;
        _batterySoc = latestOf('flow_soc');
        _usePts = seriesResults[0];
        _solarPts = seriesResults[1];
        _gridPts = seriesResults[2];
        _batteryPts = seriesResults[3];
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
      title: 'My Electric Flow',
      appState: widget.appState,
      roles: [
        FeedRoleSpec(roleKey: 'flow_use', label: 'Home Use (W)', resolvedFeed: resolved['flow_use']),
        FeedRoleSpec(roleKey: 'flow_solar', label: 'Solar PV Generation (W)', resolvedFeed: resolved['flow_solar']),
        FeedRoleSpec(roleKey: 'flow_grid', label: 'Grid Import/Export (W)', resolvedFeed: resolved['flow_grid']),
        FeedRoleSpec(roleKey: 'flow_battery', label: 'Battery Power (W, optional)', resolvedFeed: resolved['flow_battery']),
        FeedRoleSpec(roleKey: 'flow_soc', label: 'Battery State of Charge (%, optional)', resolvedFeed: resolved['flow_soc']),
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

    final resolved = _resolveFeeds();
    final hasAnyFeed = resolved.values.any((f) => f != null);

    // Live self-sufficiency & self-consumption estimates
    final gridImport = math.max(0.0, _gridNow);
    final gridExport = math.max(0.0, -_gridNow);
    final selfSufficiency = _useNow > 5
        ? (((_useNow - gridImport) / _useNow) * 100).clamp(0.0, 100.0)
        : 0.0;
    final selfConsumption = _solarNow > 5
        ? (((_solarNow - gridExport) / _solarNow) * 100).clamp(0.0, 100.0)
        : 0.0;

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
                tooltip: 'Configure MyElectricFlow feeds',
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
                leading: const Icon(Icons.solar_power_outlined, color: Color(0xFF44B3E2)),
                title: const Text('Configure My Electric Flow feeds'),
                subtitle: const Text(
                  'Select your use, solar, grid, and optional battery feeds.',
                ),
                onTap: _openFeedPicker,
              ),
            ),
          EnergyFlowDiagram(
            solarWatts: _solarNow,
            useWatts: _useNow,
            gridWatts: _gridNow,
            batteryWatts: _batteryNow,
            batterySoc: _batterySoc,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: StatCard(
                  label: 'Self-Sufficiency',
                  value: selfSufficiency.toStringAsFixed(0),
                  unit: '%',
                  accentColor: const Color(0xFF4ADE80),
                  icon: Icons.eco_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatCard(
                  label: 'Self-Consumption',
                  value: selfConsumption.toStringAsFixed(0),
                  unit: '%',
                  accentColor: const Color(0xFFFACC15),
                  icon: Icons.wb_sunny_outlined,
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
                      const Text('Power Flow History (W)', style: TextStyle(fontWeight: FontWeight.bold)),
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
                    height: 240,
                    series: [
                      ChartSeries(label: 'Solar', unit: 'W', color: const Color(0xFFFACC15), points: _solarPts, filled: true),
                      ChartSeries(label: 'Home Use', unit: 'W', color: const Color(0xFF3399FF), points: _usePts),
                      ChartSeries(label: 'Grid', unit: 'W', color: const Color(0xFFF87171), points: _gridPts),
                      if (_batteryPts.isNotEmpty)
                        ChartSeries(label: 'Battery', unit: 'W', color: const Color(0xFFA78BFA), points: _batteryPts),
                    ],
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
