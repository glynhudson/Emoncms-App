import 'dart:convert';

import '../utils/gravatar.dart';

class EmoncmsAccount {
  const EmoncmsAccount({
    required this.id,
    required this.name,
    required this.host,
    required this.apiKey,
    this.writeApiKey,
    this.gravatarHash,
    this.useSsl = true,
    this.unitCost = 0.25,
    this.currencySymbol = '£',
    this.feedOverrides = const {},
  });

  final String id;
  final String name;
  final String host;
  final String apiKey;
  final String? writeApiKey;

  /// Optional 64-char SHA-256 hash of the account's Emoncms Gravatar address.
  final String? gravatarHash;
  final bool useSsl;
  final double unitCost;
  final String currencySymbol;

  /// Optional feed ID overrides keyed by logical role, e.g.
  /// 'me_power', 'me_kwh', 'hp_elec', 'hp_heat', 'flow_solar', etc.
  final Map<String, int> feedOverrides;

  String get normalizedHost {
    var cleaned = host.trim();
    cleaned = cleaned.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  String get baseUrl => '${useSsl ? 'https' : 'http'}://$normalizedHost';

  bool get isConfigured => normalizedHost.isNotEmpty && apiKey.trim().isNotEmpty;

  /// True when a Read-Write API key is available (fetched via password login or entered manually).
  bool get canWrite => writeApiKey != null && writeApiKey!.trim().isNotEmpty;

  /// Gravatar image URL (returns `d=404` when unavailable so UI falls back to default logo).
  Uri? get gravatarUrl => GravatarHelper.buildAvatarUrl(gravatarHash);

  EmoncmsAccount copyWith({
    String? id,
    String? name,
    String? host,
    String? apiKey,
    String? writeApiKey,
    bool clearWriteApiKey = false,
    String? gravatarHash,
    bool clearGravatarHash = false,
    bool? useSsl,
    double? unitCost,
    String? currencySymbol,
    Map<String, int>? feedOverrides,
  }) {
    return EmoncmsAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      host: host ?? this.host,
      apiKey: apiKey ?? this.apiKey,
      writeApiKey: clearWriteApiKey ? null : (writeApiKey ?? this.writeApiKey),
      gravatarHash: clearGravatarHash ? null : (gravatarHash ?? this.gravatarHash),
      useSsl: useSsl ?? this.useSsl,
      unitCost: unitCost ?? this.unitCost,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      feedOverrides: feedOverrides ?? this.feedOverrides,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'apiKey': apiKey,
        if (writeApiKey != null && writeApiKey!.trim().isNotEmpty)
          'writeApiKey': writeApiKey!.trim(),
        if (gravatarHash != null && gravatarHash!.trim().isNotEmpty)
          'gravatarHash': gravatarHash!.trim().toLowerCase(),
        'useSsl': useSsl,
        'unitCost': unitCost,
        'currencySymbol': currencySymbol,
        'feedOverrides': feedOverrides,
      };

  factory EmoncmsAccount.fromJson(Map<String, dynamic> json) {
    final rawOverrides = json['feedOverrides'];
    final overrides = <String, int>{};
    if (rawOverrides is Map) {
      rawOverrides.forEach((key, value) {
        final parsed = value is int ? value : int.tryParse(value.toString());
        if (parsed != null) {
          overrides[key.toString()] = parsed;
        }
      });
    }
    final rawWriteKey = json['writeApiKey']?.toString().trim();
    final rawGravatar = json['gravatarHash']?.toString().trim().toLowerCase();
    return EmoncmsAccount(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Emoncms',
      host: json['host']?.toString() ?? 'emoncms.org',
      apiKey: json['apiKey']?.toString() ?? '',
      writeApiKey: (rawWriteKey != null && rawWriteKey.isNotEmpty) ? rawWriteKey : null,
      gravatarHash: (rawGravatar != null && rawGravatar.isNotEmpty) ? rawGravatar : null,
      useSsl: json['useSsl'] as bool? ?? true,
      unitCost: (json['unitCost'] as num?)?.toDouble() ?? 0.25,
      currencySymbol: json['currencySymbol']?.toString() ?? '£',
      feedOverrides: overrides,
    );
  }

  static String encodeList(List<EmoncmsAccount> accounts) =>
      jsonEncode(accounts.map((a) => a.toJson()).toList());

  static List<EmoncmsAccount> decodeList(String raw) {
    if (raw.trim().isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((e) => EmoncmsAccount.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Parses Emoncms account QR codes such as:
  /// - https://emoncms.org/app?readkey=ABC123#myelectric
  /// - http://192.168.1.50/emoncms/app?readkey=ABC123#myelectric
  /// - https://emoncms.org/?apikey=ABC123
  static QrAccountConfig? parseQrCode(String rawValue) {
    final trimmed = rawValue.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return null;
    }

    final apiKey = uri.queryParameters['readkey'] ?? uri.queryParameters['apikey'];
    if (apiKey == null || apiKey.trim().isEmpty) {
      return null;
    }

    var path = uri.path;
    path = path.replaceFirst(RegExp(r'/app/?$'), '');
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    final portSuffix = uri.hasPort &&
            !((uri.scheme == 'http' && uri.port == 80) ||
                (uri.scheme == 'https' && uri.port == 443))
        ? ':${uri.port}'
        : '';

    return QrAccountConfig(
      useSsl: uri.scheme.toLowerCase() == 'https',
      host: '${uri.host}$portSuffix$path',
      apiKey: apiKey.trim(),
    );
  }
}

class QrAccountConfig {
  const QrAccountConfig({
    required this.useSsl,
    required this.host,
    required this.apiKey,
  });

  final bool useSsl;
  final String host;
  final String apiKey;
}
