import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/user_model.dart';

/// Persists Sanctum token, cached user, guest session token and guest lookup
/// token in secure storage.
class TokenStore {
  TokenStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _tokenKey = 'client_auth_token';
  static const _userKey = 'client_user';
  static const _guestKey = 'client_guest_token';
  static const _lookupKey = 'client_lookup_token';
  static const _lookupExpiryKey = 'client_lookup_expiry';
  static const _localeLegacyKey = 'client_locale';

  final FlutterSecureStorage _storage;

  Future<void> saveToken(String token) =>
      _storage.write(key: _tokenKey, value: token);

  Future<String?> readToken() => _storage.read(key: _tokenKey);

  Future<void> saveUser(UserModel user) =>
      _storage.write(key: _userKey, value: jsonEncode(user.toJson()));

  Future<UserModel?> readUser() async {
    final raw = await _storage.read(key: _userKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        return UserModel.fromJson(map);
      }
    } catch (_) {
      // Corrupt cache — ignore.
    }
    return null;
  }

  Future<void> saveSession({
    required String token,
    required UserModel user,
  }) async {
    await Future.wait([
      saveToken(token),
      saveUser(user),
    ]);
  }

  /// Clears the customer session (keeps guest + lookup tokens).
  Future<void> clearAuth() async {
    await Future.wait([
      _storage.delete(key: _tokenKey),
      _storage.delete(key: _userKey),
    ]);
  }

  /// Clears everything except the device guest token.
  Future<void> clear() async {
    await Future.wait([
      _storage.delete(key: _tokenKey),
      _storage.delete(key: _userKey),
      _storage.delete(key: _lookupKey),
      _storage.delete(key: _lookupExpiryKey),
    ]);
  }

  Future<bool> hasToken() async {
    final token = await readToken();
    return token != null && token.isNotEmpty;
  }

  // ── Guest session token ───────────────────────────────────────────────────

  Future<String?> readGuestToken() => _storage.read(key: _guestKey);

  Future<void> saveGuestToken(String token) =>
      _storage.write(key: _guestKey, value: token);

  Future<void> clearGuestToken() => _storage.delete(key: _guestKey);

  /// Returns the stored guest token or generates a local UUID v4.
  Future<String> ensureGuestToken() async {
    final existing = await readGuestToken();
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = generateUuidV4();
    await saveGuestToken(generated);
    return generated;
  }

  // ── Guest lookup token ────────────────────────────────────────────────────

  Future<String?> readLookupToken() => _storage.read(key: _lookupKey);

  Future<DateTime?> readLookupExpiry() async {
    final raw = await _storage.read(key: _lookupExpiryKey);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  Future<void> saveLookupToken(String token, {DateTime? expiresAt}) async {
    await _storage.write(key: _lookupKey, value: token);
    if (expiresAt != null) {
      await _storage.write(
        key: _lookupExpiryKey,
        value: expiresAt.toUtc().toIso8601String(),
      );
    } else {
      await _storage.delete(key: _lookupExpiryKey);
    }
  }

  Future<void> clearLookupToken() async {
    await Future.wait([
      _storage.delete(key: _lookupKey),
      _storage.delete(key: _lookupExpiryKey),
    ]);
  }

  /// Kept for compatibility with legacy key naming.
  String get legacyLocaleKey => _localeLegacyKey;

  static String generateUuidV4() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final b = bytes.map(hex).join();
    return '${b.substring(0, 8)}-${b.substring(8, 12)}-'
        '${b.substring(12, 16)}-${b.substring(16, 20)}-${b.substring(20)}';
  }
}
