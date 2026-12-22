/// Display helpers (TZS amounts are computed server-side).
abstract final class AppFormat {
  static const _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// `TZS 12,000` or `TZS 143,437.50` when the value has a fractional part.
  static String tzs(num? amount) {
    if (amount == null) return 'TZS —';
    final value = amount.toDouble();
    final negative = value < 0;
    final abs = value.abs();
    final rounded = abs.roundToDouble();
    final hasFraction = (abs - rounded).abs() > 0.004;
    final String formatted;
    if (hasFraction) {
      final whole = abs.floor();
      final cents = ((abs - whole) * 100).round();
      final centsPart = cents == 100 ? 0 : cents;
      final wholePart = cents == 100 ? whole + 1 : whole;
      formatted = '${_group(wholePart.toString())}.'
          '${centsPart.toString().padLeft(2, '0')}';
    } else {
      formatted = _group(rounded.toInt().toString());
    }
    return negative ? '-TZS $formatted' : 'TZS $formatted';
  }

  static String _group(String raw) {
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final fromEnd = raw.length - i;
      buf.write(raw[i]);
      if (fromEnd > 1 && fromEnd % 3 == 1) buf.write(',');
    }
    return buf.toString();
  }

  static String _plainNumber(num value) {
    final rounded = value.roundToDouble();
    if ((value - rounded).abs() < 0.005) return value.round().toString();
    var text = value.toStringAsFixed(2);
    text = text.replaceFirst(RegExp(r'0+$'), '');
    return text.replaceFirst(RegExp(r'\.$'), '');
  }

  static String weight(num? value) {
    if (value == null) return '—';
    return '${_plainNumber(value)} kg';
  }

  static String percent(num? value) {
    if (value == null) return '—';
    return '${_plainNumber(value)}%';
  }

  /// `22 Dec 2026 · 07:30` from an ISO timestamp (local time).
  static String isoDateTime(String? iso) {
    if (iso == null || iso.trim().isEmpty) return '';
    final dt = DateTime.tryParse(iso.trim())?.toLocal();
    if (dt == null) return iso;
    final ymd = '${dt.year.toString().padLeft(4, '0')}-'
        '${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';
    final hm = '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
    return dateTime(ymd, hm);
  }

  static String km(num? value) {
    if (value == null) return '—';
    if (value == value.roundToDouble()) {
      return '${value.toInt()} km';
    }
    return '${value.toStringAsFixed(1)} km';
  }

  /// `dd MMM yyyy` from `YYYY-MM-DD` (or a full ISO timestamp).
  static String date(String? raw) {
    final d = _parseDate(raw);
    if (d == null) return raw ?? '—';
    return '${d.day.toString().padLeft(2, '0')} '
        '${_months[d.month - 1]} ${d.year}';
  }

  /// `HH:mm` from `HH:mm` or `HH:mm:ss`.
  static String time(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '—';
    final t = raw.trim();
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(t);
    if (match == null) return t;
    return '${match.group(1)!.padLeft(2, '0')}:${match.group(2)}';
  }

  static DateTime? _parseDate(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final t = raw.trim();
    // Plain YYYY-MM-DD.
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(t);
    if (m != null) {
      return DateTime(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    }
    return DateTime.tryParse(t);
  }

  /// `dd MMM yyyy · HH:mm` (or just the date when no time).
  static String dateTime(String? dateRaw, String? timeRaw) {
    final d = date(dateRaw);
    if (timeRaw == null || timeRaw.trim().isEmpty) return d;
    return '$d · ${time(timeRaw)}';
  }

  static String lastSeen(String? iso) {
    if (iso == null || iso.isEmpty) return 'Unknown';
    try {
      final dt = DateTime.parse(iso).toLocal();
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
          '${dt.day.toString().padLeft(2, '0')} $h:$m';
    } catch (_) {
      return iso;
    }
  }
}
