import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/emoncms_account.dart';
import '../models/emoncms_extras.dart';
import '../models/emoncms_feed.dart';
import '../utils/gravatar.dart';

class EmoncmsApiException implements Exception {
  const EmoncmsApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class EmoncmsApi {
  EmoncmsApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _timeout = Duration(seconds: 12);

  static String _normalizeHost(String host) {
    var cleaned = host.trim();
    cleaned = cleaned.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  Uri _buildUri(EmoncmsAccount account, String endpoint, [Map<String, String>? params]) {
    final query = <String, String>{
      'apikey': account.apiKey.trim(),
      ...?params,
    };
    final base = Uri.parse(account.baseUrl);
    final combinedPath = '${base.path.replaceFirst(RegExp(r'/$'), '')}$endpoint';
    return base.replace(path: combinedPath, queryParameters: query);
  }

  Uri _buildWriteUri(EmoncmsAccount account, String endpoint, [Map<String, String>? params]) {
    final writeKey = account.writeApiKey?.trim() ?? '';
    if (writeKey.isEmpty) {
      throw const EmoncmsApiException('Read-Write API key is required for this action');
    }
    final query = <String, String>{
      'apikey': writeKey,
      ...?params,
    };
    final base = Uri.parse(account.baseUrl);
    final combinedPath = '${base.path.replaceFirst(RegExp(r'/$'), '')}$endpoint';
    return base.replace(path: combinedPath, queryParameters: query);
  }

  Future<dynamic> _getJson(Uri uri) async {
    try {
      final response = await _client.get(uri).timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw EmoncmsApiException('Server returned HTTP ${response.statusCode}');
      }
      final body = response.body.trim();
      if (body.isEmpty) {
        throw const EmoncmsApiException('Empty response from server');
      }
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['success'] == false) {
        throw EmoncmsApiException(decoded['message']?.toString() ?? 'Emoncms API error');
      }
      return decoded;
    } on EmoncmsApiException {
      rethrow;
    } catch (e) {
      throw EmoncmsApiException('Connection failed: $e');
    }
  }

  Future<dynamic> _postFormJson(Uri uri, Map<String, String> formBody) async {
    try {
      final response = await _client.post(uri, body: formBody).timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw EmoncmsApiException('Server returned HTTP ${response.statusCode}');
      }
      final body = response.body.trim();
      if (body.isEmpty) {
        throw const EmoncmsApiException(
          'Empty response from server (check Read-Write API key permissions)',
        );
      }
      final decoded = jsonDecode(body);
      if (decoded == false) {
        throw const EmoncmsApiException(
          'Request rejected by Emoncms (check Read-Write API key)',
        );
      }
      if (decoded is Map && decoded['success'] == false) {
        throw EmoncmsApiException(decoded['message']?.toString() ?? 'Emoncms API error');
      }
      return decoded;
    } on EmoncmsApiException {
      rethrow;
    } catch (e) {
      throw EmoncmsApiException('Request failed: $e');
    }
  }

  /// Authenticates with Emoncms username & password via POST /user/auth.json
  /// and returns the account's Read API key, optional Write key, and best-effort
  /// Gravatar SHA-256 hash from the user's Emoncms profile.
  Future<EmoncmsAuthResult> authenticate({
    required String host,
    required bool useSsl,
    required String username,
    required String password,
  }) async {
    final normalizedHost = _normalizeHost(host);
    if (normalizedHost.isEmpty) {
      throw const EmoncmsApiException('Enter an Emoncms server host');
    }
    final base = Uri.parse('${useSsl ? 'https' : 'http'}://$normalizedHost');
    final combinedPath = '${base.path.replaceFirst(RegExp(r'/$'), '')}/user/auth.json';
    final uri = base.replace(path: combinedPath);

    try {
      final response = await _client.post(
        uri,
        body: {
          'username': username.trim(),
          'password': password,
        },
      ).timeout(_timeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw EmoncmsApiException('Server returned HTTP ${response.statusCode}');
      }
      final body = response.body.trim();
      if (body.isEmpty) {
        throw const EmoncmsApiException('Empty response from server');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const EmoncmsApiException('Unexpected authentication response');
      }
      if (decoded['success'] != true) {
        throw EmoncmsApiException(
          decoded['message']?.toString() ?? 'Incorrect username or password',
        );
      }
      final readKey = decoded['apikey_read']?.toString().trim() ?? '';
      if (readKey.isEmpty) {
        throw const EmoncmsApiException('Server did not return a read API key');
      }

      // Best-effort fetch of the Emoncms profile's Gravatar address via interactive session.
      String? gravatarHash = GravatarHelper.hashFromAddress(decoded['gravatar']?.toString());
      gravatarHash ??= await _fetchGravatarViaInteractiveLogin(base, username.trim(), password);

      return EmoncmsAuthResult(
        userId: int.tryParse(decoded['userid']?.toString() ?? '') ?? 0,
        readApiKey: readKey,
        writeApiKey: decoded['apikey_write']?.toString().trim(),
        gravatarHash: gravatarHash,
      );
    } on EmoncmsApiException {
      rethrow;
    } catch (e) {
      throw EmoncmsApiException('Login failed: $e');
    }
  }

  Future<String?> _fetchGravatarViaInteractiveLogin(
    Uri base,
    String username,
    String password,
  ) async {
    final prefix = base.path.replaceFirst(RegExp(r'/$'), '');
    try {
      final loginResp = await _client.post(
        base.replace(path: '$prefix/user/login.json'),
        body: {
          'username': username,
          'password': password,
          'rememberme': '0',
        },
      ).timeout(const Duration(seconds: 6));

      final setCookie = loginResp.headers['set-cookie'];
      if (setCookie == null || setCookie.trim().isEmpty) return null;

      // Extract cookie name=value pairs from Set-Cookie header(s).
      final cookiePairs = RegExp(r'(?:^|,)\s*([^=;\s]+=[^;,\s]+)')
          .allMatches(setCookie)
          .map((m) => m.group(1)!)
          .where((p) {
            final lower = p.toLowerCase();
            return !lower.startsWith('path=') &&
                !lower.startsWith('domain=') &&
                !lower.startsWith('expires=') &&
                !lower.startsWith('max-age=') &&
                !lower.startsWith('samesite=');
          })
          .toList();
      if (cookiePairs.isEmpty) return null;
      final cookieHeader = cookiePairs.join('; ');

      final profileResp = await _client
          .get(
            base.replace(path: '$prefix/user/get.json'),
            headers: {'Cookie': cookieHeader},
          )
          .timeout(const Duration(seconds: 6));

      // Best-effort clean logout of the temporary session.
      _client
          .post(
            base.replace(path: '$prefix/user/logout.json'),
            headers: {'Cookie': cookieHeader},
          )
          .catchError((_) => http.Response('', 200));

      if (profileResp.statusCode < 200 || profileResp.statusCode >= 300) return null;
      final decoded = jsonDecode(profileResp.body);
      if (decoded is Map && decoded['success'] != false) {
        final rawGravatar = decoded['gravatar']?.toString().trim();
        return GravatarHelper.hashFromAddress(rawGravatar);
      }
    } catch (_) {
      // Optional best-effort lookup; ignore errors cleanly.
    }
    return null;
  }

  /// Best-effort fetch of the account's Gravatar SHA-256 hash via /user/get.json
  /// (supported on older/self-hosted Emoncms installs that permit API-key profile reads).
  Future<String?> fetchGravatarHash(EmoncmsAccount account) async {
    final key = account.canWrite ? account.writeApiKey!.trim() : account.apiKey.trim();
    if (key.isEmpty) return null;
    try {
      final base = Uri.parse(account.baseUrl);
      final combinedPath = '${base.path.replaceFirst(RegExp(r'/$'), '')}/user/get.json';
      final uri = base.replace(path: combinedPath, queryParameters: {'apikey': key});
      final decoded = await _getJson(uri);
      if (decoded is Map) {
        return GravatarHelper.hashFromAddress(decoded['gravatar']?.toString());
      }
    } catch (_) {
      // Newer emoncms.org restricts /user/get.json to interactive logins; ignore cleanly.
    }
    return null;
  }

  /// Builds the WebView URL for an Emoncms App, e.g.:
  /// `https://emoncms.org/app/view?name=MyHeatpump&readkey=YOUR_KEY&embed=1`
  static Uri buildAppViewUrl(EmoncmsAccount account, String appName) {
    final base = Uri.parse(account.baseUrl);
    final combinedPath = '${base.path.replaceFirst(RegExp(r'/$'), '')}/app/view';
    return base.replace(
      path: combinedPath,
      queryParameters: {
        'name': appName,
        'readkey': account.apiKey.trim(),
        'embed': '1',
      },
    );
  }

  /// Builds the WebView URL for an Emoncms Dashboard, e.g.:
  /// `https://emoncms.org/dashboard/view?id=1&readkey=YOUR_KEY&embed=1`
  static Uri buildDashboardViewUrl(EmoncmsAccount account, EmoncmsDashboard dashboard) {
    final base = Uri.parse(account.baseUrl);
    final combinedPath = '${base.path.replaceFirst(RegExp(r'/$'), '')}/dashboard/view';
    return base.replace(
      path: combinedPath,
      queryParameters: {
        'id': '${dashboard.id}',
        'readkey': account.apiKey.trim(),
        'embed': '1',
      },
    );
  }

  /// Fetches all feeds in the account via /feed/list.json.
  Future<List<EmoncmsFeed>> fetchFeeds(EmoncmsAccount account) async {
    final uri = _buildUri(account, '/feed/list.json');
    final decoded = await _getJson(uri);
    if (decoded is! List) {
      throw const EmoncmsApiException('Unexpected feed list format (check API key)');
    }
    return decoded
        .whereType<Map>()
        .map((row) => EmoncmsFeed.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  /// Fetches configured Emoncms Apps via /app/list.json.
  Future<List<EmoncmsAppEntry>> fetchApps(EmoncmsAccount account) async {
    final uri = _buildUri(account, '/app/list.json');
    final decoded = await _getJson(uri);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((row) => EmoncmsAppEntry.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  /// Fetches user dashboards via /dashboard/list.json.
  Future<List<EmoncmsDashboard>> fetchDashboards(EmoncmsAccount account) async {
    final uri = _buildUri(account, '/dashboard/list.json');
    final decoded = await _getJson(uri);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((row) => EmoncmsDashboard.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  /// Fetches saved graphs via /graph/getall.json.
  Future<List<EmoncmsSavedGraph>> fetchSavedGraphs(EmoncmsAccount account) async {
    final uri = _buildUri(account, '/graph/getall.json');
    final decoded = await _getJson(uri);
    final rawList = decoded is Map ? decoded['user'] : decoded;
    if (rawList is! List) return [];
    return rawList
        .whereType<Map>()
        .map((row) => EmoncmsSavedGraph.fromJson(Map<String, dynamic>.from(row)))
        .where((g) => g.feeds.isNotEmpty)
        .toList();
  }

  /// Prepares a saved graph payload for Emoncms's `post('data')` (`rawurldecode`)
  /// handler by URL-encoding the graph name (matching `graph.core.js`).
  static Map<String, dynamic> _prepareGraphPayload(Map<String, dynamic> payload) {
    final copy = Map<String, dynamic>.from(payload);
    final rawName = copy['name']?.toString().trim() ?? '';
    copy['name'] = Uri.encodeComponent(rawName);
    return copy;
  }

  /// Creates a new saved graph via POST /graph/create.json (requires Read-Write API key).
  /// Returns the newly assigned graph ID if parsed from Emoncms's response message.
  Future<int?> createSavedGraph(
    EmoncmsAccount account,
    Map<String, dynamic> payload,
  ) async {
    final uri = _buildWriteUri(account, '/graph/create.json');
    final prepared = _prepareGraphPayload(payload)..remove('id');
    final decoded = await _postFormJson(uri, {'data': jsonEncode(prepared)});
    if (decoded is Map) {
      final msg = decoded['message']?.toString() ?? '';
      final match = RegExp(r'graph saved id\s*:\s*(\d+)', caseSensitive: false).firstMatch(msg);
      if (match != null) {
        return int.tryParse(match.group(1)!);
      }
    }
    return null;
  }

  /// Updates (or renames) an existing saved graph via POST /graph/update.json.
  Future<void> updateSavedGraph(
    EmoncmsAccount account,
    int graphId,
    Map<String, dynamic> payload,
  ) async {
    final uri = _buildWriteUri(account, '/graph/update.json');
    final prepared = _prepareGraphPayload(payload)..['id'] = graphId;
    await _postFormJson(uri, {
      'id': '$graphId',
      'data': jsonEncode(prepared),
    });
  }

  /// Deletes an existing saved graph via POST /graph/delete.json.
  Future<void> deleteSavedGraph(EmoncmsAccount account, int graphId) async {
    final uri = _buildWriteUri(account, '/graph/delete.json');
    await _postFormJson(uri, {'id': '$graphId'});
  }

  /// Fetches latest values for multiple feed IDs via /feed/fetch.json.
  Future<Map<int, double?>> fetchLatestValues(
    EmoncmsAccount account,
    List<int> feedIds,
  ) async {
    if (feedIds.isEmpty) return {};
    final uri = _buildUri(
      account,
      '/feed/fetch.json',
      {'ids': feedIds.join(',')},
    );
    final decoded = await _getJson(uri);
    if (decoded is! List) return {};
    final map = <int, double?>{};
    for (var i = 0; i < feedIds.length && i < decoded.length; i++) {
      final raw = decoded[i];
      if (raw is num) {
        map[feedIds[i]] = raw.toDouble();
      } else if (raw != null) {
        map[feedIds[i]] = double.tryParse(raw.toString());
      } else {
        map[feedIds[i]] = null;
      }
    }
    return map;
  }

  /// Fetches historical time-series data for a feed via /feed/data.json.
  Future<List<FeedPoint>> fetchFeedData(
    EmoncmsAccount account, {
    required int feedId,
    required DateTime start,
    required DateTime end,
    int maxPoints = 400,
    int? fixedIntervalSeconds,
    double scale = 1.0,
    bool delta = false,
  }) async {
    final startMs = start.millisecondsSinceEpoch;
    final endMs = end.millisecondsSinceEpoch;
    final spanSeconds = ((endMs - startMs) / 1000).clamp(60, 1 << 30).toDouble();
    final interval = fixedIntervalSeconds ?? (spanSeconds / maxPoints).ceil().clamp(10, 86400);

    final uri = _buildUri(account, '/feed/data.json', {
      'id': '$feedId',
      'start': '$startMs',
      'end': '$endMs',
      'interval': '$interval',
      'skipmissing': '1',
      'limitinterval': '1',
    });

    final decoded = await _getJson(uri);
    if (decoded is! List) return [];

    final rawPoints = <FeedPoint>[];
    for (final row in decoded) {
      if (row is List && row.length >= 2 && row[1] != null) {
        final ts = row[0] is num ? (row[0] as num).toInt() : int.tryParse(row[0].toString());
        final val = row[1] is num ? (row[1] as num).toDouble() : double.tryParse(row[1].toString());
        if (ts != null && val != null && val.isFinite) {
          rawPoints.add(FeedPoint(timestampMs: ts, value: val));
        }
      }
    }

    if (delta && rawPoints.length >= 2) {
      final deltaPoints = <FeedPoint>[];
      for (var i = 1; i < rawPoints.length; i++) {
        final diff = (rawPoints[i].value - rawPoints[i - 1].value) * scale;
        if (diff.isFinite) {
          deltaPoints.add(FeedPoint(
            timestampMs: rawPoints[i].timestampMs,
            value: diff,
          ));
        }
      }
      return deltaPoints;
    }

    if (scale != 1.0) {
      return rawPoints
          .map((p) => FeedPoint(timestampMs: p.timestampMs, value: p.value * scale))
          .toList();
    }
    return rawPoints;
  }

  /// Fetches daily kWh deltas from a cumulative kWh feed (e.g. use_kwh).
  Future<List<DailyEnergyPoint>> fetchDailyDeltas(
    EmoncmsAccount account, {
    required int kwhFeedId,
    int days = 14,
    double scale = 1.0,
    double? currentCumulativeValue,
  }) async {
    final now = DateTime.now();
    final todayMidnight = DateTime(now.year, now.month, now.day);
    final start = todayMidnight.subtract(Duration(days: days));

    final points = await fetchFeedData(
      account,
      feedId: kwhFeedId,
      start: start,
      end: todayMidnight,
      fixedIntervalSeconds: 86400,
    );
    if (points.isEmpty) return [];

    final daily = <DailyEnergyPoint>[];
    for (var i = 0; i < points.length - 1; i++) {
      final delta = (points[i + 1].value - points[i].value) * scale;
      daily.add(DailyEnergyPoint(
        date: points[i].dateTime,
        kwh: delta.isFinite && delta >= 0 ? delta : 0,
      ));
    }

    if (currentCumulativeValue != null) {
      final todayDelta = (currentCumulativeValue - points.last.value) * scale;
      daily.add(DailyEnergyPoint(
        date: todayMidnight,
        kwh: todayDelta.isFinite && todayDelta >= 0 ? todayDelta : 0,
      ));
    }
    return daily;
  }

  /// Finds the best matching feed by explicit override ID or candidate names.
  static EmoncmsFeed? resolveFeed(
    List<EmoncmsFeed> feeds, {
    int? overrideId,
    List<String> candidateNames = const [],
  }) {
    if (overrideId != null && overrideId > 0) {
      for (final f in feeds) {
        if (f.id == overrideId) return f;
      }
    }
    if (candidateNames.isEmpty) return null;

    for (final candidate in candidateNames) {
      final lower = candidate.toLowerCase();
      for (final f in feeds) {
        if (f.name.toLowerCase() == lower) return f;
      }
    }
    for (final candidate in candidateNames) {
      final lower = candidate.toLowerCase();
      for (final f in feeds) {
        if (f.name.toLowerCase().contains(lower)) return f;
      }
    }
    return null;
  }
}
