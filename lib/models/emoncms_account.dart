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
    this.gravatarDisabled = false,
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

  /// When `true`, the user explicitly removed Gravatar for this account and
  /// automatic Gravatar detection/fetching must remain disabled.
  final bool gravatarDisabled;
  final bool useSsl;
  final double unitCost;
  final String currencySymbol;

  /// Optional feed ID overrides keyed by logical role, e.g.
  /// 'me_power', 'me_kwh', 'hp_elec', 'hp_heat', 'flow_solar', etc.
  final Map<String, int> feedOverrides;

  String get normalizedHost => normalizeHostString(host);

  static String normalizeHostString(String rawHost) {
    var cleaned = rawHost.trim();
    cleaned = cleaned.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  /// Validates a server host (hostname/IP with optional `:port` and `/subpath`).
  /// Rejects credentials (`@`), query strings (`?`), fragments (`#`), and whitespace.
  static String? validateHost(String? rawHost) {
    final cleaned = normalizeHostString(rawHost ?? '');
    if (cleaned.isEmpty) {
      return 'Enter server host';
    }
    if (RegExp(r'[\s@#?\\]').hasMatch(cleaned) || cleaned.contains('..')) {
      return 'Invalid server host (enter hostname or IP, optional :port/path)';
    }
    final uri = Uri.tryParse('https://$cleaned');
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return 'Invalid server host format';
    }
    if (!RegExp(r'^[a-zA-Z0-9.\-:\[\]]+$').hasMatch(uri.host)) {
      return 'Server host contains invalid characters';
    }
    return null;
  }

  /// Returns `true` for `emoncms.org` and its subdomains, which must always use HTTPS.
  static bool isEmoncmsOrgHost(String rawHost) {
    final cleaned = normalizeHostString(rawHost);
    final uri = Uri.tryParse('https://$cleaned');
    final h = uri?.host.toLowerCase() ?? '';
    return h == 'emoncms.org' || h.endsWith('.emoncms.org');
  }

  /// Returns `true` if [rawHost] resolves to a private LAN IP, loopback, or local hostname.
  static bool isLocalNetworkHost(String rawHost) {
    final cleaned = normalizeHostString(rawHost);
    final uri = Uri.tryParse('https://$cleaned');
    var h = (uri?.host ?? '').toLowerCase();
    if (h.isEmpty) return false;
    if (h.startsWith('[') && h.endsWith(']')) {
      h = h.substring(1, h.length - 1);
    }

    if (h == 'localhost' ||
        h == '::1' ||
        h.endsWith('.local') ||
        h.endsWith('.lan') ||
        h.endsWith('.home') ||
        h.endsWith('.home.arpa') ||
        (!h.contains('.') && !h.contains(':'))) {
      return true;
    }

    // IPv6 ULA (fc00::/7) and link-local (fe80::/10)
    if (h.contains(':')) {
      return h.startsWith('fc') || h.startsWith('fd') || h.startsWith('fe80:');
    }

    final octets = h.split('.');
    if (octets.length == 4) {
      final nums = octets.map(int.tryParse).toList();
      if (nums.every((n) => n != null && n >= 0 && n <= 255)) {
        final a = nums[0]!;
        final b = nums[1]!;
        if (a == 10 || a == 127) return true;
        if (a == 192 && b == 168) return true;
        if (a == 172 && b >= 16 && b <= 31) return true;
        if (a == 169 && b == 254) return true;
        if (a == 100 && b >= 64 && b <= 127) return true;
      }
    }
    return false;
  }

  bool get isLocalHost => isLocalNetworkHost(normalizedHost);

  bool get isEmoncmsOrg => isEmoncmsOrgHost(normalizedHost);

  String get baseUrl => '${useSsl ? 'https' : 'http'}://$normalizedHost';

  bool get isConfigured =>
      validateHost(host) == null && apiKey.trim().isNotEmpty;

  /// True when a Read-Write API key is available (fetched via password login or entered manually).
  bool get canWrite => writeApiKey != null && writeApiKey!.trim().isNotEmpty;

  /// Gravatar image URL (returns `d=404` when unavailable so UI falls back to default logo).
  Uri? get gravatarUrl => gravatarDisabled ? null : GravatarHelper.buildAvatarUrl(gravatarHash);

  EmoncmsAccount copyWith({
    String? id,
    String? name,
    String? host,
    String? apiKey,
    String? writeApiKey,
    bool clearWriteApiKey = false,
    String? gravatarHash,
    bool clearGravatarHash = false,
    bool? gravatarDisabled,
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
      gravatarDisabled: gravatarDisabled ?? this.gravatarDisabled,
      useSsl: useSsl ?? this.useSsl,
      unitCost: unitCost ?? this.unitCost,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      feedOverrides: feedOverrides ?? this.feedOverrides,
    );
  }

  Map<String, dynamic> toJson({bool includeSecrets = true}) => {
        'id': id,
        'name': name,
        'host': host,
        if (includeSecrets) 'apiKey': apiKey,
        if (includeSecrets && writeApiKey != null && writeApiKey!.trim().isNotEmpty)
          'writeApiKey': writeApiKey!.trim(),
        if (!gravatarDisabled && gravatarHash != null && gravatarHash!.trim().isNotEmpty)
          'gravatarHash': gravatarHash!.trim().toLowerCase(),
        if (gravatarDisabled) 'gravatarDisabled': true,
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
    final gravatarDisabled = json['gravatarDisabled'] as bool? ?? false;
    final rawGravatar = json['gravatarHash']?.toString().trim().toLowerCase();
    return EmoncmsAccount(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Emoncms',
      host: json['host']?.toString() ?? 'emoncms.org',
      apiKey: json['apiKey']?.toString() ?? '',
      writeApiKey: (rawWriteKey != null && rawWriteKey.isNotEmpty) ? rawWriteKey : null,
      gravatarHash: (!gravatarDisabled && rawGravatar != null && rawGravatar.isNotEmpty)
          ? rawGravatar
          : null,
      gravatarDisabled: gravatarDisabled,
      useSsl: json['useSsl'] as bool? ?? true,
      unitCost: (json['unitCost'] as num?)?.toDouble() ?? 0.25,
      currencySymbol: json['currencySymbol']?.toString() ?? '£',
      feedOverrides: overrides,
    );
  }

  static String encodeList(
    List<EmoncmsAccount> accounts, {
    bool includeSecrets = true,
  }) =>
      jsonEncode(
        accounts.map((a) => a.toJson(includeSecrets: includeSecrets)).toList(),
      );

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
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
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

    final parsedHost = '${uri.host}$portSuffix$path';
    if (validateHost(parsedHost) != null) {
      return null;
    }

    return QrAccountConfig(
      useSsl: uri.scheme.toLowerCase() == 'https',
      host: parsedHost,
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

  bool get isLocalHost => EmoncmsAccount.isLocalNetworkHost(host);
}
