import 'dart:convert';

import 'package:emoncms_app/main.dart';
import 'package:emoncms_app/models/emoncms_account.dart';
import 'package:emoncms_app/models/emoncms_extras.dart';
import 'package:emoncms_app/models/emoncms_feed.dart';
import 'package:emoncms_app/services/app_state.dart';
import 'package:emoncms_app/services/emoncms_api.dart';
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
      apiKey: '82a1cb1cf5b17b6e9dd419edc6a17970',
      useSsl: true,
    );

    test('builds embedded app WebView URLs with embed=1 to hide Emoncms top bar', () {
      expect(
        EmoncmsApi.buildAppViewUrl(account, 'MyHeatpump').toString(),
        'https://emoncms.org/app/view?name=MyHeatpump&readkey=82a1cb1cf5b17b6e9dd419edc6a17970&embed=1',
      );
      expect(
        EmoncmsApi.buildAppViewUrl(account, 'MyElectricFlow').toString(),
        'https://emoncms.org/app/view?name=MyElectricFlow&readkey=82a1cb1cf5b17b6e9dd419edc6a17970&embed=1',
      );
      expect(
        EmoncmsApi.buildAppViewUrl(account, 'MySolar').toString(),
        'https://emoncms.org/app/view?name=MySolar&readkey=82a1cb1cf5b17b6e9dd419edc6a17970&embed=1',
      );
    });

    test('builds Dashboard WebView URL with embed=1 and readkey', () {
      const dash = EmoncmsDashboard(id: 42, name: 'Home Overview');
      expect(
        EmoncmsApi.buildDashboardViewUrl(account, dash).toString(),
        'https://emoncms.org/dashboard/view?id=42&readkey=82a1cb1cf5b17b6e9dd419edc6a17970&embed=1',
      );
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
      expect(recorded[0].url.queryParameters['apikey'], 'write_key_999');
      expect(recorded[0].bodyFields['data'], contains('Solar%20%26%20Grid'));

      await api.updateSavedGraph(rwAccount, 42, {...payload, 'name': 'Renamed Graph'});
      expect(recorded[1].bodyFields['id'], '42');
      expect(recorded[1].bodyFields['data'], contains('Renamed%20Graph'));

      await api.deleteSavedGraph(rwAccount, 42);
      expect(recorded[2].url.path, '/graph/delete.json');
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

    testWidgets('Full Screen toggle hides AppBar and shows Exit Full Screen button', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();
      state.setDestination(AppDestination.myElectric);

      await tester.pumpWidget(EmoncmsApp(appState: state));
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);

      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      expect(state.isFullScreen, isTrue);
      expect(state.effectiveKeepScreenOn, isTrue);
      expect(find.byType(AppBar), findsNothing);
      expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);

      await tester.tap(find.byIcon(Icons.fullscreen_exit));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      expect(state.isFullScreen, isFalse);
      expect(state.effectiveKeepScreenOn, isFalse);
      expect(find.byType(AppBar), findsOneWidget);
    });
  });
}
