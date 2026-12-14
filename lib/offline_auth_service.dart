import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'local_database.dart';

class OfflineAuthService {
  OfflineAuthService({FlutterSecureStorage? storage, LocalDatabase? database})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
          ),
      _database = database ?? LocalDatabase.instance;

  static const _tokenKey = 'projexia_access_token';
  static const _profileKey = 'projexia_profile';
  final FlutterSecureStorage _storage;
  final LocalDatabase _database;

  Future<String?> readToken() => _storage.read(key: _tokenKey);

  Future<bool> hasPreviouslyAuthenticatedSession() async =>
      (await readToken())?.isNotEmpty ?? false;

  Future<void> saveSuccessfulSession(
    String accessToken, {
    Map<String, dynamic>? profile,
  }) async {
    await _storage.write(key: _tokenKey, value: accessToken);
    if (profile != null && profile.isNotEmpty) {
      await _storage.write(key: _profileKey, value: jsonEncode(profile));
    } else {
      await _storage.delete(key: _profileKey);
    }
    if (profile != null && profile.isNotEmpty && LocalDatabase.isSupported) {
      await _database.saveProfile(profile);
    }
  }

  Future<Map<String, dynamic>?> readProfile() async {
    final value = await _storage.read(key: _profileKey);
    if (value == null || value.isEmpty) return null;
    final profile = jsonDecode(value);
    if (profile is! Map) {
      throw const FormatException('The saved profile is invalid.');
    }
    return Map<String, dynamic>.from(profile);
  }

  Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _profileKey);
    if (LocalDatabase.isSupported) await _database.clearAccountData();
  }
}
