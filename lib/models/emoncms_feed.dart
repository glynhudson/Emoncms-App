class EmoncmsFeed {
  const EmoncmsFeed({
    required this.id,
    required this.name,
    required this.tag,
    required this.engine,
    this.value,
    this.time,
    this.unit = '',
    this.interval,
  });

  final int id;
  final String name;
  final String tag;
  final int engine;
  final double? value;
  final int? time;
  final String unit;
  final int? interval;

  bool get isTimeSeries => engine == 2 || engine == 5 || engine == 6 || engine == 10;

  String get formattedValue {
    if (value == null) return '—';
    final abs = value!.abs();
    final str = abs >= 100
        ? value!.toStringAsFixed(0)
        : abs >= 10
            ? value!.toStringAsFixed(1)
            : value!.toStringAsFixed(2);
    return unit.isNotEmpty ? '$str $unit' : str;
  }

  String get updatedAgo {
    if (time == null || time! <= 0) return 'never';
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(time! * 1000),
    );
    if (diff.isNegative || diff.inSeconds < 60) {
      return '${diff.inSeconds.clamp(0, 59)}s ago';
    }
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 48) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  factory EmoncmsFeed.fromJson(Map<String, dynamic> json) {
    final rawVal = json['value'];
    double? parsedVal;
    if (rawVal is num) {
      parsedVal = rawVal.toDouble();
    } else if (rawVal != null) {
      parsedVal = double.tryParse(rawVal.toString());
    }

    return EmoncmsFeed(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      name: json['name']?.toString() ?? 'Feed',
      tag: json['tag']?.toString() ?? '',
      engine: int.tryParse(json['engine']?.toString() ?? '') ?? 0,
      value: parsedVal,
      time: int.tryParse(json['time']?.toString() ?? ''),
      unit: json['unit']?.toString() ?? '',
      interval: int.tryParse(json['interval']?.toString() ?? ''),
    );
  }
}

class FeedPoint {
  const FeedPoint({required this.timestampMs, required this.value});

  final int timestampMs;
  final double value;

  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(timestampMs);
}

class DailyEnergyPoint {
  const DailyEnergyPoint({required this.date, required this.kwh});

  final DateTime date;
  final double kwh;
}
