import '../../data/models/trip_result.dart';

/// Ordering rules for bus boarding/dropping stop selection.
///
/// The API returns boarding and dropping stop lists in route order; combining
/// them lets us reject reversed pairs (for example boarding at Moshi and
/// dropping at DAR on a Dar es Salaam → Arusha route).
abstract final class StopPointRules {
  static List<StopPoint> dedupe(List<StopPoint> points) {
    final unique = <String, StopPoint>{};
    for (final p in points) {
      final name = p.point.trim();
      if (name.isNotEmpty) {
        unique.putIfAbsent(name, () => StopPoint(point: name, amount: p.amount));
      }
    }
    return unique.values.toList(growable: false);
  }

  static List<String> routeOrder(
    List<StopPoint> boarding,
    List<StopPoint> dropping,
  ) {
    final order = <String>[];
    for (final p in [...boarding, ...dropping]) {
      final name = p.point.trim();
      if (name.isNotEmpty && !order.contains(name)) order.add(name);
    }
    return order;
  }

  static bool isValidPair(List<String> order, String? pickup, String? drop) {
    if (pickup == null || drop == null) return false;
    if (pickup == drop) return false;
    final pi = order.indexOf(pickup);
    final di = order.indexOf(drop);
    if (pi < 0 || di < 0) return true;
    return di > pi;
  }

  /// Boarding stops that have at least one valid later dropping stop.
  static List<StopPoint> pickupOptions(
    List<StopPoint> boarding,
    List<StopPoint> dropping,
  ) {
    final all = dedupe(boarding);
    final drops = dedupe(dropping);
    final order = routeOrder(boarding, dropping);
    final valid = all
        .where((p) =>
            drops.any((d) => isValidPair(order, p.point, d.point)))
        .toList();
    return valid.isEmpty ? all : valid;
  }

  /// Dropping stops after [pickup] in route order.
  static List<StopPoint> droppingOptions(
    List<StopPoint> boarding,
    List<StopPoint> dropping,
    String? pickup,
  ) {
    final all = dedupe(dropping);
    if (pickup == null || pickup.isEmpty) return all;
    final order = routeOrder(boarding, dropping);
    return all
        .where((p) => isValidPair(order, pickup, p.point))
        .toList(growable: false);
  }

  /// Picks the preferred drop-off (usually the searched destination) when it
  /// is valid after [pickup], otherwise the last valid drop-off.
  static String? defaultDroppingAfter({
    required List<StopPoint> boarding,
    required List<StopPoint> dropping,
    required String pickup,
    String? preferred,
  }) {
    final options = droppingOptions(boarding, dropping, pickup)
        .where((p) => isValidPair(routeOrder(boarding, dropping), pickup, p.point))
        .toList();
    if (options.isEmpty) return null;
    if (preferred != null && options.any((p) => p.point == preferred)) {
      return preferred;
    }
    return options.last.point;
  }
}
