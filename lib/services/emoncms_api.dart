import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/emoncms_account.dart';
import '../models/emoncms_feed.dart';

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

  Uri _buildUri(EmoncmsAccount account, String endpoint, [Map<String, String>? params]) {
    final query = <String, String>{
      'apikey': account.apiKey.trim(),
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

    final points = <FeedPoint>[];
    for (final row in decoded) {
      if (row is List && row.length >= 2 && row[1] != null) {
        final ts = row[0] is num ? (row[0] as num).toInt() : int.tryParse(row[0].toString());
        final val = row[1] is num ? (row[1] as num).toDouble() : double.tryParse(row[1].toString());
        if (ts != null && val != null && val.isFinite) {
          points.add(FeedPoint(timestampMs: ts, value: val));
        }
      }
    }
    return points;
  }

  /// Fetches daily kWh deltas from a cumulative kWh feed (e.g. use_kwh, heatpump_elec_kwh).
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

    // Exact case-insensitive match first
    for (final candidate in candidateNames) {
      final lower = candidate.toLowerCase();
      for (final f in feeds) {
        if (f.name.toLowerCase() == lower) return f;
      }
    }
    // Partial contains match fallback
    for (final candidate in candidateNames) {
      final lower = candidate.toLowerCase();
      for (final f in feeds) {
        if (f.name.toLowerCase().contains(lower)) return f;
      }
    }
    return null;
  }
}
