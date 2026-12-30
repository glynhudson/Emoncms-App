import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/emoncms_account.dart';
import '../models/emoncms_extras.dart';
import '../models/emoncms_feed.dart';
import 'emoncms_api.dart';

enum AppDestination {
  myElectric,
  apps,
  myElectricFlow,
  myHeatpump,
  dashboards,
  allFeeds,
  savedGraphs,
  accounts,
  settings,
}

class AppState extends ChangeNotifier {
  AppState({EmoncmsApi? api}) : api = api ?? EmoncmsApi();

  static const _prefsAccountsKey = 'emoncms_v3_accounts';
  static const _prefsActiveAccountKey = 'emoncms_v3_active_account';
  static const _prefsKeepScreenOnKey = 'emoncms_v3_keep_screen_on';
  static const _prefsRefreshSecondsKey = 'emoncms_v3_refresh_seconds';
  static const _prefsThemeModeKey = 'emoncms_v3_theme_mode';
  static const _prefsShowFeedTagOnGraphsKey = 'emoncms_v3_show_feed_tag_on_graphs';
  static const _prefsMenuOrderKey = 'emoncms_v3_apps_dashboards_order';
  static const _prefsLegacyMigratedKey = 'emoncms_v3_legacy_migrated';
  static const _migrationChannel = MethodChannel('org.emoncms.myapps/legacy_migration');

  /// Default display order for the Apps & Dashboards section of the burger menu.
  /// The first item in the active order is also shown first when the app opens.
  static const List<AppDestination> defaultAppsDashboardsOrder = [
    AppDestination.myElectric,
    AppDestination.myElectricFlow,
    AppDestination.myHeatpump,
    AppDestination.apps,
    AppDestination.dashboards,
  ];

  final EmoncmsApi api;

  List<EmoncmsAccount> _accounts = [];
  String? _activeAccountId;
  List<EmoncmsFeed> _feeds = [];
  List<EmoncmsAppEntry> _apps = [];
  List<EmoncmsDashboard> _dashboards = [];
  List<EmoncmsSavedGraph> _savedGraphs = [];
  bool _loadingFeeds = false;
  String? _feedsError;
  bool _keepScreenOn = false;
  bool _isFullScreen = false;
  DateTime? _fullScreenEnteredAt;
  int _refreshSeconds = 10;
  ThemeMode _themeMode = ThemeMode.dark;
  bool _showFeedTagOnGraphs = false;
  List<AppDestination> _appsDashboardsOrder =
      List<AppDestination>.from(defaultAppsDashboardsOrder);
  AppDestination _destination = defaultAppsDashboardsOrder.first;
  final List<AppDestination> _navigationHistory = [];
  final Set<String> _gravatarCheckedAccounts = {};
  static const _maxNavigationHistory = 50;
  bool _initialized = false;

  List<EmoncmsAccount> get accounts => List.unmodifiable(_accounts);
  EmoncmsAccount? get activeAccount {
    if (_accounts.isEmpty) return null;
    return _accounts.firstWhere(
      (a) => a.id == _activeAccountId,
      orElse: () => _accounts.first,
    );
  }

  List<EmoncmsFeed> get feeds => List.unmodifiable(_feeds);
  List<EmoncmsAppEntry> get apps => List.unmodifiable(_apps);
  List<EmoncmsDashboard> get dashboards => List.unmodifiable(_dashboards);
  List<EmoncmsSavedGraph> get savedGraphs => List.unmodifiable(_savedGraphs);
  bool get loadingFeeds => _loadingFeeds;
  String? get feedsError => _feedsError;
  bool get keepScreenOn => _keepScreenOn;
  bool get isFullScreen => _isFullScreen;
  bool get effectiveKeepScreenOn => _keepScreenOn || _isFullScreen;
  int get refreshSeconds => _refreshSeconds;
  ThemeMode get themeMode => _themeMode;
  bool get showFeedTagOnGraphs => _showFeedTagOnGraphs;
  List<AppDestination> get appsDashboardsOrder => List.unmodifiable(_appsDashboardsOrder);
  AppDestination get initialDestination => _appsDashboardsOrder.first;
  AppDestination get destination => _destination;
  bool get canGoBack => _navigationHistory.isNotEmpty;
  bool get initialized => _initialized;

  static List<AppDestination> normalizeAppsDashboardsOrder(Iterable<String>? savedNames) {
    final result = <AppDestination>[];
    if (savedNames != null) {
      for (final raw in savedNames) {
        final match = defaultAppsDashboardsOrder.where((d) => d.name == raw);
        if (match.isNotEmpty && !result.contains(match.first)) {
          result.add(match.first);
        }
      }
    }
    for (final d in defaultAppsDashboardsOrder) {
      if (!result.contains(d)) {
        result.add(d);
      }
    }
    return result;
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _accounts = EmoncmsAccount.decodeList(prefs.getString(_prefsAccountsKey) ?? '');
    _activeAccountId = prefs.getString(_prefsActiveAccountKey);
    _keepScreenOn = prefs.getBool(_prefsKeepScreenOnKey) ?? false;
    _refreshSeconds = prefs.getInt(_prefsRefreshSecondsKey) ?? 10;
    final themeIndex = prefs.getInt(_prefsThemeModeKey) ?? ThemeMode.dark.index;
    _themeMode = ThemeMode.values[themeIndex.clamp(0, ThemeMode.values.length - 1)];
    _showFeedTagOnGraphs = prefs.getBool(_prefsShowFeedTagOnGraphsKey) ?? false;
    _appsDashboardsOrder = normalizeAppsDashboardsOrder(prefs.getStringList(_prefsMenuOrderKey));

    if (_accounts.isEmpty && !(prefs.getBool(_prefsLegacyMigratedKey) ?? false)) {
      await _migrateLegacyAndroidAccounts(prefs);
    }

    if (_accounts.isEmpty) {
      _destination = AppDestination.accounts;
    } else {
      _destination = initialDestination;
    }

    if (_keepScreenOn) {
      await _applyWakelock();
    }

    _initialized = true;
    notifyListeners();

    if (activeAccount != null && activeAccount!.isConfigured) {
      await refreshFeeds();
    }
  }

  Future<void> _migrateLegacyAndroidAccounts(SharedPreferences prefs) async {
    if (!Platform.isAndroid) {
      await prefs.setBool(_prefsLegacyMigratedKey, true);
      return;
    }
    try {
      final result = await _migrationChannel.invokeMethod<List<dynamic>>('readLegacyAccounts');
      if (result != null && result.isNotEmpty) {
        final migrated = <EmoncmsAccount>[];
        String? currentId;
        for (final entry in result.whereType<Map>()) {
          final id = entry['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString();
          migrated.add(EmoncmsAccount(
            id: id,
            name: entry['name']?.toString() ?? 'Emoncms',
            host: entry['url']?.toString() ?? 'emoncms.org',
            apiKey: entry['apiKey']?.toString() ?? '',
            useSsl: entry['useSsl'] as bool? ?? true,
          ));
          if (entry['isCurrent'] == true) {
            currentId = id;
          }
        }
        if (migrated.isNotEmpty) {
          _accounts = migrated;
          _activeAccountId = currentId ?? migrated.first.id;
          await _persistAccounts();
        }
      }
    } catch (_) {
      // Ignore if running in tests or platform channel unavailable.
    } finally {
      await prefs.setBool(_prefsLegacyMigratedKey, true);
    }
  }

  void setDestination(AppDestination dest, {bool recordHistory = true}) {
    if (_destination == dest) return;
    if (recordHistory) {
      if (_navigationHistory.isEmpty || _navigationHistory.last != _destination) {
        _navigationHistory.add(_destination);
        if (_navigationHistory.length > _maxNavigationHistory) {
          _navigationHistory.removeAt(0);
        }
      }
    } else {
      _navigationHistory.clear();
    }
    _destination = dest;
    notifyListeners();
  }

  /// Navigates back to the previous in-app destination if history is non-empty.
  /// Returns `true` if navigation occurred, or `false` when already at the root screen.
  bool goBack() {
    if (_navigationHistory.isEmpty) return false;
    _destination = _navigationHistory.removeLast();
    notifyListeners();
    return true;
  }

  Future<void> selectAccount(String id) async {
    if (_activeAccountId == id) return;
    _activeAccountId = id;
    _feeds = [];
    _apps = [];
    _dashboards = [];
    _savedGraphs = [];
    _feedsError = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsActiveAccountKey, id);
    notifyListeners();
    await refreshFeeds();
  }

  Future<void> saveAccount(EmoncmsAccount account) async {
    final idx = _accounts.indexWhere((a) => a.id == account.id);
    if (idx >= 0) {
      _accounts[idx] = account;
    } else {
      _accounts.add(account);
    }
    _activeAccountId ??= account.id;
    await _persistAccounts();
    notifyListeners();

    if (activeAccount?.id == account.id && account.isConfigured) {
      await refreshFeeds();
    }
  }

  Future<void> updateFeedOverride(String roleKey, int? feedId) async {
    final current = activeAccount;
    if (current == null) return;
    final updated = Map<String, int>.from(current.feedOverrides);
    if (feedId == null || feedId <= 0) {
      updated.remove(roleKey);
    } else {
      updated[roleKey] = feedId;
    }
    await saveAccount(current.copyWith(feedOverrides: updated));
  }

  Future<void> deleteAccount(String id) async {
    _accounts.removeWhere((a) => a.id == id);
    if (_activeAccountId == id) {
      _activeAccountId = _accounts.isNotEmpty ? _accounts.first.id : null;
      _feeds = [];
      _apps = [];
      _dashboards = [];
      _savedGraphs = [];
      _feedsError = null;
    }
    await _persistAccounts();
    notifyListeners();
    if (activeAccount != null && activeAccount!.isConfigured) {
      await refreshFeeds();
    }
  }

  /// Refreshes feeds, configured Emoncms apps, dashboards, and saved graphs for the active account.
  Future<void> refreshFeeds() async {
    final account = activeAccount;
    if (account == null || !account.isConfigured) {
      _feeds = [];
      _apps = [];
      _dashboards = [];
      _savedGraphs = [];
      _feedsError = null;
      notifyListeners();
      return;
    }

    _loadingFeeds = true;
    _feedsError = null;
    notifyListeners();

    try {
      final fetched = await api.fetchFeeds(account);
      fetched.sort((a, b) {
        final tagCmp = a.tag.toLowerCase().compareTo(b.tag.toLowerCase());
        return tagCmp != 0 ? tagCmp : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      _feeds = fetched;
      _feedsError = null;

      // Load optional Emoncms modules in parallel without failing feeds if a module isn't installed.
      final optional = await Future.wait([
        api.fetchApps(account).catchError((_) => <EmoncmsAppEntry>[]),
        api.fetchDashboards(account).catchError((_) => <EmoncmsDashboard>[]),
        api.fetchSavedGraphs(account).catchError((_) => <EmoncmsSavedGraph>[]),
      ]);
      _apps = optional[0] as List<EmoncmsAppEntry>;
      _dashboards = optional[1] as List<EmoncmsDashboard>;
      _savedGraphs = optional[2] as List<EmoncmsSavedGraph>;
      _refreshAndroidHomeWidgets();
      _maybeFetchGravatar(account);
    } catch (e) {
      _feedsError = e.toString();
    } finally {
      _loadingFeeds = false;
      notifyListeners();
    }
  }

  void _maybeFetchGravatar(EmoncmsAccount account) {
    if (account.gravatarHash != null || _gravatarCheckedAccounts.contains(account.id)) {
      return;
    }
    _gravatarCheckedAccounts.add(account.id);
    api.fetchGravatarHash(account).then((hash) async {
      if (hash == null || hash.isEmpty) return;
      final idx = _accounts.indexWhere((a) => a.id == account.id);
      if (idx < 0 || _accounts[idx].gravatarHash == hash) return;
      _accounts[idx] = _accounts[idx].copyWith(gravatarHash: hash);
      await _persistAccounts();
      notifyListeners();
    }).catchError((_) {});
  }

  void _refreshAndroidHomeWidgets() {
    if (!Platform.isAndroid) return;
    _migrationChannel.invokeMethod<void>('refreshWidgets').catchError((_) {});
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    _keepScreenOn = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsKeepScreenOnKey, enabled);
    await _applyWakelock();
    notifyListeners();
  }

  /// Enables or disables immersive Full Screen mode.
  /// Automatically enables Keep Screen On (wakelock) while active and restores
  /// the user's saved Keep Screen On preference when exiting Full Screen.
  Future<void> setFullScreen(bool enabled) async {
    if (_isFullScreen == enabled) return;
    _isFullScreen = enabled;
    _fullScreenEnteredAt = enabled ? DateTime.now() : null;
    notifyListeners();
    await _applySystemUiMode();
    await _applyWakelock();
  }

  Future<void> toggleFullScreen() => setFullScreen(!_isFullScreen);

  Future<void> setRefreshSeconds(int seconds) async {
    _refreshSeconds = seconds;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefsRefreshSecondsKey, seconds);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefsThemeModeKey, mode.index);
    notifyListeners();
  }

  Future<void> setShowFeedTagOnGraphs(bool value) async {
    if (_showFeedTagOnGraphs == value) return;
    _showFeedTagOnGraphs = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsShowFeedTagOnGraphsKey, value);
    notifyListeners();
  }

  Future<void> setAppsDashboardsOrder(List<AppDestination> order) async {
    final normalized = normalizeAppsDashboardsOrder(order.map((d) => d.name));
    _appsDashboardsOrder = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsMenuOrderKey, normalized.map((d) => d.name).toList());
    notifyListeners();
  }

  Future<void> reorderAppsDashboards(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _appsDashboardsOrder.length) return;
    final target = newIndex.clamp(0, _appsDashboardsOrder.length - 1);
    if (oldIndex == target) return;
    final updated = List<AppDestination>.from(_appsDashboardsOrder);
    final moved = updated.removeAt(oldIndex);
    updated.insert(target, moved);
    await setAppsDashboardsOrder(updated);
  }

  Future<void> resetAppsDashboardsOrder() async {
    await setAppsDashboardsOrder(defaultAppsDashboardsOrder);
  }

  Future<void> _applySystemUiMode() async {
    try {
      if (_isFullScreen) {
        SystemChrome.setSystemUIChangeCallback((systemOverlaysAreVisible) async {
          if (!_isFullScreen || !systemOverlaysAreVisible) return;
          final enteredAt = _fullScreenEnteredAt;
          if (enteredAt != null &&
              DateTime.now().difference(enteredAt) < const Duration(milliseconds: 800)) {
            return;
          }
          await setFullScreen(false);
        }).catchError((_) {});
      } else {
        SystemChrome.setSystemUIChangeCallback(null).catchError((_) {});
      }
      await SystemChrome.setEnabledSystemUIMode(
        _isFullScreen ? SystemUiMode.immersive : SystemUiMode.edgeToEdge,
      );
    } catch (_) {
      // Ignored on platforms/tests where system UI chrome is unavailable.
    }
  }

  Future<void> _applyWakelock() async {
    try {
      await WakelockPlus.toggle(enable: effectiveKeepScreenOn)
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // Ignored on platforms/tests without wakelock plugin.
    }
  }

  Future<void> _persistAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsAccountsKey, EmoncmsAccount.encodeList(_accounts));
    if (_activeAccountId != null) {
      await prefs.setString(_prefsActiveAccountKey, _activeAccountId!);
    } else {
      await prefs.remove(_prefsActiveAccountKey);
    }
  }
}
