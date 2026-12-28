import 'package:material_ui/material_ui.dart';

class EmoncmsAuthResult {
  const EmoncmsAuthResult({
    required this.userId,
    required this.readApiKey,
    this.writeApiKey,
  });

  final int userId;
  final String readApiKey;
  final String? writeApiKey;
}

class EmoncmsAppEntry {
  const EmoncmsAppEntry({
    required this.id,
    required this.app,
    required this.name,
    this.isPublic = false,
  });

  final int id;
  final String app;
  final String name;
  final bool isPublic;

  factory EmoncmsAppEntry.fromJson(Map<String, dynamic> json) {
    final rawPublic = json['public'];
    return EmoncmsAppEntry(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      app: json['app']?.toString() ?? '',
      name: json['name']?.toString() ?? 'App',
      isPublic: rawPublic == true || rawPublic == 1 || rawPublic?.toString() == '1',
    );
  }
}

class EmoncmsDashboard {
  const EmoncmsDashboard({
    required this.id,
    required this.name,
    this.alias = '',
    this.description = '',
    this.isMain = false,
    this.isPublic = false,
  });

  final int id;
  final String name;
  final String alias;
  final String description;
  final bool isMain;
  final bool isPublic;

  factory EmoncmsDashboard.fromJson(Map<String, dynamic> json) {
    bool asBool(dynamic v) => v == true || v == 1 || v?.toString() == '1';
    return EmoncmsDashboard(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      name: json['name']?.toString().trim().isNotEmpty == true
          ? json['name'].toString().trim()
          : 'Dashboard #${json['id']}',
      alias: json['alias']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      isMain: asBool(json['main']),
      isPublic: asBool(json['public']),
    );
  }
}

class SavedGraphFeed {
  const SavedGraphFeed({
    required this.feedId,
    required this.name,
    this.colorHex,
    this.fill = false,
    this.scale = 1.0,
    this.delta = false,
    this.yAxis = 1,
    this.type = 'line',
  });

  final int feedId;
  final String name;
  final String? colorHex;
  final bool fill;
  final double scale;
  final bool delta;
  final int yAxis;
  final String type;

  Color? get parsedColor {
    if (colorHex == null || colorHex!.trim().isEmpty) return null;
    var hex = colorHex!.trim().replaceFirst('#', '');
    if (hex.length == 6) {
      hex = 'FF$hex';
    }
    if (hex.length != 8) return null;
    final val = int.tryParse(hex, radix: 16);
    return val != null ? Color(val) : null;
  }

  factory SavedGraphFeed.fromJson(Map<String, dynamic> json) {
    bool asBool(dynamic v) => v == true || v == 1 || v?.toString() == '1';
    final rawScale = json['scale'];
    double scale = 1.0;
    if (rawScale is num) {
      scale = rawScale.toDouble();
    } else if (rawScale != null) {
      scale = double.tryParse(rawScale.toString()) ?? 1.0;
    }
    if (scale == 0 || !scale.isFinite) scale = 1.0;

    return SavedGraphFeed(
      feedId: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      name: json['name']?.toString() ?? 'Feed #${json['id']}',
      colorHex: json['color']?.toString(),
      fill: asBool(json['fill']),
      scale: scale,
      delta: asBool(json['delta']),
      yAxis: int.tryParse(json['yaxis']?.toString() ?? '') ?? 1,
      type: json['type']?.toString() ?? 'line',
    );
  }
}

class EmoncmsSavedGraph {
  const EmoncmsSavedGraph({
    required this.id,
    required this.name,
    required this.feeds,
    this.startMs,
    this.endMs,
    this.floatingTime = true,
  });

  final int id;
  final String name;
  final List<SavedGraphFeed> feeds;
  final int? startMs;
  final int? endMs;
  final bool floatingTime;

  Duration? get savedSpan {
    if (startMs == null || endMs == null || endMs! <= startMs!) return null;
    return Duration(milliseconds: endMs! - startMs!);
  }

  factory EmoncmsSavedGraph.fromJson(Map<String, dynamic> json) {
    final rawFeedList = json['feedlist'];
    final feeds = <SavedGraphFeed>[];
    if (rawFeedList is List) {
      for (final item in rawFeedList) {
        if (item is Map) {
          final parsed = SavedGraphFeed.fromJson(Map<String, dynamic>.from(item));
          if (parsed.feedId > 0) {
            feeds.add(parsed);
          }
        }
      }
    }

    int? parseTs(dynamic v) {
      final raw = v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
      if (raw == null || raw <= 0) return null;
      // Emoncms may store seconds or milliseconds
      return raw < 100000000000 ? raw * 1000 : raw;
    }

    final rawFloat = json['floatingtime'];
    final floating = rawFloat == null || rawFloat == true || rawFloat == 1 || rawFloat.toString() == '1';

    return EmoncmsSavedGraph(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      name: json['name']?.toString().trim().isNotEmpty == true
          ? json['name'].toString().trim()
          : 'Graph #${json['id']}',
      feeds: feeds,
      startMs: parseTs(json['start']),
      endMs: parseTs(json['end']),
      floatingTime: floating,
    );
  }
}
