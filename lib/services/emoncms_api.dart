import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
  static const _maxResponseBytes = 10 * 1024 * 1024; // 10 MiB safety cap

  static final _secretParamPattern = RegExp(
    r'((?:api|read|write)?key|password|token|pass|secret)=([^&\s),]+)',
    caseSensitive: false,
  );
  static final _clientUriSuffixPattern = RegExp(r',?\s*uri=https?://\S+', caseSensitive: false);

  /// Produces a safe, user-facing error message with no URLs, API keys, or passwords.
  static String sanitizeErrorMessage(Object error) {
    if (error is EmoncmsApiException) {
      return redactSensitiveText(error.message);
    }
    if (error is TimeoutException) {
      return 'Request timed out. Check your server address and connection.';
    }
    if (error is HandshakeException || error is TlsException) {
      return 'SSL/TLS handshake failed. Check HTTPS certificate settings.';
    }
    if (error is SocketException) {
      final msg = error.message.trim();
      return msg.isNotEmpty
          ? 'Network error: ${redactSensitiveText(msg)}'
          : 'Network error: unable to reach server.';
    }
    if (error is FormatException) {
      return 'Unexpected response format from server.';
    }
    if (error is http.ClientException) {
      final msg = redactSensitiveText(error.message).trim();
      return msg.isNotEmpty ? msg : 'Network request failed.';
    }
    return redactSensitiveText(error.toString());
  }

  /// Strips `uri=...` suffixes and redacts sensitive query parameters from arbitrary text.
  static String redactSensitiveText(String raw) {
    var cleaned = raw.replaceAll(_clientUriSuffixPattern, '');
    cleaned = cleaned.replaceAllMapped(_secretParamPattern, (m) => '${m.group(1)}=[REDACTED]');
    return cleaned.trim();
  }

  static void _validateAccountHost(String host, bool useSsl) {
    final validationError = EmoncmsAccount.validateHost(host);
    if (validationError != null) {
      throw EmoncmsApiException(validationError);
    }
    if (!useSsl && EmoncmsAccount.isEmoncmsOrgHost(host)) {
      throw const EmoncmsApiException('HTTPS is required for emoncms.org.');
    }
  }

  static Map<String, String> _authHeaders(String apiKey) => {
        'Authorization': 'Bearer ${apiKey.trim()}',
        'Accept': 'application/json',
      };

  Uri _buildUri(EmoncmsAccount account, String endpoint, [Map<String, String>? params]) {
    _validateAccountHost(account.host, account.useSsl);
    final base = Uri.parse(account.baseUrl);
    final combinedPath = '${base.path.replaceFirst(RegExp(r'/$'), '')}$endpoint';
    return base.replace(
      path: combinedPath,
      queryParameters: (params != null && params.isNotEmpty) ? params : null,
    );
  }

  String _requireWriteKey(EmoncmsAccount account) {
    final writeKey = account.writeApiKey?.trim() ?? '';
    if (writeKey.isEmpty) {
      throw const EmoncmsApiException('Read-Write API key is required for this action');
    }
    return writeKey;
  }

  Future<Uint8List> _readBoundedBytes(http.ByteStream stream) {
    final completer = Completer<Uint8List>();
    final builder = BytesBuilder(copy: false);
    var totalBytes = 0;
    late final StreamSubscription<List<int>> sub;
    sub = stream.listen(
      (chunk) {
        totalBytes += chunk.length;
        if (totalBytes > _maxResponseBytes) {
          sub.cancel().catchError((_) {});
          if (!completer.isCompleted) {
            completer.completeError(
              const EmoncmsApiException('Server response exceeded maximum allowed size'),
            );
          }
          return;
        }
        builder.add(chunk);
      },
      onError: (Object error, StackTrace stack) {
        if (!completer.isCompleted) {
          completer.completeError(error, stack);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete(builder.takeBytes());
        }
      },
      cancelOnError: true,
    );
    return completer.future;
  }

  Future<http.Response> _sendBounded(
    http.Request request, {
    Duration timeout = _timeout,
  }) async {
    Future<http.Response> execute() async {
      final streamed = await _client.send(request);
      final contentLength = streamed.contentLength;
      if (contentLength != null && contentLength > _maxResponseBytes) {
        await streamed.stream.listen((_) {}).cancel();
        throw const EmoncmsApiException('Server response exceeded maximum allowed size');
      }
      final bytes = await _readBoundedBytes(streamed.stream);
      return http.Response.bytes(
        bytes,
        streamed.statusCode,
        request: request,
        headers: streamed.headers,
        isRedirect: streamed.isRedirect,
        persistentConnection: streamed.persistentConnection,
        reasonPhrase: streamed.reasonPhrase,
      );
    }

    return execute().timeout(timeout);
  }

  Future<dynamic> _getJson(Uri uri, {required String apiKey}) async {
    try {
      final request = http.Request('GET', uri)..headers.addAll(_authHeaders(apiKey));
      final response = await _sendBounded(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw EmoncmsApiException('Server returned HTTP ${response.statusCode}');
      }
      final body = response.body.trim();
      if (body.isEmpty) {
        throw const EmoncmsApiException('Empty response from server');
      }
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['success'] == false) {
        throw EmoncmsApiException(
          redactSensitiveText(decoded['message']?.toString() ?? 'Emoncms API error'),
        );
      }
      return decoded;
    } on EmoncmsApiException {
      rethrow;
    } catch (e) {
      throw EmoncmsApiException('Connection failed: ${sanitizeErrorMessage(e)}');
    }
  }

  Future<dynamic> _postFormJson(
    Uri uri,
    Map<String, String> formBody, {
    required String apiKey,
  }) async {
    try {
      final request = http.Request('POST', uri)
        ..headers.addAll(_authHeaders(apiKey))
        ..bodyFields = {
          'apikey': apiKey.trim(),
          ...formBody,
        };
      final response = await _sendBounded(request);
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
        throw EmoncmsApiException(
          redactSensitiveText(decoded['message']?.toString() ?? 'Emoncms API error'),
        );
      }
      return decoded;
    } on EmoncmsApiException {
      rethrow;
    } catch (e) {
      throw EmoncmsApiException('Request failed: ${sanitizeErrorMessage(e)}');
    }
  }

  /// Splits a combined `Set-Cookie` header into individual cookie strings while
  /// preserving commas inside `Expires=Wed, 21 Oct ...` attributes.
  static List<String> _splitSetCookieHeader(String rawHeader) {
    final result = <String>[];
    final matches = RegExp(r'(?:^|,\s*)(?=[^=;\s]+=)').allMatches(rawHeader).toList();
    if (matches.isEmpty) return result;
    for (var i = 0; i < matches.length; i++) {
      final start = matches[i].end;
      final end = (i + 1 < matches.length) ? matches[i + 1].start : rawHeader.length;
      final part = rawHeader.substring(start, end).trim();
      if (part.isNotEmpty) result.add(part);
    }
    return result;
  }

  static String? _extractCookieHeader(String? setCookieHeader) {
    if (setCookieHeader == null || setCookieHeader.trim().isEmpty) return null;
    final pairs = <String>[];
    for (final rawCookie in _splitSetCookieHeader(setCookieHeader)) {
      try {
        final parsed = Cookie.fromSetCookieValue(rawCookie);
        if (parsed.name.isNotEmpty) {
          pairs.add('${parsed.name}=${parsed.value}');
        }
      } catch (_) {
        // Ignore malformed cookie segments.
      }
    }
    return pairs.isEmpty ? null : pairs.join('; ');
  }

  /// Authenticates with Emoncms username & password via POST /user/auth.json
  /// and returns the account's Read API key, optional Write key, and best-effort
  /// Gravatar SHA-256 hash from the user's Emoncms profile.
  Future<EmoncmsAuthResult> authenticate({
    required String host,
    required bool useSsl,
    required String username,
    required String password,
    bool fetchGravatar = true,
  }) async {
    _validateAccountHost(host, useSsl);
    final normalizedHost = EmoncmsAccount.normalizeHostString(host);
    final base = Uri.parse('${useSsl ? 'https' : 'http'}://$normalizedHost');
    final combinedPath = '${base.path.replaceFirst(RegExp(r'/$'), '')}/user/auth.json';
    final uri = base.replace(path: combinedPath);

    try {
      final request = http.Request('POST', uri)
        ..headers['Accept'] = 'application/json'
        ..bodyFields = {
          'username': username.trim(),
          'password': password,
        };
      final response = await _sendBounded(request);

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
          redactSensitiveText(
            decoded['message']?.toString() ?? 'Incorrect username or password',
          ),
        );
      }
      final readKey = decoded['apikey_read']?.toString().trim() ?? '';
      if (readKey.isEmpty) {
        throw const EmoncmsApiException('Server did not return a read API key');
      }

      // Best-effort fetch of the Emoncms profile's Gravatar address via interactive session.
      String? gravatarHash;
      if (fetchGravatar) {
        gravatarHash = GravatarHelper.hashFromAddress(decoded['gravatar']?.toString());
        gravatarHash ??= await _fetchGravatarViaInteractiveLogin(base, username.trim(), password);
      }

      return EmoncmsAuthResult(
        userId: int.tryParse(decoded['userid']?.toString() ?? '') ?? 0,
        readApiKey: readKey,
        writeApiKey: decoded['apikey_write']?.toString().trim(),
        gravatarHash: gravatarHash,
      );
    } on EmoncmsApiException {
      rethrow;
    } catch (e) {
      throw EmoncmsApiException('Login failed: ${sanitizeErrorMessage(e)}');
    }
  }

  Future<String?> _fetchGravatarViaInteractiveLogin(
    Uri base,
    String username,
    String password,
  ) async {
    final prefix = base.path.replaceFirst(RegExp(r'/$'), '');
    String? cookieHeader;
    try {
      final loginReq = http.Request('POST', base.replace(path: '$prefix/user/login.json'))
        ..headers['Accept'] = 'application/json'
        ..bodyFields = {
          'username': username,
          'password': password,
          'rememberme': '0',
        };
      final loginResp = await _sendBounded(loginReq, timeout: const Duration(seconds: 6));

      cookieHeader = _extractCookieHeader(loginResp.headers['set-cookie']);
      if (cookieHeader == null) return null;

      final profileReq = http.Request('GET', base.replace(path: '$prefix/user/get.json'))
        ..headers['Cookie'] = cookieHeader
        ..headers['Accept'] = 'application/json';
      final profileResp = await _sendBounded(profileReq, timeout: const Duration(seconds: 6));

      if (profileResp.statusCode < 200 || profileResp.statusCode >= 300) return null;
      final decoded = jsonDecode(profileResp.body);
      if (decoded is Map && decoded['success'] != false) {
        final rawGravatar = decoded['gravatar']?.toString().trim();
        return GravatarHelper.hashFromAddress(rawGravatar);
      }
    } catch (_) {
      // Optional best-effort lookup; ignore errors cleanly.
    } finally {
      if (cookieHeader != null) {
        try {
          final logoutReq = http.Request('POST', base.replace(path: '$prefix/user/logout.json'))
            ..headers['Cookie'] = cookieHeader;
          await _sendBounded(logoutReq, timeout: const Duration(seconds: 4));
        } catch (_) {
          // Best-effort session termination.
        }
      }
    }
    return null;
  }

  /// Best-effort fetch of the account's Gravatar SHA-256 hash via /user/get.json
  /// using only the Read API key via Bearer header (never transmits Write key).
  Future<String?> fetchGravatarHash(EmoncmsAccount account) async {
    final key = account.apiKey.trim();
    if (key.isEmpty) return null;
    try {
      final uri = _buildUri(account, '/user/get.json');
      final decoded = await _getJson(uri, apiKey: key);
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
    final decoded = await _getJson(uri, apiKey: account.apiKey);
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
    final decoded = await _getJson(uri, apiKey: account.apiKey);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((row) => EmoncmsAppEntry.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  /// Fetches user dashboards via /dashboard/list.json.
  Future<List<EmoncmsDashboard>> fetchDashboards(EmoncmsAccount account) async {
    final uri = _buildUri(account, '/dashboard/list.json');
    final decoded = await _getJson(uri, apiKey: account.apiKey);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((row) => EmoncmsDashboard.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  /// Fetches saved graphs via /graph/getall.json.
  Future<List<EmoncmsSavedGraph>> fetchSavedGraphs(EmoncmsAccount account) async {
    final uri = _buildUri(account, '/graph/getall.json');
    final decoded = await _getJson(uri, apiKey: account.apiKey);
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
    final writeKey = _requireWriteKey(account);
    final uri = _buildUri(account, '/graph/create.json');
    final prepared = _prepareGraphPayload(payload)..remove('id');
    final decoded = await _postFormJson(
      uri,
      {'data': jsonEncode(prepared)},
      apiKey: writeKey,
    );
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
    final writeKey = _requireWriteKey(account);
    final uri = _buildUri(account, '/graph/update.json');
    final prepared = _prepareGraphPayload(payload)..['id'] = graphId;
    await _postFormJson(
      uri,
      {
        'id': '$graphId',
        'data': jsonEncode(prepared),
      },
      apiKey: writeKey,
    );
  }

  /// Deletes an existing saved graph via POST /graph/delete.json.
  Future<void> deleteSavedGraph(EmoncmsAccount account, int graphId) async {
    final writeKey = _requireWriteKey(account);
    final uri = _buildUri(account, '/graph/delete.json');
    await _postFormJson(uri, {'id': '$graphId'}, apiKey: writeKey);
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
    final decoded = await _getJson(uri, apiKey: account.apiKey);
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

    final decoded = await _getJson(uri, apiKey: account.apiKey);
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
