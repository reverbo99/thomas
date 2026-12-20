import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Persists the in-progress ticketing draft so a network drop or app restart
/// does not lose the form.
class DraftStore {
  DraftStore({SharedPreferences? prefs}) : _prefs = prefs;

  static const _draftKey = 'client_booking_draft';
  static const _roundTripKey = 'client_round_trip_draft';

  SharedPreferences? _prefs;

  Future<SharedPreferences?> _instance() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      return _prefs;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(Map<String, dynamic> json) async {
    final prefs = await _instance();
    if (prefs == null) return;
    await prefs.setString(_draftKey, jsonEncode(json));
  }

  Future<Map<String, dynamic>?> load() async {
    final prefs = await _instance();
    if (prefs == null) return null;
    final raw = prefs.getString(_draftKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Corrupt draft — ignore.
    }
    return null;
  }

  Future<void> clear() async {
    final prefs = await _instance();
    if (prefs == null) return;
    await prefs.remove(_draftKey);
  }

  Future<void> saveRoundTrip(Map<String, dynamic> json) async {
    final prefs = await _instance();
    if (prefs == null) return;
    await prefs.setString(_roundTripKey, jsonEncode(json));
  }

  Future<Map<String, dynamic>?> loadRoundTrip() async {
    final prefs = await _instance();
    if (prefs == null) return null;
    final raw = prefs.getString(_roundTripKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Ignore.
    }
    return null;
  }

  Future<void> clearRoundTrip() async {
    final prefs = await _instance();
    if (prefs == null) return;
    await prefs.remove(_roundTripKey);
  }
}
