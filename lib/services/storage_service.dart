import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/user.dart';

class StorageService {
  static const String tokenKey = 'auth_token';
  static const _profileKey = 'offline_authenticated_profile';

  Future<void> clearProfile() => _storage.delete(key: _profileKey);

  Future<void> saveProfile(User user) =>
      _storage.write(key: _profileKey, value: jsonEncode(user.toJson()));

  Future<User?> readProfile() async {
    final saved = await _storage.read(key: _profileKey);
    return saved == null
        ? null
        : User.fromJson(jsonDecode(saved) as Map<String, dynamic>);
  }

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<void> saveToken(String token) async {
    await _storage.write(key: tokenKey, value: token);
  }

  Future<String?> getToken() async {
    return await _storage.read(key: tokenKey);
  }

  Future<void> deleteToken() async {
    await _storage.delete(key: tokenKey);
  }

  Future<void> clearAll() async {
    await _storage.deleteAll();
  }

  Future<bool> hasToken() async {
    final token = await getToken();

    return token != null && token.isNotEmpty;
  }
}
