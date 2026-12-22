/// Schedule display rules shared by the ticket screen and native print data.
///
/// Mirrors the web ticket:
/// - reporting is 30 minutes before departure
/// - arrival rolls to the next day when its time is earlier than departure
abstract final class TicketSchedule {
  static String? reportingTime(String travelDate, String departure) {
    final dep = _parse(travelDate, departure);
    if (dep == null) return null;
    final reporting = dep.subtract(const Duration(minutes: 30));
    return _hhmm(reporting);
  }

  static String? arrivalDate(
    String travelDate,
    String departure,
    String arrival,
  ) {
    if (travelDate.trim().isEmpty) return null;
    final dep = _parse(travelDate, departure);
    final arr = _parse(travelDate, arrival);
    if (dep == null || arr == null) return travelDate;
    if (arr.isBefore(dep)) {
      final next = DateTime(arr.year, arr.month, arr.day + 1);
      return _yyyyMmDd(next);
    }
    return travelDate;
  }

  static DateTime? _parse(String date, String time) {
    final dm = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(date.trim());
    final tm = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(time.trim());
    if (dm == null || tm == null) return null;
    final year = int.parse(dm.group(1)!);
    final month = int.parse(dm.group(2)!);
    final day = int.parse(dm.group(3)!);
    final hour = int.parse(tm.group(1)!);
    final minute = int.parse(tm.group(2)!);
    if (hour > 23 || minute > 59) return null;
    return DateTime(year, month, day, hour, minute);
  }

  static String _hhmm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';

  static String _yyyyMmDd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
