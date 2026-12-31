import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/emoncms_account.dart';
import '../models/emoncms_extras.dart';
import '../models/emoncms_feed.dart';
import 'credential_store.dart';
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
  AppState({
    EmoncmsApi? api,
    CredentialStore? credentialStore,
    this.isAndroidOverride,
  })  : api = api ?? EmoncmsApi(),
        credentialStore = credentialStore ?? const PlatformSecureCredentialStore();

  static const _prefsAccountsKey = 'emoncms_v3_accounts';
  static const _prefsActiveAccountKey = 'emoncms_v3_active_account';
  static const _prefsKeepScreenOnKey = 'emoncms_v3_keep_screen_on';
  static const _prefsRefreshSecondsKey = 'emoncms_v3_refresh_seconds';
  static const _prefsThemeModeKey = 'emoncms_v3_theme_mode';
  static const _prefsShowFeedTagOnGraphsKey = 'emoncms_v3_show_feed_tag_on_graphs';
  static const _prefsGravatarEnabledKey = 'emoncms_v3_gravatar_enabled';
  static const _prefsMenuOrderKey = 'emoncms_v3_apps_dashboards_order';
  static const _prefsLegacyMigratedKey = 'emoncms_v3_legacy_migrated';
  static const _prefsLegacyCleanedKey = 'emoncms_v3_legacy_cleaned';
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
  final CredentialStore credentialStore;
  final bool? isAndroidOverride;

  bool get _isAndroid => isAndroidOverride ?? Platform.isAndroid;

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
  bool _gravatarEnabled = true;
  bool _credentialLoadFailed = false;
  List<AppDestination> _appsDashboardsOrder =
      List<AppDestination>.from(defaultAppsDashboardsOrder);
  AppDestination _destination = defaultAppsDashboardsOrder.first;
  final List<AppDestination> _navigationHistory = [];
  final Set<String> _gravatarCheckedAccounts = {};
  Future<void> _accountMutationTail = Future<void>.value();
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
  bool get gravatarEnabled => _gravatarEnabled;
  bool get credentialLoadFailed => _credentialLoadFailed;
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
    // Load active account ID before any migration persistence so we never clear it.
    _activeAccountId = prefs.getString(_prefsActiveAccountKey);
    _keepScreenOn = prefs.getBool(_prefsKeepScreenOnKey) ?? false;
    _refreshSeconds = prefs.getInt(_prefsRefreshSecondsKey) ?? 10;
    final themeIndex = prefs.getInt(_prefsThemeModeKey) ?? ThemeMode.dark.index;
    _themeMode = ThemeMode.values[themeIndex.clamp(0, ThemeMode.values.length - 1)];
    _showFeedTagOnGraphs = prefs.getBool(_prefsShowFeedTagOnGraphsKey) ?? false;
    _gravatarEnabled = prefs.getBool(_prefsGravatarEnabledKey) ?? true;
    _appsDashboardsOrder = normalizeAppsDashboardsOrder(prefs.getStringList(_prefsMenuOrderKey));

    final rawAccountsJson = prefs.getString(_prefsAccountsKey) ?? '';
    final loadedAccounts = EmoncmsAccount.decodeList(rawAccountsJson);
    final loadResult = await credentialStore.loadAll();
    _credentialLoadFailed = loadResult.status == CredentialLoadStatus.failed;
    final storedSecrets =
        loadResult.status == CredentialLoadStatus.loaded ? loadResult.credentials : null;

    var needsSecretMigration = false;
    _accounts = loadedAccounts.map((account) {
      final hasPlaintextSecrets =
          account.apiKey.trim().isNotEmpty || (account.writeApiKey?.trim().isNotEmpty ?? false);
      if (hasPlaintextSecrets && loadResult.status == CredentialLoadStatus.loaded) {
        needsSecretMigration = true;
      }
      final secure = storedSecrets?[account.id];
      if (secure == null) return account;
      return account.copyWith(
        apiKey: secure.apiKey.isNotEmpty ? secure.apiKey : account.apiKey,
        writeApiKey: (secure.writeApiKey != null && secure.writeApiKey!.isNotEmpty)
            ? secure.writeApiKey
            : account.writeApiKey,
      );
    }).toList();

    var secureMigrationSucceeded = !needsSecretMigration;
    if (needsSecretMigration) {
      try {
        await _persistAccounts();
        secureMigrationSucceeded = true;
      } on CredentialStorageException {
        secureMigrationSucceeded = false;
      }
    }

    if (_accounts.isEmpty &&
        !_credentialLoadFailed &&
        !(prefs.getBool(_prefsLegacyMigratedKey) ?? false)) {
      await _migrateLegacyAndroidAccounts(prefs);
    }

    if (_isAndroid) {
      // Scrub legacy plaintext credentials from widget preferences locally without waiting for network.
      await _migrationChannel.invokeMethod<void>('scrubLegacyWidgetCredentials').catchError((_) {});
      // Re-bind placed widget views/PendingIntents so widgets upgraded from older releases respond to refresh taps.
      _migrationChannel.invokeMethod<void>('rebindWidgets').catchError((_) {});
      // Also clean up legacy v2.x preference files for users who upgraded from earlier v3.x builds,
      // only after verifying secure storage contains every current account's credentials.
      if (_accounts.isNotEmpty &&
          !_credentialLoadFailed &&
          secureMigrationSucceeded &&
          !(prefs.getBool(_prefsLegacyCleanedKey) ?? false)) {
        await _clearLegacyAndroidPrefs(prefs);
      }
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

  /// Re-reads secure storage and confirms every current account's credentials
  /// are actually present before deleting potentially recoverable legacy Android prefs.
  Future<bool> _hasAllCurrentAccountCredentialsInSecureStore() async {
    if (_accounts.isEmpty || _credentialLoadFailed) return false;
    final verified = await credentialStore.loadAll();
    if (verified.status != CredentialLoadStatus.loaded) return false;
    for (final account in _accounts) {
      final stored = verified.credentials[account.id];
      if (stored == null || stored.apiKey.trim().isEmpty) {
        return false;
      }
      final expectedApiKey = account.apiKey.trim();
      if (expectedApiKey.isNotEmpty && stored.apiKey.trim() != expectedApiKey) {
        return false;
      }
      final expectedWriteKey = account.writeApiKey?.trim() ?? '';
      if (expectedWriteKey.isNotEmpty &&
          (stored.writeApiKey?.trim() ?? '') != expectedWriteKey) {
        return false;
      }
    }
    return true;
  }

  Future<void> _clearLegacyAndroidPrefs(SharedPreferences prefs) async {
    if (!await _hasAllCurrentAccountCredentialsInSecureStore()) {
      return;
    }
    try {
      final cleared = await _migrationChannel.invokeMethod<bool>('clearLegacyAccounts');
      if (cleared == true) {
        await prefs.setBool(_prefsLegacyCleanedKey, true);
      }
    } catch (_) {
      // Ignore if platform channel unavailable (e.g. unit/widget tests).
    }
  }

  Future<void> _migrateLegacyAndroidAccounts(SharedPreferences prefs) async {
    if (!_isAndroid) {
      await prefs.setBool(_prefsLegacyMigratedKey, true);
      return;
    }
    var migratedSuccessfully = true;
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
          final nextActive = currentId ?? migrated.first.id;
          await _persistAccounts(
            accountsOverride: migrated,
            activeAccountIdOverride: nextActive,
          );
          _accounts = migrated;
          _activeAccountId = nextActive;
          await _clearLegacyAndroidPrefs(prefs);
        }
      }
    } on CredentialStorageException {
      migratedSuccessfully = false;
    } catch (_) {
      // Ignore if running in tests or platform channel unavailable.
    } finally {
      if (migratedSuccessfully) {
        await prefs.setBool(_prefsLegacyMigratedKey, true);
      }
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

  /// Serializes snapshot creation, account list/active-ID mutation, credential
  /// persistence, and in-memory publication so concurrent saves, deletions,
  /// account switches, and background Gravatar lookups cannot interleave or
  /// persist stale snapshots.
  Future<T> _enqueueAccountMutation<T>(Future<T> Function() action) {
    final previous = _accountMutationTail;
    final completer = Completer<void>();
    _accountMutationTail = completer.future;

    Future<T> run() async {
      await previous;
      try {
        return await action();
      } finally {
        completer.complete();
      }
    }

    return run();
  }

  Future<bool> _commitAccountLocked(EmoncmsAccount account) async {
    final nextAccounts = List<EmoncmsAccount>.from(_accounts);
    final idx = nextAccounts.indexWhere((a) => a.id == account.id);
    if (idx >= 0) {
      nextAccounts[idx] = account;
    } else {
      nextAccounts.add(account);
    }
    final nextActiveId = _activeAccountId ?? account.id;

    await _persistAccounts(
      accountsOverride: nextAccounts,
      activeAccountIdOverride: nextActiveId,
    );
    _accounts = nextAccounts;
    _activeAccountId = nextActiveId;
    if (account.gravatarDisabled) {
      _gravatarCheckedAccounts.add(account.id);
    }
    _refreshAndroidHomeWidgets();
    notifyListeners();
    return activeAccount?.id == account.id && account.isConfigured;
  }

  Future<void> selectAccount(String id) async {
    final switched = await _enqueueAccountMutation<bool>(() async {
      if (_activeAccountId == id) return false;
      if (!_accounts.any((a) => a.id == id)) return false;
      _activeAccountId = id;
      _feeds = [];
      _apps = [];
      _dashboards = [];
      _savedGraphs = [];
      _feedsError = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsActiveAccountKey, id);
      notifyListeners();
      return true;
    });
    if (switched) {
      await refreshFeeds();
    }
  }

  Future<void> saveAccount(EmoncmsAccount account) async {
    final shouldRefresh = await _enqueueAccountMutation<bool>(
      () => _commitAccountLocked(account),
    );
    if (shouldRefresh) {
      await refreshFeeds();
    }
  }

  Future<void> updateFeedOverride(String roleKey, int? feedId) async {
    final shouldRefresh = await _enqueueAccountMutation<bool>(() async {
      final current = activeAccount;
      if (current == null) return false;
      final updated = Map<String, int>.from(current.feedOverrides);
      if (feedId == null || feedId <= 0) {
        updated.remove(roleKey);
      } else {
        updated[roleKey] = feedId;
      }
      return _commitAccountLocked(current.copyWith(feedOverrides: updated));
    });
    if (shouldRefresh) {
      await refreshFeeds();
    }
  }

  Future<void> deleteAccount(String id) async {
    final shouldRefresh = await _enqueueAccountMutation<bool>(() async {
      final nextAccounts = _accounts.where((a) => a.id != id).toList();
      final removingActive = _activeAccountId == id;
      final nextActiveId = removingActive
          ? (nextAccounts.isNotEmpty ? nextAccounts.first.id : null)
          : _activeAccountId;

      await _persistAccounts(
        accountsOverride: nextAccounts,
        activeAccountIdOverride: nextActiveId,
        clearActiveAccountId: nextActiveId == null,
      );

      _accounts = nextAccounts;
      _activeAccountId = nextActiveId;
      _gravatarCheckedAccounts.remove(id);
      if (removingActive) {
        _feeds = [];
        _apps = [];
        _dashboards = [];
        _savedGraphs = [];
        _feedsError = null;
      }
      _clearAndroidWidgetsForAccount(id);
      _clearWebViewData();
      notifyListeners();
      return activeAccount != null && activeAccount!.isConfigured;
    });
    if (shouldRefresh) {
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
      _syncAndroidHomeWidgetsWithFeeds(account.id, fetched);

      // Load optional Emoncms modules in parallel without failing feeds if a module isn't installed.
      final optional = await Future.wait([
        api.fetchApps(account).catchError((_) => <EmoncmsAppEntry>[]),
        api.fetchDashboards(account).catchError((_) => <EmoncmsDashboard>[]),
        api.fetchSavedGraphs(account).catchError((_) => <EmoncmsSavedGraph>[]),
      ]);
      _apps = optional[0] as List<EmoncmsAppEntry>;
      _dashboards = optional[1] as List<EmoncmsDashboard>;
      _savedGraphs = optional[2] as List<EmoncmsSavedGraph>;
      _maybeFetchGravatar(account);
    } catch (e) {
      _feedsError = EmoncmsApi.sanitizeErrorMessage(e);
    } finally {
      _loadingFeeds = false;
      notifyListeners();
    }
  }

  void _maybeFetchGravatar(EmoncmsAccount account) {
    if (!_gravatarEnabled ||
        account.gravatarDisabled ||
        account.gravatarHash != null ||
        _gravatarCheckedAccounts.contains(account.id)) {
      return;
    }
    _gravatarCheckedAccounts.add(account.id);
    api.fetchGravatarHash(account).then((hash) async {
      if (hash == null || hash.isEmpty) return;
      await _enqueueAccountMutation<void>(() async {
        if (_credentialLoadFailed || !_gravatarEnabled) return;
        final idx = _accounts.indexWhere((a) => a.id == account.id);
        if (idx < 0) return;
        final current = _accounts[idx];
        // Skip if account was edited, opted out of Gravatar, or already has a Gravatar hash.
        if (current.gravatarDisabled ||
            current.gravatarHash != null ||
            current.host != account.host ||
            current.apiKey != account.apiKey) {
          return;
        }
        final nextAccounts = List<EmoncmsAccount>.from(_accounts);
        nextAccounts[idx] = current.copyWith(gravatarHash: hash);
        await _persistAccounts(accountsOverride: nextAccounts);
        _accounts = nextAccounts;
        notifyListeners();
      });
    }).catchError((_) {});
  }

  void _refreshAndroidHomeWidgets() {
    if (!_isAndroid) return;
    _migrationChannel.invokeMethod<void>('refreshWidgets').catchError((_) {});
  }

  void _syncAndroidHomeWidgetsWithFeeds(String accountId, List<EmoncmsFeed> feeds) {
    if (!_isAndroid) return;
    final values = <String, double>{};
    for (final feed in feeds) {
      final v = feed.value;
      if (v != null && v.isFinite) {
        values[feed.id.toString()] = v;
      }
    }
    if (values.isEmpty) {
      _refreshAndroidHomeWidgets();
      return;
    }
    _migrationChannel
        .invokeMethod<void>('syncWidgetsWithFeeds', {
          'accountId': accountId,
          'values': values,
        })
        .catchError((_) {});
  }

  void _clearAndroidWidgetsForAccount(String accountId) {
    if (!_isAndroid) return;
    _migrationChannel
        .invokeMethod<void>('clearWidgetsForAccount', {'accountId': accountId})
        .catchError((_) {});
  }

  void _clearWebViewData() {
    if (Platform.isAndroid) {
      _migrationChannel.invokeMethod<void>('clearWebViewData').catchError((_) {});
    }
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        WebViewCookieManager().clearCookies().catchError((_) => false);
      } catch (_) {
        // Ignored when WebView platform is unavailable (e.g. unit/widget tests).
      }
    }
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

  Future<void> setGravatarEnabled(bool value) async {
    if (_gravatarEnabled == value) return;
    _gravatarEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsGravatarEnabledKey, value);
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

  Future<void> _persistAccounts({
    List<EmoncmsAccount>? accountsOverride,
    String? activeAccountIdOverride,
    bool clearActiveAccountId = false,
  }) async {
    if (_credentialLoadFailed) {
      throw const CredentialStorageException(
        'Secure credential storage failed to load on startup. Restart the app before modifying accounts.',
      );
    }

    final targetAccounts = accountsOverride ?? _accounts;
    final targetActiveId =
        clearActiveAccountId ? null : (activeAccountIdOverride ?? _activeAccountId);

    final secrets = <String, AccountCredentials>{
      for (final a in targetAccounts)
        a.id: AccountCredentials(apiKey: a.apiKey, writeApiKey: a.writeApiKey),
    };
    final saveStatus = await credentialStore.saveAll(secrets);
    if (saveStatus == CredentialSaveStatus.failed) {
      throw const CredentialStorageException(
        'Could not save API keys to secure device storage. Existing accounts were preserved.',
      );
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsAccountsKey,
      EmoncmsAccount.encodeList(
        targetAccounts,
        includeSecrets: saveStatus == CredentialSaveStatus.unsupported,
      ),
    );
    if (targetActiveId != null) {
      await prefs.setString(_prefsActiveAccountKey, targetActiveId);
    } else {
      await prefs.remove(_prefsActiveAccountKey);
    }
  }
}
