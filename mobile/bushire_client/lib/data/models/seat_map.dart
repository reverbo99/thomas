import 'json_utils.dart';

class SeatState {
  const SeatState({
    required this.label,
    this.taken = false,
    this.type,
  });

  final String label;
  final bool taken;
  final String? type;

  factory SeatState.fromJson(Map<String, dynamic> json) {
    return SeatState(
      label: asString(json['label'] ?? json['seat']),
      taken: asBool(json['taken'] ?? json['booked'] ?? json['occupied']),
      type: asStringOrNull(json['type']),
    );
  }
}

/// Response of `GET /api/client/trip/{draft_id}/seats`.
class SeatMap {
  const SeatMap({
    this.seats = const [],
    this.booked = const [],
    this.segmentPrice = 0,
    this.seatCountMax,
  });

  final List<SeatState> seats;
  final List<String> booked;
  final num segmentPrice;
  final int? seatCountMax;

  /// Labels that are unavailable (from both `taken` flags and `booked`).
  Set<String> get takenLabels => {
        ...booked,
        for (final s in seats)
          if (s.taken) s.label,
      };

  factory SeatMap.fromJson(Map<String, dynamic> json) {
    final seatsRaw = json['seats'];
    final seats = <SeatState>[];
    if (seatsRaw is List) {
      for (final item in seatsRaw) {
        if (item is Map) {
          seats.add(SeatState.fromJson(asMap(item)));
        } else if (item != null) {
          // Fallback: list of labels.
          seats.add(SeatState(label: item.toString()));
        }
      }
    }
    return SeatMap(
      seats: seats,
      booked: asStringList(json['booked']),
      segmentPrice: asNum(json['segment_price']),
      seatCountMax: asIntOrNull(json['seat_count_max']),
    );
  }
}
