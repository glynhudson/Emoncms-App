import 'dart:io';

import 'package:flutter/services.dart';

/// Sensitive API keys stored separately from plaintext SharedPreferences.
class AccountCredentials {
  const AccountCredentials({
    required this.apiKey,
    this.writeApiKey,
  });

  final String apiKey;
  final String? writeApiKey;

  bool get hasAnyKey =>
      apiKey.trim().isNotEmpty || (writeApiKey?.trim().isNotEmpty ?? false);

  Map<String, String> toMap() => {
        if (apiKey.trim().isNotEmpty) 'apiKey': apiKey.trim(),
        if (writeApiKey != null && writeApiKey!.trim().isNotEmpty)
          'writeApiKey': writeApiKey!.trim(),
      };

  static AccountCredentials? fromMap(Map<dynamic, dynamic> map) {
    final readKey = map['apiKey']?.toString().trim() ?? '';
    final rawWrite = map['writeApiKey']?.toString().trim();
    final writeKey = (rawWrite != null && rawWrite.isNotEmpty) ? rawWrite : null;
    if (readKey.isEmpty && writeKey == null) return null;
    return AccountCredentials(apiKey: readKey, writeApiKey: writeKey);
  }
}

/// Hardware-backed credential storage abstraction (Android Keystore / iOS Keychain).
abstract class CredentialStore {
  /// Loads all stored credentials keyed by account ID, or `null` if unavailable.
  Future<Map<String, AccountCredentials>?> loadAll();

  /// Persists the complete credentials map. Returns `true` if persisted securely.
  Future<bool> saveAll(Map<String, AccountCredentials> credentials);

  /// Deletes credentials for a single account ID.
  Future<void> deleteAccount(String accountId);
}

/// Platform implementation backed by Android Keystore (AES-256-GCM) and iOS Keychain
/// over a native MethodChannel with zero external plugin dependencies.
class PlatformSecureCredentialStore implements CredentialStore {
  const PlatformSecureCredentialStore();

  static const _channel = MethodChannel('org.emoncms.myapps/secure_storage');

  bool get _isMobilePlatform => Platform.isAndroid || Platform.isIOS;

  @override
  Future<Map<String, AccountCredentials>?> loadAll() async {
    if (!_isMobilePlatform) return null;
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('readAllCredentials');
      if (raw == null) return {};
      final result = <String, AccountCredentials>{};
      raw.forEach((key, value) {
        if (value is Map) {
          final creds = AccountCredentials.fromMap(value);
          if (creds != null) {
            result[key.toString()] = creds;
          }
        }
      });
      return result;
    } catch (_) {
      // Unavailable in widget/unit tests or unsupported host platforms.
      return null;
    }
  }

  @override
  Future<bool> saveAll(Map<String, AccountCredentials> credentials) async {
    if (!_isMobilePlatform) return false;
    try {
      final payload = <String, Map<String, String>>{};
      credentials.forEach((id, creds) {
        if (creds.hasAnyKey) {
          payload[id] = creds.toMap();
        }
      });
      final ok = await _channel.invokeMethod<bool>('writeAllCredentials', {
        'credentials': payload,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> deleteAccount(String accountId) async {
    if (!_isMobilePlatform) return;
    try {
      await _channel.invokeMethod<void>('deleteAccountCredentials', {
        'accountId': accountId,
      });
    } catch (_) {
      // Best-effort cleanup; ignored when platform channel is unavailable.
    }
  }
}

/// In-memory [CredentialStore] implementation for unit and widget testing.
class InMemoryCredentialStore implements CredentialStore {
  InMemoryCredentialStore([Map<String, AccountCredentials>? initial])
      : _store = Map<String, AccountCredentials>.from(initial ?? const {});

  final Map<String, AccountCredentials> _store;

  Map<String, AccountCredentials> get snapshot => Map.unmodifiable(_store);

  @override
  Future<Map<String, AccountCredentials>?> loadAll() async =>
      Map<String, AccountCredentials>.from(_store);

  @override
  Future<bool> saveAll(Map<String, AccountCredentials> credentials) async {
    _store
      ..clear()
      ..addAll(credentials);
    return true;
  }

  @override
  Future<void> deleteAccount(String accountId) async {
    _store.remove(accountId);
  }
}
