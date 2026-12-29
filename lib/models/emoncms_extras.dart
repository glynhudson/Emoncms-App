import 'package:material_ui/material_ui.dart';

class EmoncmsAuthResult {
  const EmoncmsAuthResult({
    required this.userId,
    required this.readApiKey,
    this.writeApiKey,
    this.gravatarHash,
  });

  final int userId;
  final String readApiKey;
  final String? writeApiKey;
  final String? gravatarHash;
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
    this.tag = '',
    this.unit = '',
    this.colorHex,
    this.fill = false,
    this.scale = 1.0,
    this.delta = false,
    this.yAxis = 1,
    this.type = 'line',
  });

  final int feedId;
  final String name;
  final String tag;
  final String unit;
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

  /// Serializes into Emoncms graph module's `normalizeSavedFeed` format.
  Map<String, dynamic> toJson() {
    final cleanColor = (colorHex ?? '').trim().replaceFirst('#', '');
    final scaleStr = scale == scale.roundToDouble()
        ? scale.toInt().toString()
        : scale.toString();
    return {
      'id': '$feedId',
      'name': name,
      'tag': tag,
      'unit': unit,
      'yaxis': yAxis == 2 ? 2 : 1,
      'fill': fill ? 1 : 0,
      'stack': 0,
      'scale': scaleStr,
      'offset': '0',
      'delta': delta ? 1 : 0,
      'average': 0,
      'dp': 1,
      'plottype': (type == 'bar' || type == 'bars') ? 'bars' : 'lines',
      'color': cleanColor,
    };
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
      tag: json['tag']?.toString() ?? '',
      unit: json['unit']?.toString() ?? '',
      colorHex: json['color']?.toString(),
      fill: asBool(json['fill']),
      scale: scale,
      delta: asBool(json['delta']),
      yAxis: int.tryParse(json['yaxis']?.toString() ?? '') ?? 1,
      type: json['plottype']?.toString() ?? json['type']?.toString() ?? 'line',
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
    this.rawData = const {},
  });

  final int id;
  final String name;
  final List<SavedGraphFeed> feeds;
  final int? startMs;
  final int? endMs;
  final bool floatingTime;
  final Map<String, dynamic> rawData;

  Duration? get savedSpan {
    if (startMs == null || endMs == null || endMs! <= startMs!) return null;
    return Duration(milliseconds: endMs! - startMs!);
  }

  /// Builds an Emoncms-compatible graph JSON payload for `graph/create` or `graph/update`.
  static Map<String, dynamic> buildPayload({
    int? id,
    required String name,
    required List<SavedGraphFeed> feeds,
    required int startMs,
    required int endMs,
    bool floatingTime = true,
    Map<String, dynamic>? baseRawData,
  }) {
    final payload = <String, dynamic>{
      'yaxismin': 'auto',
      'yaxismax': 'auto',
      'yaxismin2': 'auto',
      'yaxismax2': 'auto',
      'showlegend': 1,
      'showtag': 0,
      'showmissing': 0,
      'showcsv': 0,
      'mode': 'interval',
      'interval': 'auto',
      'fixinterval': 0,
      'skipmissing': 1,
      'limitinterval': 1,
      ...?baseRawData,
      'name': name.trim(),
      'start': startMs,
      'end': endMs,
      'floatingtime': floatingTime ? 1 : 0,
      'feedlist': feeds.map((f) => f.toJson()).toList(),
    };
    if (id != null && id > 0) {
      payload['id'] = id;
    } else {
      payload.remove('id');
    }
    return payload;
  }

  /// Builds an update payload that renames this graph while preserving all other fields.
  Map<String, dynamic> toRenamePayload(String newName) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return buildPayload(
      id: id,
      name: newName,
      feeds: feeds,
      startMs: startMs ?? (nowMs - const Duration(hours: 24).inMilliseconds),
      endMs: endMs ?? nowMs,
      floatingTime: floatingTime,
      baseRawData: rawData,
    );
  }

  static String _decodeName(String raw) {
    if (!raw.contains('%')) return raw;
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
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
    final rawName = _decodeName(json['name']?.toString().trim() ?? '');

    return EmoncmsSavedGraph(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      name: rawName.isNotEmpty ? rawName : 'Graph #${json['id']}',
      feeds: feeds,
      startMs: parseTs(json['start']),
      endMs: parseTs(json['end']),
      floatingTime: floating,
      rawData: Map<String, dynamic>.from(json),
    );
  }
}
