import 'package:emoncms_app/main.dart';
import 'package:emoncms_app/models/emoncms_account.dart';
import 'package:emoncms_app/models/emoncms_extras.dart';
import 'package:emoncms_app/models/emoncms_feed.dart';
import 'package:emoncms_app/services/app_state.dart';
import 'package:emoncms_app/services/emoncms_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('EmoncmsAccount QR parsing', () {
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
  });

  group('WebView URL builders', () {
    const account = EmoncmsAccount(
      id: '1',
      name: 'Main',
      host: 'emoncms.org',
      apiKey: '82a1cb1cf5b17b6e9dd419edc6a17970',
      useSsl: true,
    );

    test('builds exact MyHeatpump and MyElectricFlow app WebView URLs', () {
      expect(
        EmoncmsApi.buildAppViewUrl(account, 'MyHeatpump').toString(),
        'https://emoncms.org/app/view?name=MyHeatpump&readkey=82a1cb1cf5b17b6e9dd419edc6a17970',
      );
      expect(
        EmoncmsApi.buildAppViewUrl(account, 'MyElectricFlow').toString(),
        'https://emoncms.org/app/view?name=MyElectricFlow&readkey=82a1cb1cf5b17b6e9dd419edc6a17970',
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

  group('EmoncmsSavedGraph parsing', () {
    test('parses feedlist, colors, scale, delta, and span', () {
      final graph = EmoncmsSavedGraph.fromJson({
        'id': '7',
        'name': 'Heatpump Temps',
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
    expect(find.text('My Electric Flow'), findsOneWidget);
    expect(find.text('My Heatpump'), findsOneWidget);
    expect(find.text('Dashboards'), findsOneWidget);
    expect(find.text('All Feeds'), findsOneWidget);
    expect(find.text('Saved Graphs'), findsOneWidget);
    await tester.drag(find.byType(NavigationDrawer), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Accounts & Setup'), findsAtLeastNWidgets(1));
    expect(find.text('Settings'), findsOneWidget);
  });
}
