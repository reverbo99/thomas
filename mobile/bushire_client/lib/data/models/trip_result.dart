import 'json_utils.dart';

/// A boarding/dropping point with optional segment price.
class StopPoint {
  const StopPoint({required this.point, this.amount});

  final String point;
  final num? amount;

  factory StopPoint.fromJson(dynamic raw) {
    if (raw is Map) {
      final map = asMap(raw);
      final point = asString(
        map['point'] ??
            map['name'] ??
            map['city'] ??
            map['city_name'] ??
            map['location'],
      );
      return StopPoint(
        point: point,
        amount: asDoubleOrNull(map['amount'] ?? map['price']),
      );
    }
    return StopPoint(point: asString(raw));
  }
}

class TripResult {
  const TripResult({
    required this.scheduleId,
    required this.busId,
    required this.routeId,
    required this.companyName,
    this.busFeatures = '',
    this.busType = '',
    this.from = '',
    this.to = '',
    this.via = const [],
    this.scheduleDate = '',
    this.start = '',
    this.end = '',
    this.segmentPrice = 0,
    this.remainSeats = 0,
    this.totalSeats = 0,
    this.matchedViaIntermediate = false,
    this.boardingPoints = const [],
    this.droppingPoints = const [],
  });

  final int scheduleId;
  final int busId;
  final int routeId;
  final String companyName;
  final String busFeatures;
  final String busType;
  final String from;
  final String to;
  final List<String> via;
  final String scheduleDate;
  final String start;
  final String end;
  final num segmentPrice;
  final int remainSeats;
  final int totalSeats;
  final bool matchedViaIntermediate;
  final List<StopPoint> boardingPoints;
  final List<StopPoint> droppingPoints;

  factory TripResult.fromJson(Map<String, dynamic> json) {
    return TripResult(
      scheduleId: asInt(json['schedule_id'] ?? json['scheduleId']),
      busId: asInt(json['bus_id'] ?? json['busId']),
      routeId: asInt(json['route_id'] ?? json['routeId']),
      companyName: asString(
        json['company_name'] ?? json['bus_company'] ?? json['company'],
      ),
      busFeatures: asString(json['bus_features']),
      busType: asString(json['bus_type']).isEmpty
          ? asString(json['bus_class'])
          : asString(json['bus_type']),
      from: asString(json['from'] ?? json['departure_city']),
      to: asString(json['to'] ?? json['arrival_city']),
      via: _parseVia(json['via']),
      scheduleDate: asString(json['schedule_date'] ?? json['travel_date']),
      start: asString(json['start'] ?? json['departure_time']),
      end: asString(json['end'] ?? json['arrival_time']),
      segmentPrice: asNum(json['segment_price'] ?? json['price']),
      remainSeats: asInt(json['remain_seats'] ?? json['available_seats']),
      totalSeats: asInt(json['total_seats']),
      matchedViaIntermediate: asBool(json['matched_via_intermediate']),
      boardingPoints: _parsePoints(json['boarding_points']),
      droppingPoints: _parsePoints(json['dropping_points']),
    );
  }

  Map<String, dynamic> toJson() => {
        'schedule_id': scheduleId,
        'bus_id': busId,
        'route_id': routeId,
        'company_name': companyName,
        'bus_features': busFeatures,
        'bus_type': busType,
        'from': from,
        'to': to,
        'via': via,
        'schedule_date': scheduleDate,
        'start': start,
        'end': end,
        'segment_price': segmentPrice,
        'remain_seats': remainSeats,
        'total_seats': totalSeats,
        'matched_via_intermediate': matchedViaIntermediate,
        'boarding_points': [
          for (final p in boardingPoints) {'point': p.point, 'amount': p.amount},
        ],
        'dropping_points': [
          for (final p in droppingPoints) {'point': p.point, 'amount': p.amount},
        ],
      };

  static List<String> _parseVia(dynamic raw) {
    if (raw is! List) return const [];
    final out = <String>[];
    for (final item in raw) {
      if (item is Map) {
        final m = asMap(item);
        final name = asString(m['name'] ?? m['city'] ?? m['city_name'] ?? m['via']);
        if (name.isNotEmpty) out.add(name);
      } else if (item != null) {
        final name = item.toString().trim();
        if (name.isNotEmpty) out.add(name);
      }
    }
    return out;
  }

  static List<StopPoint> _parsePoints(dynamic raw) {
    if (raw is! List) return const [];
    return raw.map(StopPoint.fromJson).toList(growable: false);
  }
}

/// Response wrapper for `POST /api/client/search`.
class SearchResponse {
  const SearchResponse({
    this.from = '',
    this.to = '',
    this.departureDate = '',
    this.passengers = 1,
    this.results = const [],
  });

  final String from;
  final String to;
  final String departureDate;
  final int passengers;
  final List<TripResult> results;

  factory SearchResponse.fromJson(Map<String, dynamic> json) {
    final search = asMap(json['search']);
    final list = json['results'];
    final results = list is List
        ? list
            .whereType<Map>()
            .map((e) => TripResult.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <TripResult>[];
    return SearchResponse(
      from: _cityName(search['departure_city'] ?? search['from']),
      to: _cityName(search['arrival_city'] ?? search['to']),
      departureDate: asString(search['departure_date']),
      passengers: asInt(search['passengers'], 1),
      results: results,
    );
  }

  static String _cityName(dynamic raw) {
    if (raw is Map) {
      final map = asMap(raw);
      return asString(map['name'] ?? map['city'] ?? map['city_name']);
    }
    return asString(raw);
  }
}
