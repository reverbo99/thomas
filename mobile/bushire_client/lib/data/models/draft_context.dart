import 'json_utils.dart';

/// Booking draft context returned by `POST /api/client/trip/context`.
class DraftContext {
  const DraftContext({
    required this.draftId,
    required this.busId,
    required this.routeId,
    required this.scheduleId,
    required this.travelDate,
    required this.searchFrom,
    required this.searchTo,
    required this.pickupPoint,
    required this.droppingPoint,
    this.boardingLocation = '',
    this.alightingLocation = '',
    this.droppingPointAmount = 0,
    this.routeDistance = 0,
  });

  final String draftId;
  final int busId;
  final int routeId;
  final int scheduleId;
  final String travelDate;
  final String searchFrom;
  final String searchTo;
  final String pickupPoint;
  final String droppingPoint;
  final String boardingLocation;
  final String alightingLocation;
  final num droppingPointAmount;
  final num routeDistance;

  factory DraftContext.fromJson(Map<String, dynamic> json) {
    return DraftContext(
      draftId: asString(json['draft_id'] ?? json['id']),
      busId: asInt(json['bus_id']),
      routeId: asInt(json['route_id']),
      scheduleId: asInt(json['schedule_id']),
      travelDate: asString(json['travel_date']),
      searchFrom: asString(json['search_from'] ?? json['from']),
      searchTo: asString(json['search_to'] ?? json['to']),
      pickupPoint: asString(json['pickup_point']),
      droppingPoint: asString(json['dropping_point']),
      boardingLocation: asString(json['boarding_location']),
      alightingLocation: asString(json['alighting_location']),
      droppingPointAmount: asNum(json['dropping_point_amount']),
      routeDistance: asNum(json['route_distance']),
    );
  }

  Map<String, dynamic> toJson() => {
        'draft_id': draftId,
        'bus_id': busId,
        'route_id': routeId,
        'schedule_id': scheduleId,
        'travel_date': travelDate,
        'search_from': searchFrom,
        'search_to': searchTo,
        'pickup_point': pickupPoint,
        'dropping_point': droppingPoint,
        'boarding_location': boardingLocation,
        'alighting_location': alightingLocation,
        'dropping_point_amount': droppingPointAmount,
        'route_distance': routeDistance,
      };

  DraftContext copyWith({
    String? draftId,
    String? pickupPoint,
    String? droppingPoint,
    String? boardingLocation,
    String? alightingLocation,
    num? droppingPointAmount,
    num? routeDistance,
  }) {
    return DraftContext(
      draftId: draftId ?? this.draftId,
      busId: busId,
      routeId: routeId,
      scheduleId: scheduleId,
      travelDate: travelDate,
      searchFrom: searchFrom,
      searchTo: searchTo,
      pickupPoint: pickupPoint ?? this.pickupPoint,
      droppingPoint: droppingPoint ?? this.droppingPoint,
      boardingLocation: boardingLocation ?? this.boardingLocation,
      alightingLocation: alightingLocation ?? this.alightingLocation,
      droppingPointAmount: droppingPointAmount ?? this.droppingPointAmount,
      routeDistance: routeDistance ?? this.routeDistance,
    );
  }
}
