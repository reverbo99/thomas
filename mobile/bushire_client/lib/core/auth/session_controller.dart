import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/api/api_client.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/local/token_store.dart';
import '../../data/models/auth_response.dart';
import '../../data/models/booking.dart';
import '../../data/models/user_model.dart';

/// Single source of truth for auth, guest session and guest lookup tokens.
///
/// The app never blocks browsing on login: [restore] runs at start-up, and
/// guests receive a device guest token automatically.
class SessionController extends ChangeNotifier {
  SessionController({
    required TokenStore tokenStore,
    required ClientApi clientApi,
  })  : _tokenStore = tokenStore,
        _clientApi = clientApi;

  final TokenStore _tokenStore;
  final ClientApi _clientApi;

  String? _token;
  UserModel? _user;
  String? _guestToken;
  String? _lookupToken;
  DateTime? _lookupExpiry;
  bool _restoring = true;

  bool get isRestoring => _restoring;
  bool get isLoggedIn => _token != null && _token!.isNotEmpty;
  UserModel? get currentUser => _user;
  String? get token => _token;

  /// Alias matching the legacy Special Hire code (`authRepository.currentUser`).
  UserModel? get user => _user;

  String? get guestToken => _guestToken;
  String? get lookupToken => _lookupToken;
  DateTime? get lookupExpiry => _lookupExpiry;

  bool get hasValidLookupToken {
    if (_lookupToken == null || _lookupToken!.isEmpty) return false;
    final expiry = _lookupExpiry;
    if (expiry == null) return true;
    return expiry.isAfter(DateTime.now().toUtc());
  }

  ApiClient get apiClient => _clientApi.raw;
  ClientApi get clientApi => _clientApi;

  /// Restores tokens, profile and guest session. Never throws.
  Future<void> restore() async {
    try {
      _token = await _tokenStore.readToken();
      _user = await _tokenStore.readUser();
      _guestToken = await _ensureGuestToken();

      final storedLookup = await _tokenStore.readLookupToken();
      final storedExpiry = await _tokenStore.readLookupExpiry();
      if (storedLookup != null &&
          storedLookup.isNotEmpty &&
          (storedExpiry == null ||
              storedExpiry.isAfter(DateTime.now().toUtc()))) {
        _lookupToken = storedLookup;
        _lookupExpiry = storedExpiry;
      } else if (storedLookup != null) {
        await _tokenStore.clearLookupToken();
      }

      if (isLoggedIn) {
        try {
          final profile = await _clientApi.profile();
          _user = profile;
          await _tokenStore.saveUser(profile);
        } on ApiException catch (e) {
          if (e.statusCode == 401 || e.statusCode == 403) {
            await _clearAuthState();
          }
          // Network errors keep the cached session.
        } catch (_) {
          // Keep cached session on transient failures.
        }
      }
    } finally {
      _restoring = false;
      notifyListeners();
    }
  }

  Future<String?> _ensureGuestToken() async {
    final existing = await _tokenStore.readGuestToken();
    if (existing != null && existing.isNotEmpty) return existing;
    String? serverToken;
    try {
      serverToken = await _clientApi.guestSession();
    } catch (_) {
      // Offline / endpoint unavailable — fall back to a local UUID.
    }
    final token = (serverToken != null && serverToken.isNotEmpty)
        ? serverToken
        : TokenStore.generateUuidV4();
    await _tokenStore.saveGuestToken(token);
    return token;
  }

  Future<AuthResponse> login({
    required String email,
    required String password,
  }) async {
    final auth = await _clientApi.login(email: email, password: password);
    if (auth.user.role != null && !auth.user.isCustomer) {
      try {
        await _clientApi.logout();
      } catch (_) {
        // Best effort revoke of the non-customer token.
      }
      throw ApiException(
        message: 'This account is not a customer account.',
        statusCode: 403,
      );
    }
    await _persistSession(auth);
    return auth;
  }

  Future<AuthResponse> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String passwordConfirmation,
  }) async {
    final auth = await _clientApi.register(
      name: name,
      email: email,
      phone: phone,
      password: password,
      passwordConfirmation: passwordConfirmation,
    );
    await _persistSession(auth);
    return auth;
  }

  Future<void> _persistSession(AuthResponse auth) async {
    _token = auth.token;
    _user = auth.user;
    await _tokenStore.saveSession(token: auth.token, user: auth.user);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await _clientApi.logout();
    } on ApiException {
      // Still clear local credentials if the network/API call fails.
    } catch (_) {
      // Ignore.
    } finally {
      await _clearAuthState(clearLookup: true);
      notifyListeners();
    }
  }

  /// Called by [ApiClient] on 401 when a Bearer token was sent.
  FutureOr<void> handleUnauthorized() {
    // Fire-and-forget async clear; UI reacts to notifyListeners.
    _clearAuthState().whenComplete(notifyListeners);
  }

  Future<void> _clearAuthState({bool clearLookup = false}) async {
    _token = null;
    _user = null;
    await _tokenStore.clearAuth();
    if (clearLookup) {
      _lookupToken = null;
      _lookupExpiry = null;
      await _tokenStore.clearLookupToken();
    }
  }

  Future<UserModel> refreshProfile() async {
    final profile = await _clientApi.profile();
    _user = profile;
    await _tokenStore.saveUser(profile);
    notifyListeners();
    return profile;
  }

  /// Legacy alias used by the ported Special Hire profile screen.
  Future<UserModel> getProfile() => refreshProfile();

  Future<UserModel> updateProfile({
    String? name,
    String? email,
    String? phone,
    String? password,
    String? passwordConfirmation,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name.trim();
    if (email != null) body['email'] = email.trim();
    if (phone != null) body['phone'] = phone.trim();
    if (password != null && password.isNotEmpty) {
      body['password'] = password;
      if (passwordConfirmation != null) {
        body['password_confirmation'] = passwordConfirmation;
      }
    }
    final updated = await _clientApi.updateProfile(body);
    _user = updated.role == null && _user?.role != null
        ? UserModel(
            id: updated.id,
            name: updated.name,
            email: updated.email,
            phone: updated.phone,
            contact: updated.contact ?? _user?.contact,
            role: _user?.role,
          )
        : updated;
    await _tokenStore.saveUser(_user!);
    notifyListeners();
    return _user!;
  }

  Future<void> changePassword({
    required String currentPassword,
    required String password,
    required String passwordConfirmation,
  }) async {
    await _clientApi.changePassword(
      currentPassword: currentPassword,
      password: password,
      passwordConfirmation: passwordConfirmation,
    );
  }

  // ── Guest lookup token ────────────────────────────────────────────────────

  Future<void> storeLookupToken({
    required String token,
    String? expiresAt,
  }) async {
    DateTime? expiry;
    if (expiresAt != null && expiresAt.isNotEmpty) {
      expiry = DateTime.tryParse(expiresAt);
    }
    _lookupToken = token;
    _lookupExpiry = expiry;
    await _tokenStore.saveLookupToken(token, expiresAt: expiry);
    notifyListeners();
  }

  Future<void> acceptLookupResult(LookupResult result) async {
    final token = result.lookupToken;
    if (token == null || token.isEmpty) return;
    await storeLookupToken(token: token, expiresAt: result.expiresAt);
  }

  Future<void> clearLookupToken() async {
    _lookupToken = null;
    _lookupExpiry = null;
    await _tokenStore.clearLookupToken();
    notifyListeners();
  }
}
