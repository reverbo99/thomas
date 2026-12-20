import 'json_utils.dart';
import 'seat_layout.dart';
import 'trip_result.dart';

class TripPoints {
  const TripPoints({this.boarding = const [], this.dropping = const []});

  final List<StopPoint> boarding;
  final List<StopPoint> dropping;

  factory TripPoints.fromJson(dynamic raw) {
    final map = asMap(raw);
    final boardingRaw = map['boarding'];
    final droppingRaw = map['dropping'];
    return TripPoints(
      boarding: _parse(boardingRaw),
      dropping: _parse(droppingRaw),
    );
  }

  static List<StopPoint> _parse(dynamic raw) {
    if (raw is! List) return const [];
    return raw.map(StopPoint.fromJson).toList(growable: false);
  }
}

class TripScheduleWindow {
  const TripScheduleWindow({this.start = '', this.end = ''});

  final String start;
  final String end;

  factory TripScheduleWindow.fromJson(dynamic raw) {
    final map = asMap(raw);
    return TripScheduleWindow(
      start: asString(map['start'] ?? map['departure_time']),
      end: asString(map['end'] ?? map['arrival_time']),
    );
  }
}

class TripDetail {
  const TripDetail({
    required this.busId,
    required this.routeId,
    required this.scheduleId,
    this.companyName = '',
    this.busFeatures = '',
    this.busType = '',
    this.totalSeats = 0,
    this.rawLayout,
    this.from = '',
    this.to = '',
    this.travelDate = '',
    this.routeDistance = 0,
    this.points = const TripPoints(),
    this.schedule = const TripScheduleWindow(),
  });

  final int busId;
  final int routeId;
  final int scheduleId;
  final String companyName;
  final String busFeatures;
  final String busType;
  final int totalSeats;
  final dynamic rawLayout;
  final String from;
  final String to;
  final String travelDate;
  final num routeDistance;
  final TripPoints points;
  final TripScheduleWindow schedule;

  SeatLayout get seatLayout =>
      SeatLayout.parse(rawLayout, totalSeats: totalSeats);

  factory TripDetail.fromJson(Map<String, dynamic> json) {
    final schedule = asMap(json['schedule']);
    final points = json['points'];
    return TripDetail(
      busId: asInt(json['bus_id']),
      routeId: asInt(json['route_id']),
      scheduleId: asInt(json['schedule_id']),
      companyName: asString(json['company_name'] ?? json['company']),
      busFeatures: asString(json['bus_features']),
      busType: asString(json['bus_type']),
      totalSeats: asInt(json['total_seats']),
      rawLayout: json['seat_layout_from'] ?? json['seat_layout'] ?? json['seate_json'],
      from: asString(json['from'] ?? json['search_from']),
      to: asString(json['to'] ?? json['search_to']),
      travelDate: asString(json['travel_date'] ?? json['schedule_date']),
      routeDistance: asNum(json['route_distance']),
      points: points == null
          ? const TripPoints()
          : TripPoints.fromJson(points),
      schedule: TripScheduleWindow(
        start: asString(schedule['start'] ?? json['start']),
        end: asString(schedule['end'] ?? json['end']),
      ),
    );
  }
}
