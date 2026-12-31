import 'dart:io';

import 'package:flutter/services.dart';

/// Exception thrown when hardware-backed credential storage cannot read or persist secrets.
class CredentialStorageException implements Exception {
  const CredentialStorageException(this.message);
  final String message;

  @override
  String toString() => message;
}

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

enum CredentialLoadStatus { loaded, unsupported, failed }

enum CredentialSaveStatus { saved, unsupported, failed }

class CredentialLoadResult {
  const CredentialLoadResult({
    required this.status,
    this.credentials = const {},
    this.error,
  });

  final CredentialLoadStatus status;
  final Map<String, AccountCredentials> credentials;
  final String? error;
}

/// Hardware-backed credential storage abstraction (Android Keystore / iOS Keychain).
abstract class CredentialStore {
  /// Loads all stored credentials keyed by account ID, distinguishing an empty
  /// store (`loaded`), an unsupported host (`unsupported`), and a native read error (`failed`).
  Future<CredentialLoadResult> loadAll();

  /// Persists the complete credentials map, distinguishing `saved`, `unsupported`, and `failed`.
  Future<CredentialSaveStatus> saveAll(Map<String, AccountCredentials> credentials);

  /// Deletes credentials for a single account ID.
  Future<CredentialSaveStatus> deleteAccount(String accountId);
}

/// Platform implementation backed by Android Keystore (AES-256-GCM) and iOS Keychain
/// over a native MethodChannel with zero external plugin dependencies.
class PlatformSecureCredentialStore implements CredentialStore {
  const PlatformSecureCredentialStore();

  static const _channel = MethodChannel('org.emoncms.myapps/secure_storage');

  bool get _isMobilePlatform => Platform.isAndroid || Platform.isIOS;

  @override
  Future<CredentialLoadResult> loadAll() async {
    if (!_isMobilePlatform) {
      return const CredentialLoadResult(status: CredentialLoadStatus.unsupported);
    }
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('readAllCredentials');
      if (raw == null) {
        return const CredentialLoadResult(
          status: CredentialLoadStatus.failed,
          error: 'Secure storage returned null',
        );
      }
      final result = <String, AccountCredentials>{};
      raw.forEach((key, value) {
        if (value is Map) {
          final creds = AccountCredentials.fromMap(value);
          if (creds != null) {
            result[key.toString()] = creds;
          }
        }
      });
      return CredentialLoadResult(
        status: CredentialLoadStatus.loaded,
        credentials: result,
      );
    } on MissingPluginException {
      return const CredentialLoadResult(status: CredentialLoadStatus.unsupported);
    } catch (e) {
      return CredentialLoadResult(
        status: CredentialLoadStatus.failed,
        error: e.toString(),
      );
    }
  }

  @override
  Future<CredentialSaveStatus> saveAll(Map<String, AccountCredentials> credentials) async {
    if (!_isMobilePlatform) return CredentialSaveStatus.unsupported;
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
      return ok == true ? CredentialSaveStatus.saved : CredentialSaveStatus.failed;
    } on MissingPluginException {
      return CredentialSaveStatus.unsupported;
    } catch (_) {
      return CredentialSaveStatus.failed;
    }
  }

  @override
  Future<CredentialSaveStatus> deleteAccount(String accountId) async {
    if (!_isMobilePlatform) return CredentialSaveStatus.unsupported;
    try {
      final ok = await _channel.invokeMethod<bool>('deleteAccountCredentials', {
        'accountId': accountId,
      });
      return ok == true ? CredentialSaveStatus.saved : CredentialSaveStatus.failed;
    } on MissingPluginException {
      return CredentialSaveStatus.unsupported;
    } catch (_) {
      return CredentialSaveStatus.failed;
    }
  }
}

/// In-memory [CredentialStore] implementation for unit and widget testing.
class InMemoryCredentialStore implements CredentialStore {
  InMemoryCredentialStore(
    [Map<String, AccountCredentials>? initial,]
  ) : _store = Map<String, AccountCredentials>.from(initial ?? const {});

  final Map<String, AccountCredentials> _store;
  bool failReads = false;
  bool failWrites = false;

  Map<String, AccountCredentials> get snapshot => Map.unmodifiable(_store);

  @override
  Future<CredentialLoadResult> loadAll() async {
    if (failReads) {
      return const CredentialLoadResult(
        status: CredentialLoadStatus.failed,
        error: 'Simulated secure storage read failure',
      );
    }
    return CredentialLoadResult(
      status: CredentialLoadStatus.loaded,
      credentials: Map<String, AccountCredentials>.from(_store),
    );
  }

  @override
  Future<CredentialSaveStatus> saveAll(Map<String, AccountCredentials> credentials) async {
    if (failWrites) {
      return CredentialSaveStatus.failed;
    }
    _store
      ..clear()
      ..addAll(credentials);
    return CredentialSaveStatus.saved;
  }

  @override
  Future<CredentialSaveStatus> deleteAccount(String accountId) async {
    if (failWrites) {
      return CredentialSaveStatus.failed;
    }
    _store.remove(accountId);
    return CredentialSaveStatus.saved;
  }
}
