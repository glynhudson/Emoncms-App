import 'dart:async';
import 'dart:convert';

import 'package:emoncms_app/main.dart';
import 'package:emoncms_app/models/emoncms_account.dart';
import 'package:emoncms_app/models/emoncms_extras.dart';
import 'package:emoncms_app/models/emoncms_feed.dart';
import 'package:emoncms_app/screens/accounts_screen.dart';
import 'package:emoncms_app/screens/feed_graph_screen.dart';
import 'package:emoncms_app/screens/settings_screen.dart';
import 'package:emoncms_app/services/app_state.dart';
import 'package:emoncms_app/services/credential_store.dart';
import 'package:emoncms_app/services/emoncms_api.dart';
import 'package:emoncms_app/utils/gravatar.dart';
import 'package:emoncms_app/widgets/account_avatar.dart';
import 'package:emoncms_app/widgets/app_drawer.dart';
import 'package:emoncms_app/widgets/emoncms_web_view.dart';
import 'package:emoncms_app/widgets/feed_mapping_sheet.dart';
import 'package:emoncms_app/widgets/full_screen_overlay.dart';
import 'package:emoncms_app/widgets/time_series_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('EmoncmsAccount QR parsing & writeApiKey persistence', () {
    test('parses standard emoncms.org HTTPS QR URL', () {
      final parsed = EmoncmsAccount.parseQrCode(
        'https://emoncms.org/app?readkey=abc123def456#myelectric',
      );
      expect(parsed, isNotNull);
      expect(parsed!.useSsl, isTrue);
      expect(parsed.host, 'emoncms.org');
      expect(parsed.apiKey, 'abc123def456');
    });

    test('parses local HTTP emonPi QR URL with subpath', () {
      final parsed = EmoncmsAccount.parseQrCode(
        'http://192.168.1.50/emoncms/app?readkey=deadbeef01#myelectric',
      );
      expect(parsed, isNotNull);
      expect(parsed!.useSsl, isFalse);
      expect(parsed.host, '192.168.1.50/emoncms');
      expect(parsed.apiKey, 'deadbeef01');
    });

    test('returns null on invalid QR URLs', () {
      expect(EmoncmsAccount.parseQrCode('https://example.com'), isNull);
      expect(EmoncmsAccount.parseQrCode('not a url'), isNull);
    });

    test('round-trips writeApiKey and canWrite flag', () {
      const readOnly = EmoncmsAccount(
        id: '1',
        name: 'RO',
        host: 'emoncms.org',
        apiKey: 'readkey123',
      );
      expect(readOnly.canWrite, isFalse);

      final upgraded = readOnly.copyWith(writeApiKey: 'writekey456');
      expect(upgraded.canWrite, isTrue);

      final decoded = EmoncmsAccount.decodeList(EmoncmsAccount.encodeList([readOnly, upgraded]));
      expect(decoded[0].canWrite, isFalse);
      expect(decoded[1].canWrite, isTrue);
      expect(decoded[1].writeApiKey, 'writekey456');
    });
  });

  group('WebView URL builders', () {
    const account = EmoncmsAccount(
      id: '1',
      name: 'Main',
      host: 'emoncms.org',
      apiKey: 'test_read_api_key_placeholder',
      useSsl: true,
    );

    test('builds embedded app WebView URLs with embed=1 to hide Emoncms top bar', () {
      expect(
        EmoncmsApi.buildAppViewUrl(account, 'MyHeatpump').toString(),
        'https://emoncms.org/app/view?name=MyHeatpump&readkey=test_read_api_key_placeholder&embed=1',
      );
      expect(
        EmoncmsApi.buildAppViewUrl(account, 'MyElectricFlow').toString(),
        'https://emoncms.org/app/view?name=MyElectricFlow&readkey=test_read_api_key_placeholder&embed=1',
      );
      expect(
        EmoncmsApi.buildAppViewUrl(account, 'MySolar').toString(),
        'https://emoncms.org/app/view?name=MySolar&readkey=test_read_api_key_placeholder&embed=1',
      );
    });

    test('builds Dashboard WebView URL with embed=1 and readkey', () {
      const dash = EmoncmsDashboard(id: 42, name: 'Home Overview');
      expect(
        EmoncmsApi.buildDashboardViewUrl(account, dash).toString(),
        'https://emoncms.org/dashboard/view?id=42&readkey=test_read_api_key_placeholder&embed=1',
      );
    });

    test('embedFixupJs hides Emoncms menu-top and loads missing Theme/css/svg-icons.css', () {
      expect(EmoncmsWebView.embedFixupJs, contains('.menu-top'));
      expect(EmoncmsWebView.embedFixupJs, contains('Theme/css/svg-icons.css'));
    });
  });

  group('EmoncmsSavedGraph parsing & CRUD API', () {
    test('parses feedlist, colors, scale, delta, span, and URL-encoded names', () {
      final graph = EmoncmsSavedGraph.fromJson({
        'id': '7',
        'name': 'Heatpump%20Temps',
        'start': 1700000000000,
        'end': 1700086400000,
        'floatingtime': 1,
        'feedlist': [
          {
            'id': '101',
            'name': 'Flow Temp',
            'color': 'ff3300',
            'fill': 1,
            'scale': '1.0',
            'delta': 0,
            'yaxis': 1,
          },
          {
            'id': 102,
            'name': 'Daily kWh',
            'color': '#3399ff',
            'fill': 0,
            'scale': 0.001,
            'delta': 1,
            'yaxis': 2,
          },
        ],
      });

      expect(graph.id, 7);
      expect(graph.name, 'Heatpump Temps');
      expect(graph.savedSpan, const Duration(hours: 24));
      expect(graph.feeds.length, 2);
      expect(graph.feeds[0].feedId, 101);
      expect(graph.feeds[0].fill, isTrue);
      expect(graph.feeds[0].parsedColor, isNotNull);
      expect(graph.feeds[1].delta, isTrue);
      expect(graph.feeds[1].scale, closeTo(0.001, 1e-9));
    });

    test('createSavedGraph, updateSavedGraph, and deleteSavedGraph send expected Emoncms requests', () async {
      final recorded = <http.Request>[];
      final client = MockClient((req) async {
        recorded.add(req);
        if (req.url.path.endsWith('/graph/create.json')) {
          return http.Response(jsonEncode({'success': true, 'message': 'graph saved id:42'}), 200);
        }
        if (req.url.path.endsWith('/graph/update.json')) {
          return http.Response(jsonEncode({'success': true, 'message': 'updated'}), 200);
        }
        if (req.url.path.endsWith('/graph/delete.json')) {
          return http.Response(jsonEncode({'success': true, 'message': 'deleted'}), 200);
        }
        return http.Response('not found', 404);
      });

      final api = EmoncmsApi(client: client);
      const rwAccount = EmoncmsAccount(
        id: '1',
        name: 'RW',
        host: 'emoncms.org',
        apiKey: 'read_key_123',
        writeApiKey: 'write_key_999',
      );

      final payload = EmoncmsSavedGraph.buildPayload(
        name: 'Solar & Grid',
        feeds: const [
          SavedGraphFeed(feedId: 10, name: 'Solar', colorHex: 'facc15'),
          SavedGraphFeed(feedId: 11, name: 'Grid', colorHex: '3399ff'),
        ],
        startMs: 1700000000000,
        endMs: 1700086400000,
      );

      final createdId = await api.createSavedGraph(rwAccount, payload);
      expect(createdId, 42);
      expect(recorded[0].url.queryParameters.containsKey('apikey'), isFalse);
      expect(recorded[0].headers['Authorization'], 'Bearer write_key_999');
      expect(recorded[0].bodyFields['apikey'], 'write_key_999');
      expect(recorded[0].bodyFields['data'], contains('Solar%20%26%20Grid'));

      await api.updateSavedGraph(rwAccount, 42, {...payload, 'name': 'Renamed Graph'});
      expect(recorded[1].url.queryParameters.containsKey('apikey'), isFalse);
      expect(recorded[1].headers['Authorization'], 'Bearer write_key_999');
      expect(recorded[1].bodyFields['id'], '42');
      expect(recorded[1].bodyFields['data'], contains('Renamed%20Graph'));

      await api.deleteSavedGraph(rwAccount, 42);
      expect(recorded[2].url.path, '/graph/delete.json');
      expect(recorded[2].url.queryParameters.containsKey('apikey'), isFalse);
      expect(recorded[2].headers['Authorization'], 'Bearer write_key_999');
      expect(recorded[2].bodyFields['id'], '42');
    });

    test('graph write API throws when account has no writeApiKey', () async {
      final api = EmoncmsApi(client: MockClient((_) async => http.Response('{}', 200)));
      const roAccount = EmoncmsAccount(
        id: '1',
        name: 'RO',
        host: 'emoncms.org',
        apiKey: 'read_only',
      );
      expect(
        () => api.deleteSavedGraph(roAccount, 5),
        throwsA(isA<EmoncmsApiException>()),
      );
    });
  });

  group('EmoncmsApi.resolveFeed', () {
    const feeds = [
      EmoncmsFeed(id: 1, name: 'use', tag: 'Home', engine: 5, value: 450),
      EmoncmsFeed(id: 2, name: 'heatpump_elec', tag: 'Heatpump', engine: 5, value: 820),
      EmoncmsFeed(id: 3, name: 'heatpump_heat', tag: 'Heatpump', engine: 5, value: 3200),
    ];

    test('matches by explicit override ID first', () {
      final f = EmoncmsApi.resolveFeed(
        feeds,
        overrideId: 3,
        candidateNames: const ['use'],
      );
      expect(f?.id, 3);
    });

    test('matches by exact candidate name case-insensitively', () {
      final f = EmoncmsApi.resolveFeed(
        feeds,
        candidateNames: const ['HEATPUMP_ELEC'],
      );
      expect(f?.id, 2);
    });
  });

  testWidgets('EmoncmsApp renders updated hamburger navigation drawer', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(EmoncmsApp(appState: state));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Open navigation menu'), findsOneWidget);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    expect(find.text('My Electric'), findsOneWidget);
    expect(find.text('All Apps'), findsOneWidget);
    expect(find.text('My Electric Flow'), findsOneWidget);
    expect(find.text('My Heatpump'), findsOneWidget);
    expect(find.text('Dashboards'), findsOneWidget);
    await tester.drag(find.byType(NavigationDrawer), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.text('All Feeds'), findsOneWidget);
    expect(find.text('Saved Graphs'), findsOneWidget);
    expect(find.text('Accounts & Setup'), findsAtLeastNWidgets(1));
    expect(find.text('Settings'), findsOneWidget);
  });

  group('Full Screen View & automatic Keep Screen On', () {
    test('auto-enables effectiveKeepScreenOn in Full Screen and restores on exit', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();

      expect(state.keepScreenOn, isFalse);
      expect(state.isFullScreen, isFalse);
      expect(state.effectiveKeepScreenOn, isFalse);

      await state.setFullScreen(true);
      expect(state.isFullScreen, isTrue);
      expect(state.keepScreenOn, isFalse);
      expect(state.effectiveKeepScreenOn, isTrue);

      await state.setFullScreen(false);
      expect(state.isFullScreen, isFalse);
      expect(state.effectiveKeepScreenOn, isFalse);
    });

    testWidgets('Full Screen hides AppBar and exit button, shows hint, and exits on top swipe down',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();
      state.setDestination(AppDestination.myElectric, recordHistory: false);

      await tester.pumpWidget(EmoncmsApp(appState: state));
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);

      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(state.isFullScreen, isTrue);
      expect(state.effectiveKeepScreenOn, isTrue);
      expect(find.byType(AppBar), findsNothing);
      expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
      expect(find.text(kFullScreenEnabledMessage), findsOneWidget);

      // Let wakelock timeout and SnackBar settle.
      await tester.pump(const Duration(seconds: 4));

      // Swipe down from the top of the screen to exit Full Screen.
      await tester.drag(find.byKey(FullScreenExitOverlay.swipeZoneKey), const Offset(0, 80));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      expect(state.isFullScreen, isFalse);
      expect(state.effectiveKeepScreenOn, isFalse);
      expect(find.byType(AppBar), findsOneWidget);
    });
  });

  group('In-app Back Navigation', () {
    test('tracks destination history and allows going back until root', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();

      // App just opened: no history, cannot go back in-app.
      expect(state.canGoBack, isFalse);
      expect(state.goBack(), isFalse);

      state.setDestination(AppDestination.myElectric, recordHistory: false);
      expect(state.canGoBack, isFalse);

      state.setDestination(AppDestination.allFeeds);
      state.setDestination(AppDestination.savedGraphs);
      state.setDestination(AppDestination.settings);

      expect(state.destination, AppDestination.settings);
      expect(state.canGoBack, isTrue);

      expect(state.goBack(), isTrue);
      expect(state.destination, AppDestination.savedGraphs);

      expect(state.goBack(), isTrue);
      expect(state.destination, AppDestination.allFeeds);

      expect(state.goBack(), isTrue);
      expect(state.destination, AppDestination.myElectric);

      // Back at initial root screen — next back press should allow exiting the app.
      expect(state.canGoBack, isFalse);
      expect(state.goBack(), isFalse);
    });

    testWidgets('system back navigates to previous page, closes drawer first, and exits Full Screen first', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();
      state.setDestination(AppDestination.myElectric, recordHistory: false);

      await tester.pumpWidget(EmoncmsApp(appState: state));
      await tester.pumpAndSettle();

      PopScope findPopScope() =>
          tester.widget<PopScope>(find.byWidgetPredicate((w) => w is PopScope));

      // Root screen right after launch: PopScope allows exiting the app.
      expect(findPopScope().canPop, isTrue);

      // Navigate My Electric -> All Feeds -> Settings.
      state.setDestination(AppDestination.allFeeds);
      state.setDestination(AppDestination.settings);
      await tester.pumpAndSettle();

      expect(state.destination, AppDestination.settings);
      expect(findPopScope().canPop, isFalse);

      // Open drawer, press Back -> closes drawer without changing destination.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationDrawer), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NavigationDrawer), findsNothing);
      expect(state.destination, AppDestination.settings);

      // Press Back -> returns to All Feeds.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.destination, AppDestination.allFeeds);

      // Enter Full Screen on All Feeds via UI button, press Back -> exits Full Screen first.
      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(state.isFullScreen, isTrue);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(state.isFullScreen, isFalse);
      expect(state.destination, AppDestination.allFeeds);

      // Press Back again -> returns to My Electric (root).
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.destination, AppDestination.myElectric);
      expect(state.canGoBack, isFalse);
      expect(findPopScope().canPop, isTrue);
    });
  });

  group('Gravatar Account Logo', () {
    test('computes RFC SHA-256 hash, normalizes case/whitespace, and builds d=404 URL', () {
      // Standard SHA-256 test vector for "abc"
      expect(
        GravatarHelper.sha256Hex('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      // Official Gravatar SHA-256 example ("MyEmailAddress@example.com")
      const expected = '84059b07d4be67b806386c0aad8070a23f18836bbaae342275dc0a83414c32ee';
      expect(GravatarHelper.hashFromAddress('  MyEmailAddress@example.com  '), expected);
      expect(GravatarHelper.hashFromAddress(''), isNull);

      final url = GravatarHelper.buildAvatarUrl(expected, size: 128);
      expect(
        url.toString(),
        'https://www.gravatar.com/avatar/$expected?s=128&d=404&r=g',
      );
    });

    test('persists gravatarHash on EmoncmsAccount and fetches it during password login', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/user/auth.json')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'userid': 42,
              'apikey_read': 'read_123',
              'apikey_write': 'write_456',
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/user/login.json')) {
          return http.Response(
            jsonEncode({'success': true}),
            200,
            headers: {'set-cookie': 'EMONCMS_SESSID=abc123; path=/; HttpOnly'},
          );
        }
        if (req.url.path.endsWith('/user/get.json')) {
          expect(req.headers['Cookie'], contains('EMONCMS_SESSID=abc123'));
          return http.Response(
            jsonEncode({'id': '42', 'gravatar': 'MyEmailAddress@example.com'}),
            200,
          );
        }
        if (req.url.path.endsWith('/user/logout.json')) {
          return http.Response(jsonEncode({'success': true}), 200);
        }
        return http.Response('not found', 404);
      });

      final api = EmoncmsApi(client: client);
      final auth = await api.authenticate(
        host: 'emoncms.org',
        useSsl: true,
        username: 'demo',
        password: 'secret',
      );
      expect(
        auth.gravatarHash,
        '84059b07d4be67b806386c0aad8070a23f18836bbaae342275dc0a83414c32ee',
      );

      final account = EmoncmsAccount(
        id: '1',
        name: 'Home',
        host: 'emoncms.org',
        apiKey: auth.readApiKey,
        writeApiKey: auth.writeApiKey,
        gravatarHash: auth.gravatarHash,
      );
      final roundTrip = EmoncmsAccount.decodeList(EmoncmsAccount.encodeList([account])).first;
      expect(roundTrip.gravatarHash, auth.gravatarHash);
      expect(roundTrip.gravatarUrl?.queryParameters['d'], '404');
    });

    testWidgets('shows Gravatar Email field when adding subsequent accounts on both tabs', (
      tester,
    ) async {
      const existing = EmoncmsAccount(
        id: 'acc_1',
        name: 'First Account',
        host: 'emoncms.org',
        apiKey: 'read_key_1',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([existing]),
        'emoncms_v3_active_id': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });

      final state = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
      );
      await state.init();

      await tester.pumpWidget(
        MaterialApp(home: AccountEditorScreen(appState: state)),
      );
      await tester.pumpAndSettle();

      // Default tab when adding a subsequent account is Username & Password
      expect(find.text('Gravatar Email (optional)'), findsOneWidget);

      // Switch to API Key / QR tab — field must also be present
      await tester.tap(find.text('API Key / QR'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Gravatar Email (optional)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Gravatar Email (optional)'), findsOneWidget);
    });

    testWidgets('AppDrawer shows Emoncms logo at top and account avatar only in Active Account selector', (
      tester,
    ) async {
      const accounts = [
        EmoncmsAccount(
          id: 'acc_1',
          name: 'Home Energy',
          host: 'emoncms.org',
          apiKey: 'read_1',
        ),
        EmoncmsAccount(
          id: 'acc_2',
          name: 'Local emonPi',
          host: '192.168.1.50/emoncms',
          apiKey: 'read_2',
          useSsl: false,
        ),
      ];
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList(accounts),
        'emoncms_v3_active_id': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });

      final state = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
      );
      await state.init();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppDrawer(
              appState: state,
              onSelectDestination: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Top header always shows Emoncms brand + logo, not a duplicate AccountAvatar
      expect(find.text('Emoncms'), findsOneWidget);
      expect(find.text('Active Account'), findsOneWidget);
      // AccountAvatar is rendered ONLY inside the Active Account dropdown (one per account),
      // never duplicated in the top header.
      final dropdownAvatars = find.descendant(
        of: find.byType(DropdownButtonFormField<String>),
        matching: find.byType(AccountAvatar),
      );
      expect(dropdownAvatars, findsOneWidget);
      expect(find.byType(AccountAvatar), findsOneWidget);
    });
  });

  group('Graph Feed Tag Option', () {
    test('formats feed labels and tooltip lines with or without feed tag', () {
      const series = ChartSeries(
        label: 'power1',
        tag: 'emonpi',
        unit: 'W',
        color: Colors.blue,
        points: [],
      );

      expect(series.displayLabel(showTag: false), 'power1');
      expect(series.displayLabel(showTag: true), 'emonpi: power1');
      expect(
        TimeSeriesChart.formatTooltipLine(series, 420, showFeedTag: false),
        'power1: 420 W',
      );
      expect(
        TimeSeriesChart.formatTooltipLine(series, 420, showFeedTag: true),
        'emonpi: power1: 420 W',
      );

      // Untagged feed stays unchanged and already-prefixed labels are not duplicated
      expect(
        ChartSeries.formatLabel(name: 'power1', tag: '', showTag: true),
        'power1',
      );
      expect(
        ChartSeries.formatLabel(name: 'emonpi: power1', tag: 'emonpi', showTag: true),
        'emonpi: power1',
      );
    });

    test('persists showFeedTagOnGraphs preference in AppState', () async {
      SharedPreferences.setMockInitialValues({'emoncms_v3_refresh_seconds': 0});
      final state1 = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
      );
      await state1.init();
      expect(state1.showFeedTagOnGraphs, isFalse);

      await state1.setShowFeedTagOnGraphs(true);
      expect(state1.showFeedTagOnGraphs, isTrue);

      final state2 = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
      );
      await state2.init();
      expect(state2.showFeedTagOnGraphs, isTrue);
    });

    testWidgets('FeedGraphScreen toggles feed tag display in legend and cards and syncs with Settings', (
      tester,
    ) async {
      const account = EmoncmsAccount(
        id: 'acc_1',
        name: 'Home',
        host: 'emoncms.org',
        apiKey: 'read_key_123',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([account]),
        'emoncms_v3_active_id': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final sampleData = jsonEncode([
        [nowMs - 3600000, 310.0],
        [nowMs, 420.0],
      ]);

      final state = AppState(
        api: EmoncmsApi(
          client: MockClient((req) async {
            if (req.url.path.endsWith('/feed/data.json')) {
              return http.Response(sampleData, 200);
            }
            return http.Response('[]', 200);
          }),
        ),
      );
      await state.init();

      const feeds = [
        EmoncmsFeed(id: 1, name: 'power1', tag: 'emonpi', unit: 'W', value: 420, engine: 5),
        EmoncmsFeed(id: 2, name: 'power1', tag: 'emontx4', unit: 'W', value: 310, engine: 5),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: FeedGraphScreen(
            appState: state,
            initialFeeds: feeds,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially tags are hidden
      expect(find.text('emonpi: power1'), findsNothing);
      expect(find.text('emontx4: power1'), findsNothing);

      // Tap the Show feed tags chip directly on the graph screen
      await tester.tap(find.text('Show feed tags'));
      await tester.pumpAndSettle();

      expect(state.showFeedTagOnGraphs, isTrue);
      // Both feed tags appear inside the TimeSeriesChart legend
      expect(
        find.descendant(of: find.byType(TimeSeriesChart), matching: find.text('emonpi: power1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byType(TimeSeriesChart), matching: find.text('emontx4: power1')),
        findsOneWidget,
      );
      // Scroll down to also verify both summary cards below the chart
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('emonpi: power1'), findsAtLeastNWidgets(1));
      expect(find.text('emontx4: power1'), findsAtLeastNWidgets(1));

      // Verify SettingsScreen exposes the same persisted toggle
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SettingsScreen(appState: state)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Show Feed Tag on Graphs'), findsOneWidget);
      await tester.tap(find.text('Show Feed Tag on Graphs'));
      await tester.pumpAndSettle();
      expect(state.showFeedTagOnGraphs, isFalse);
    });
  });

  group('Customizable Menu Order & Startup Screen', () {
    test('uses requested default order and opens top item on app startup', () async {
      const account = EmoncmsAccount(
        id: 'acc_1',
        name: 'Home',
        host: 'emoncms.org',
        apiKey: 'read_key_123',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([account]),
        'emoncms_v3_active_account': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });

      final state1 = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
      );
      await state1.init();

      expect(state1.appsDashboardsOrder, const [
        AppDestination.myElectric,
        AppDestination.myElectricFlow,
        AppDestination.myHeatpump,
        AppDestination.apps,
        AppDestination.dashboards,
      ]);
      expect(state1.destination, AppDestination.myElectric);

      // Move My Heatpump (index 2) to the top (index 0)
      await state1.reorderAppsDashboards(2, 0);
      expect(state1.appsDashboardsOrder.first, AppDestination.myHeatpump);
      expect(state1.initialDestination, AppDestination.myHeatpump);

      // Re-open app with a fresh AppState — should open straight to My Heatpump
      final state2 = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
      );
      await state2.init();
      expect(state2.appsDashboardsOrder.first, AppDestination.myHeatpump);
      expect(state2.destination, AppDestination.myHeatpump);

      // Reset restores default order
      await state2.resetAppsDashboardsOrder();
      expect(state2.appsDashboardsOrder, AppState.defaultAppsDashboardsOrder);
    });

    test('normalizes partial, duplicate, or unknown saved menu order values safely', () {
      final normalized = AppState.normalizeAppsDashboardsOrder([
        'dashboards',
        'unknownItem',
        'dashboards',
        'myHeatpump',
      ]);
      expect(normalized, const [
        AppDestination.dashboards,
        AppDestination.myHeatpump,
        AppDestination.myElectric,
        AppDestination.myElectricFlow,
        AppDestination.apps,
      ]);
    });

    testWidgets('AppDrawer renders custom order, maps taps accurately, and opens reorder sheet', (
      tester,
    ) async {
      const account = EmoncmsAccount(
        id: 'acc_1',
        name: 'Home',
        host: 'emoncms.org',
        apiKey: 'read_key_123',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([account]),
        'emoncms_v3_active_account': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });

      final state = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
      );
      await state.init();

      await state.setAppsDashboardsOrder(const [
        AppDestination.myHeatpump,
        AppDestination.myElectricFlow,
        AppDestination.dashboards,
        AppDestination.myElectric,
        AppDestination.apps,
      ]);

      AppDestination? tapped;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: state,
              builder: (_, _) => AppDrawer(
                appState: state,
                onSelectDestination: (d) => tapped = d,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify vertical order matches custom order
      final yHeatpump = tester.getTopLeft(find.text('My Heatpump')).dy;
      final yFlow = tester.getTopLeft(find.text('My Electric Flow')).dy;
      final yDash = tester.getTopLeft(find.text('Dashboards')).dy;
      final yElectric = tester.getTopLeft(find.text('My Electric')).dy;
      final yApps = tester.getTopLeft(find.text('All Apps')).dy;
      expect(yHeatpump, lessThan(yFlow));
      expect(yFlow, lessThan(yDash));
      expect(yDash, lessThan(yElectric));
      expect(yElectric, lessThan(yApps));

      // Open the reorder sheet from the drawer button and move My Electric Flow to the top
      await tester.tap(find.byTooltip('Customize menu order'));
      await tester.pumpAndSettle();
      expect(find.text('Customize Menu Order'), findsOneWidget);
      expect(find.text('Startup'), findsOneWidget);

      await tester.tap(find.byTooltip('Move My Electric Flow up'));
      await tester.pumpAndSettle();
      expect(state.initialDestination, AppDestination.myElectricFlow);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Verify tapping a reordered item selects the exact destination (not enum index)
      await tester.tap(find.text('Dashboards'));
      await tester.pumpAndSettle();
      expect(tapped, AppDestination.dashboards);
    });
  });

  group('Security hardening', () {
    test('REST GET requests send Authorization Bearer header and omit apikey from URL query', () async {
      final recorded = <http.Request>[];
      final api = EmoncmsApi(
        client: MockClient((req) async {
          recorded.add(req);
          if (req.url.path.endsWith('/user/get.json')) {
            return http.Response(jsonEncode({'gravatar': 'user@example.com'}), 200);
          }
          return http.Response('[]', 200);
        }),
      );

      const account = EmoncmsAccount(
        id: '1',
        name: 'Main',
        host: 'emoncms.org',
        apiKey: 'secret_read_key',
        writeApiKey: 'secret_write_key',
      );

      await api.fetchFeeds(account);
      await api.fetchGravatarHash(account);

      expect(recorded.length, 2);
      expect(recorded[0].url.queryParameters.containsKey('apikey'), isFalse);
      expect(recorded[0].headers['Authorization'], 'Bearer secret_read_key');
      // fetchGravatarHash must never transmit writeApiKey
      expect(recorded[1].url.queryParameters.containsKey('apikey'), isFalse);
      expect(recorded[1].headers['Authorization'], 'Bearer secret_read_key');
    });

    test('sanitizeErrorMessage redacts API keys and strips ClientException URIs', () {
      final err = http.ClientException(
        'Connection closed before full header was received',
        Uri.parse('https://emoncms.org/graph/create.json?apikey=super_secret_rw_key'),
      );
      final sanitized = EmoncmsApi.sanitizeErrorMessage(err);
      expect(sanitized, isNot(contains('super_secret_rw_key')));
      expect(sanitized, isNot(contains('uri=')));
      expect(sanitized, contains('Connection closed'));

      final redacted = EmoncmsApi.redactSensitiveText(
        'Failed loading https://emoncms.org/app/view?readkey=abc123&password=pw',
      );
      expect(redacted, isNot(contains('abc123')));
      expect(redacted, isNot(contains('=pw')));
      expect(redacted, contains('readkey=[REDACTED]'));
    });

    test('authenticate rejects cleartext HTTP for emoncms.org and awaits logout on profile failure', () async {
      final calls = <String>[];
      final api = EmoncmsApi(
        client: MockClient((req) async {
          calls.add(req.url.path);
          if (req.url.path.endsWith('/user/auth.json')) {
            return http.Response(
              jsonEncode({'success': true, 'userid': 1, 'apikey_read': 'rk', 'apikey_write': 'wk'}),
              200,
            );
          }
          if (req.url.path.endsWith('/user/login.json')) {
            return http.Response(
              jsonEncode({'success': true}),
              200,
              headers: {
                'set-cookie': 'EMONCMS_SESSID=sess999; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Path=/; HttpOnly',
              },
            );
          }
          if (req.url.path.endsWith('/user/get.json')) {
            return http.Response('server error', 500);
          }
          if (req.url.path.endsWith('/user/logout.json')) {
            expect(req.headers['Cookie'], 'EMONCMS_SESSID=sess999');
            return http.Response(jsonEncode({'success': true}), 200);
          }
          return http.Response('not found', 404);
        }),
      );

      await expectLater(
        api.authenticate(
          host: 'emoncms.org',
          useSsl: false,
          username: 'u',
          password: 'p',
        ),
        throwsA(isA<EmoncmsApiException>()),
      );

      await api.authenticate(
        host: 'emoncms.org',
        useSsl: true,
        username: 'u',
        password: 'p',
      );
      expect(calls, containsAllInOrder(['/user/auth.json', '/user/login.json', '/user/get.json', '/user/logout.json']));
    });

    test('host validation, LAN detection, and QR parsing reject unsafe authority inputs', () {
      expect(EmoncmsAccount.validateHost('emoncms.org'), isNull);
      expect(EmoncmsAccount.validateHost('192.168.1.50:8080/emoncms'), isNull);
      expect(EmoncmsAccount.validateHost('emoncms.org@evil.example'), isNotNull);
      expect(EmoncmsAccount.validateHost('emoncms.org?x=1'), isNotNull);
      expect(EmoncmsAccount.validateHost('emoncms.org#frag'), isNotNull);
      expect(EmoncmsAccount.validateHost('   '), isNotNull);

      expect(EmoncmsAccount.isLocalNetworkHost('192.168.1.50/emoncms'), isTrue);
      expect(EmoncmsAccount.isLocalNetworkHost('10.0.0.5'), isTrue);
      expect(EmoncmsAccount.isLocalNetworkHost('emonpi.local'), isTrue);
      expect(EmoncmsAccount.isLocalNetworkHost('emoncms.org'), isFalse);
      expect(EmoncmsAccount.isLocalNetworkHost('8.8.8.8'), isFalse);

      expect(
        EmoncmsAccount.parseQrCode('https://emoncms.org@evil.example/app?readkey=abc123'),
        isNull,
      );
    });

    test('EmoncmsWebView.isAllowedNavigation enforces same origin and prevents scheme downgrade', () {
      final base = Uri.parse('https://emoncms.org/app/view?name=MyHeatpump&readkey=rk&embed=1');
      expect(EmoncmsWebView.isAllowedNavigation(base, 'https://emoncms.org/app/view?name=MySolar'), isTrue);
      expect(EmoncmsWebView.isAllowedNavigation(base, 'http://emoncms.org/app/view'), isFalse);
      expect(EmoncmsWebView.isAllowedNavigation(base, 'https://evil.example/phish'), isFalse);
      expect(EmoncmsWebView.isAllowedNavigation(base, 'file:///etc/hosts'), isFalse);
      expect(EmoncmsWebView.isAllowedNavigation(base, 'javascript:alert(1)'), isFalse);
      expect(EmoncmsWebView.isAllowedNavigation(base, 'intent://scan'), isFalse);
    });

    test('AppState migrates plaintext secrets into CredentialStore and clears them on delete', () async {
      const legacyAccount = EmoncmsAccount(
        id: 'acc_sec',
        name: 'Home',
        host: 'emoncms.org',
        apiKey: 'read_secret_1',
        writeApiKey: 'write_secret_2',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([legacyAccount]),
        'emoncms_v3_active_account': 'acc_sec',
        'emoncms_v3_refresh_seconds': 0,
      });

      final secureStore = InMemoryCredentialStore();
      final state = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
        credentialStore: secureStore,
      );
      await state.init();

      // In-memory account retains keys
      expect(state.activeAccount?.apiKey, 'read_secret_1');
      expect(state.activeAccount?.writeApiKey, 'write_secret_2');

      // Secure store holds secrets while SharedPreferences metadata has NO plaintext secrets
      expect(secureStore.snapshot['acc_sec']?.apiKey, 'read_secret_1');
      expect(secureStore.snapshot['acc_sec']?.writeApiKey, 'write_secret_2');
      final prefs = await SharedPreferences.getInstance();
      final rawPrefsJson = prefs.getString('emoncms_v3_accounts') ?? '';
      expect(rawPrefsJson, isNot(contains('read_secret_1')));
      expect(rawPrefsJson, isNot(contains('write_secret_2')));

      // Deleting account purges secrets from CredentialStore
      await state.deleteAccount('acc_sec');
      expect(secureStore.snapshot.containsKey('acc_sec'), isFalse);
      expect(state.accounts, isEmpty);
    });

    test('AppState gravatarEnabled toggle persists and disables Gravatar lookup', () async {
      SharedPreferences.setMockInitialValues({'emoncms_v3_refresh_seconds': 0});
      final state = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
        credentialStore: InMemoryCredentialStore(),
      );
      await state.init();
      expect(state.gravatarEnabled, isTrue);

      await state.setGravatarEnabled(false);
      expect(state.gravatarEnabled, isFalse);

      final reloaded = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
        credentialStore: InMemoryCredentialStore(),
      );
      await reloaded.init();
      expect(reloaded.gravatarEnabled, isFalse);
    });

    test('AppState migration into CredentialStore preserves non-first active account ID', () async {
      const acc1 = EmoncmsAccount(
        id: 'acc_1',
        name: 'First',
        host: 'emoncms.org',
        apiKey: 'secret_key_1',
      );
      const acc2 = EmoncmsAccount(
        id: 'acc_2',
        name: 'Second',
        host: 'emoncms.org',
        apiKey: 'secret_key_2',
        writeApiKey: 'write_key_2',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([acc1, acc2]),
        'emoncms_v3_active_account': 'acc_2',
        'emoncms_v3_refresh_seconds': 0,
      });

      final secureStore = InMemoryCredentialStore();
      final state = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
        credentialStore: secureStore,
      );
      await state.init();

      expect(state.activeAccount?.id, 'acc_2');
      expect(state.activeAccount?.apiKey, 'secret_key_2');
      expect(secureStore.snapshot['acc_1']?.apiKey, 'secret_key_1');
      expect(secureStore.snapshot['acc_2']?.writeApiKey, 'write_key_2');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('emoncms_v3_active_account'), 'acc_2');
      final rawPrefs = prefs.getString('emoncms_v3_accounts') ?? '';
      expect(rawPrefs, isNot(contains('secret_key_1')));
      expect(rawPrefs, isNot(contains('secret_key_2')));
      expect(rawPrefs, isNot(contains('write_key_2')));
    });

    test('AppState blocks account mutations and preserves secrets when secure store read fails', () async {
      const metadataOnly = EmoncmsAccount(
        id: 'acc_1',
        name: 'Protected',
        host: 'emoncms.org',
        apiKey: '',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([metadataOnly], includeSecrets: false),
        'emoncms_v3_active_account': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });

      final secureStore = InMemoryCredentialStore({
        'acc_1': const AccountCredentials(apiKey: 'existing_key', writeApiKey: 'existing_write'),
      })..failReads = true;

      final state = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
        credentialStore: secureStore,
      );
      await state.init();

      expect(state.credentialLoadFailed, isTrue);

      await expectLater(
        state.saveAccount(
          const EmoncmsAccount(
            id: 'acc_new',
            name: 'New',
            host: 'emoncms.org',
            apiKey: 'new_secret',
          ),
        ),
        throwsA(isA<CredentialStorageException>()),
      );
      await expectLater(
        state.deleteAccount('acc_1'),
        throwsA(isA<CredentialStorageException>()),
      );

      // Existing secure-store entry and account list must remain completely intact
      expect(secureStore.snapshot['acc_1']?.apiKey, 'existing_key');
      expect(secureStore.snapshot['acc_1']?.writeApiKey, 'existing_write');
      expect(state.accounts.length, 1);
    });

    test('AppState refuses plaintext SharedPreferences fallback when secure store write fails', () async {
      const existing = EmoncmsAccount(
        id: 'acc_1',
        name: 'Existing',
        host: 'emoncms.org',
        apiKey: 'existing_read_key',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([existing], includeSecrets: false),
        'emoncms_v3_active_account': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });

      final secureStore = InMemoryCredentialStore({
        'acc_1': const AccountCredentials(apiKey: 'existing_read_key'),
      });
      final state = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
        credentialStore: secureStore,
      );
      await state.init();

      secureStore.failWrites = true;
      await expectLater(
        state.saveAccount(
          const EmoncmsAccount(
            id: 'acc_2',
            name: 'Should Not Leak',
            host: 'emoncms.org',
            apiKey: 'super_secret_read_key',
            writeApiKey: 'super_secret_write_key',
          ),
        ),
        throwsA(isA<CredentialStorageException>()),
      );

      expect(state.accounts.length, 1);
      final prefs = await SharedPreferences.getInstance();
      final rawPrefs = prefs.getString('emoncms_v3_accounts') ?? '';
      expect(rawPrefs, isNot(contains('super_secret_read_key')));
      expect(rawPrefs, isNot(contains('super_secret_write_key')));
      expect(rawPrefs, isNot(contains('existing_read_key')));
    });

    test('gravatarDisabled persists, suppresses lookup, and Gravatar auto-fetch preserves active account ID',
        () async {
      const disabledAccount = EmoncmsAccount(
        id: 'acc_disabled',
        name: 'No Gravatar',
        host: 'emoncms.org',
        apiKey: 'rk_1',
        gravatarHash: '84059b07d4be67b806386c0aad8070a23f18836bbaae342275dc0a83414c32ee',
        gravatarDisabled: true,
      );
      expect(disabledAccount.gravatarUrl, isNull);
      final decoded = EmoncmsAccount.decodeList(EmoncmsAccount.encodeList([disabledAccount])).first;
      expect(decoded.gravatarDisabled, isTrue);
      expect(decoded.gravatarUrl, isNull);

      var profileRequests = 0;
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/user/get.json')) {
          profileRequests++;
          return http.Response(jsonEncode({'gravatar': 'MyEmailAddress@example.com'}), 200);
        }
        return http.Response('[]', 200);
      });

      const optedOut = EmoncmsAccount(
        id: 'acc_1',
        name: 'Opted Out',
        host: 'emoncms.org',
        apiKey: 'rk_1',
        gravatarDisabled: true,
      );
      const optedIn = EmoncmsAccount(
        id: 'acc_2',
        name: 'Opted In',
        host: 'emoncms.org',
        apiKey: 'rk_2',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([optedOut, optedIn], includeSecrets: false),
        'emoncms_v3_active_account': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });

      final secureStore = InMemoryCredentialStore({
        'acc_1': const AccountCredentials(apiKey: 'rk_1'),
        'acc_2': const AccountCredentials(apiKey: 'rk_2'),
      });
      final state = AppState(
        api: EmoncmsApi(client: client),
        credentialStore: secureStore,
      );
      await state.init();
      await Future<void>.delayed(Duration.zero);

      // Active account is opted out -> must never query /user/get.json
      expect(profileRequests, 0);

      // Switching to opted-in second account fetches Gravatar AND preserves active account ID in prefs
      await state.selectAccount('acc_2');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(profileRequests, 1);
      expect(
        state.activeAccount?.gravatarHash,
        '84059b07d4be67b806386c0aad8070a23f18836bbaae342275dc0a83414c32ee',
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('emoncms_v3_active_account'), 'acc_2');
    });

    test('EmoncmsApi cancels response stream when Content-Length exceeds maximum allowed size', () async {
      var cancelled = false;
      final controller = StreamController<List<int>>(
        onCancel: () {
          cancelled = true;
        },
      );
      addTearDown(controller.close);

      final client = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          controller.stream,
          200,
          contentLength: (10 * 1024 * 1024) + 1,
        );
      });
      final api = EmoncmsApi(client: client);
      const account = EmoncmsAccount(
        id: '1',
        name: 'Main',
        host: 'emoncms.org',
        apiKey: 'rk',
      );

      await expectLater(
        api.fetchFeeds(account),
        throwsA(
          isA<EmoncmsApiException>().having(
            (e) => e.message,
            'message',
            contains('maximum allowed size'),
          ),
        ),
      );
      expect(cancelled, isTrue);
    });

    test('PlatformSecureCredentialStore fails closed on MissingPluginException on mobile platforms',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const mobileStore = PlatformSecureCredentialStore(isMobilePlatformOverride: true);
      const desktopStore = PlatformSecureCredentialStore(isMobilePlatformOverride: false);

      expect((await desktopStore.loadAll()).status, CredentialLoadStatus.unsupported);
      expect(
        await desktopStore.saveAll({'acc_1': const AccountCredentials(apiKey: 'rk')}),
        CredentialSaveStatus.unsupported,
      );

      expect((await mobileStore.loadAll()).status, CredentialLoadStatus.failed);
      expect(
        await mobileStore.saveAll({'acc_1': const AccountCredentials(apiKey: 'rk')}),
        CredentialSaveStatus.failed,
      );
      expect(await mobileStore.deleteAccount('acc_1'), CredentialSaveStatus.failed);

      SharedPreferences.setMockInitialValues({'emoncms_v3_refresh_seconds': 0});
      final state = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
        credentialStore: mobileStore,
      );
      await state.init();
      expect(state.credentialLoadFailed, isTrue);

      await expectLater(
        state.saveAccount(
          const EmoncmsAccount(
            id: 'acc_1',
            name: 'Mobile Fail Closed',
            host: 'emoncms.org',
            apiKey: 'must_not_leak_plaintext',
          ),
        ),
        throwsA(isA<CredentialStorageException>()),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('emoncms_v3_accounts') ?? '', isNot(contains('must_not_leak_plaintext')));
    });

    test('Gravatar completion during in-flight deleteAccount or opt-out edit cannot resurrect or clobber state',
        () async {
      const account = EmoncmsAccount(
        id: 'acc_race',
        name: 'Race Test',
        host: 'emoncms.org',
        apiKey: 'race_read_key',
        writeApiKey: 'race_write_key',
      );

      // Scenario A: Gravatar resolves while deleteAccount is paused awaiting secure persistence.
      {
        SharedPreferences.setMockInitialValues({
          'emoncms_v3_accounts': EmoncmsAccount.encodeList([account], includeSecrets: false),
          'emoncms_v3_active_account': 'acc_race',
          'emoncms_v3_refresh_seconds': 0,
        });

        final gravatarRequestStarted = Completer<void>();
        final gravatarResponseGate = Completer<http.Response>();
        final client = MockClient((req) async {
          if (req.url.path.endsWith('/user/get.json')) {
            if (!gravatarRequestStarted.isCompleted) gravatarRequestStarted.complete();
            return gravatarResponseGate.future;
          }
          return http.Response('[]', 200);
        });

        final store = _GatedCredentialStore({
          'acc_race': const AccountCredentials(
            apiKey: 'race_read_key',
            writeApiKey: 'race_write_key',
          ),
        });
        final state = AppState(api: EmoncmsApi(client: client), credentialStore: store);
        await state.init();
        await gravatarRequestStarted.future;

        // Pause deleteAccount inside saveAll while _accounts still holds acc_race.
        final saveStarted = Completer<void>();
        final saveGate = Completer<void>();
        store.onNextSave = () async {
          if (!saveStarted.isCompleted) saveStarted.complete();
          await saveGate.future;
        };

        final deleteFuture = state.deleteAccount('acc_race');
        await saveStarted.future;

        // Resolve Gravatar lookup mid-delete so it attempts to commit while delete is in flight.
        gravatarResponseGate.complete(
          http.Response(jsonEncode({'gravatar': 'MyEmailAddress@example.com'}), 200),
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));

        // Release delete persistence and allow any queued Gravatar callback to drain.
        saveGate.complete();
        await deleteFuture;
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(state.accounts, isEmpty);
        expect(store.snapshot, isEmpty);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('emoncms_v3_accounts'), '[]');
      }

      // Scenario B: Gravatar resolves while saveAccount is persisting an explicit opt-out & rename.
      {
        SharedPreferences.setMockInitialValues({
          'emoncms_v3_accounts': EmoncmsAccount.encodeList([account], includeSecrets: false),
          'emoncms_v3_active_account': 'acc_race',
          'emoncms_v3_refresh_seconds': 0,
        });

        final gravatarRequestStarted = Completer<void>();
        final gravatarResponseGate = Completer<http.Response>();
        final client = MockClient((req) async {
          if (req.url.path.endsWith('/user/get.json')) {
            if (!gravatarRequestStarted.isCompleted) gravatarRequestStarted.complete();
            return gravatarResponseGate.future;
          }
          return http.Response('[]', 200);
        });

        final store = _GatedCredentialStore({
          'acc_race': const AccountCredentials(
            apiKey: 'race_read_key',
            writeApiKey: 'race_write_key',
          ),
        });
        final state = AppState(api: EmoncmsApi(client: client), credentialStore: store);
        await state.init();
        await gravatarRequestStarted.future;

        final saveStarted = Completer<void>();
        final saveGate = Completer<void>();
        store.onNextSave = () async {
          if (!saveStarted.isCompleted) saveStarted.complete();
          await saveGate.future;
        };

        final editFuture = state.saveAccount(
          account.copyWith(
            name: 'Renamed Opt-Out',
            clearGravatarHash: true,
            gravatarDisabled: true,
          ),
        );
        await saveStarted.future;

        gravatarResponseGate.complete(
          http.Response(jsonEncode({'gravatar': 'MyEmailAddress@example.com'}), 200),
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));

        saveGate.complete();
        await editFuture;
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(state.activeAccount?.name, 'Renamed Opt-Out');
        expect(state.activeAccount?.gravatarDisabled, isTrue);
        expect(state.activeAccount?.gravatarHash, isNull);
      }
    });

    test('legacy Android preference cleanup waits until secure storage contains every account', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const migrationChannel = MethodChannel('org.emoncms.myapps/legacy_migration');
      var clearCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(migrationChannel, (call) async {
        if (call.method == 'clearLegacyAccounts') {
          clearCalls++;
          return true;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(migrationChannel, null);
      });

      const acc1 = EmoncmsAccount(id: 'acc_1', name: 'First', host: 'emoncms.org', apiKey: '');
      const acc2 = EmoncmsAccount(id: 'acc_2', name: 'Second', host: 'emoncms.org', apiKey: '');

      // Incomplete secure store (missing acc_2) -> must NOT delete legacy prefs or mark cleaned.
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([acc1, acc2], includeSecrets: false),
        'emoncms_v3_active_account': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });
      final incompleteStore = InMemoryCredentialStore({
        'acc_1': const AccountCredentials(apiKey: 'rk_1'),
      });
      final incompleteState = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
        credentialStore: incompleteStore,
        isAndroidOverride: true,
      );
      await incompleteState.init();

      expect(clearCalls, 0);
      var prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('emoncms_v3_legacy_cleaned'), isNot(isTrue));

      // Complete secure store (both accounts present) -> deletes legacy prefs and marks cleaned.
      final completeStore = InMemoryCredentialStore({
        'acc_1': const AccountCredentials(apiKey: 'rk_1'),
        'acc_2': const AccountCredentials(apiKey: 'rk_2'),
      });
      final completeState = AppState(
        api: EmoncmsApi(client: MockClient((_) async => http.Response('[]', 200))),
        credentialStore: completeStore,
        isAndroidOverride: true,
      );
      await completeState.init();

      expect(clearCalls, 1);
      prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('emoncms_v3_legacy_cleaned'), isTrue);
    });

    testWidgets('showFeedMappingSheet catches CredentialStorageException and shows inline error',
        (tester) async {
      const account = EmoncmsAccount(
        id: 'acc_1',
        name: 'Home',
        host: 'emoncms.org',
        apiKey: 'rk_1',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([account], includeSecrets: false),
        'emoncms_v3_active_account': 'acc_1',
        'emoncms_v3_refresh_seconds': 0,
      });

      final store = InMemoryCredentialStore({
        'acc_1': const AccountCredentials(apiKey: 'rk_1'),
      });
      final state = AppState(
        api: EmoncmsApi(
          client: MockClient((req) async {
            if (req.url.path.endsWith('/feed/list.json')) {
              return http.Response(
                jsonEncode([
                  {'id': '10', 'name': 'use', 'tag': 'Home', 'unit': 'W', 'value': 450},
                ]),
                200,
              );
            }
            return http.Response('[]', 200);
          }),
        ),
        credentialStore: store,
      );
      await state.init();

      bool? sheetResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  sheetResult = await showFeedMappingSheet(
                    ctx,
                    title: 'My Electric',
                    appState: state,
                    roles: const [
                      FeedRoleSpec(
                        roleKey: 'me_power',
                        label: 'Power Feed (Watts)',
                        resolvedFeed: null,
                      ),
                    ],
                  );
                },
                child: const Text('Open Picker'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();
      expect(find.text('My Electric Feeds'), findsOneWidget);

      // Fail secure storage writes: sheet stays open and displays the storage error inline.
      store.failWrites = true;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('My Electric Feeds'), findsOneWidget);
      expect(find.textContaining('Could not save API keys to secure device storage'), findsOneWidget);
      expect(sheetResult, isNull);

      // Once storage recovers, tapping Save succeeds and closes the sheet cleanly.
      store.failWrites = false;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('My Electric Feeds'), findsNothing);
      expect(sheetResult, isTrue);
    });

    test('AppState rebinds Android widgets on startup and pushes live feed values on refreshFeeds',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const migrationChannel = MethodChannel('org.emoncms.myapps/legacy_migration');
      final recordedCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(migrationChannel, (call) async {
        recordedCalls.add(call);
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(migrationChannel, null);
      });

      const account = EmoncmsAccount(
        id: 'acc_widget',
        name: 'Home',
        host: 'emoncms.org',
        apiKey: '',
      );
      SharedPreferences.setMockInitialValues({
        'emoncms_v3_accounts': EmoncmsAccount.encodeList([account], includeSecrets: false),
        'emoncms_v3_active_account': 'acc_widget',
        'emoncms_v3_refresh_seconds': 0,
        'emoncms_v3_legacy_cleaned': true,
      });

      final store = InMemoryCredentialStore({
        'acc_widget': const AccountCredentials(apiKey: 'secret_read_key'),
      });
      final state = AppState(
        api: EmoncmsApi(
          client: MockClient((req) async {
            if (req.url.path.endsWith('/feed/list.json')) {
              return http.Response(
                jsonEncode([
                  {'id': '101', 'name': 'Battery SoC', 'tag': 'BMS', 'unit': '%', 'value': 23.0},
                  {'id': '102', 'name': 'Flow temp', 'tag': 'Ashp', 'unit': '°C', 'value': 26.4},
                  {'id': '103', 'name': 'Empty', 'tag': 'Ashp', 'unit': '', 'value': null},
                ]),
                200,
              );
            }
            return http.Response('[]', 200);
          }),
        ),
        credentialStore: store,
        isAndroidOverride: true,
      );
      await state.init();

      final methodNames = recordedCalls.map((c) => c.method).toList();
      expect(methodNames, contains('rebindWidgets'));
      expect(methodNames, contains('syncWidgetsWithFeeds'));

      final syncCall = recordedCalls.firstWhere((c) => c.method == 'syncWidgetsWithFeeds');
      final args = Map<String, dynamic>.from(syncCall.arguments as Map);
      expect(args['accountId'], 'acc_widget');
      expect(args.containsKey('apiKey'), isFalse);
      final values = Map<String, dynamic>.from(args['values'] as Map);
      expect(values, {'101': 23.0, '102': 26.4});
    });
  });
}

class _GatedCredentialStore extends InMemoryCredentialStore {
  _GatedCredentialStore([super.initial]);

  Future<void> Function()? onNextSave;

  @override
  Future<CredentialSaveStatus> saveAll(Map<String, AccountCredentials> credentials) async {
    final hook = onNextSave;
    onNextSave = null;
    if (hook != null) {
      await hook();
    }
    return super.saveAll(credentials);
  }
}
