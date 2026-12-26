import 'package:emoncms_app/main.dart';
import 'package:emoncms_app/models/emoncms_account.dart';
import 'package:emoncms_app/models/emoncms_feed.dart';
import 'package:emoncms_app/services/app_state.dart';
import 'package:emoncms_app/services/emoncms_api.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('EmoncmsApp renders hamburger navigation drawer', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(EmoncmsApp(appState: state));
    await tester.pumpAndSettle();

    // AppBar hamburger button should be visible
    expect(find.byTooltip('Open navigation menu'), findsOneWidget);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    expect(find.text('My Electric'), findsOneWidget);
    expect(find.text('My Electric Flow'), findsOneWidget);
    expect(find.text('My Heatpump'), findsOneWidget);
    expect(find.text('All Feeds'), findsOneWidget);
    expect(find.text('Accounts & Setup'), findsAtLeastNWidgets(1));
    expect(find.text('Settings'), findsOneWidget);
  });
}
