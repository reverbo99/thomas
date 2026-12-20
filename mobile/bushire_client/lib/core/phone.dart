/// Tanzanian phone normalization/validation helpers (the server normalizes again).
abstract final class PhoneUtils {
  static String strip(String raw) =>
      raw.replaceAll(RegExp(r'[\s\-()]'), '').trim();

  /// Returns a canonical-ish form: `+255XXXXXXXXX` when recognizable, else the
  /// stripped input unchanged.
  static String normalize(String raw) {
    final s = strip(raw);
    if (s.isEmpty) return s;
    if (s.startsWith('+')) return s;
    if (s.startsWith('255') && s.length == 12) return '+$s';
    if (s.startsWith('0') && s.length == 10) {
      return '+255${s.substring(1)}';
    }
    if (s.length == 9 && RegExp(r'^[67]\d{8}$').hasMatch(s)) {
      return '+255$s';
    }
    return s;
  }

  static bool isValid(String raw) {
    final s = strip(raw);
    return RegExp(r'^(0\d{9}|\+255\d{9}|255\d{9}|[67]\d{8})$').hasMatch(s);
  }

  static bool looksLikeEmail(String raw) {
    final s = raw.trim();
    return s.contains('@') && RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s);
  }

  static bool looksLikePhone(String raw) {
    final s = strip(raw);
    if (s.isEmpty) return false;
    final digits = s.replaceAll(RegExp(r'[^\d]'), '');
    return digits.length >= 9;
  }
}
