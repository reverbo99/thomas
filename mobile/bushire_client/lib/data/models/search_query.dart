import 'city.dart';
import 'json_utils.dart';

class SearchQuery {
  const SearchQuery({
    required this.from,
    required this.to,
    required this.departureDate,
    this.busClass = 'any',
    this.passengers = 1,
  });

  final City from;
  final City to;

  /// `YYYY-MM-DD`.
  final String departureDate;

  /// `any` | `10` | `20` | `30` | `40`.
  final String busClass;
  final int passengers;

  Map<String, dynamic> toJson() => {
        'departure_city': from.id,
        'arrival_city': to.id,
        'departure_city_name': from.name,
        'arrival_city_name': to.name,
        'departure_date': departureDate,
        'bus_class': busClass,
        'passengers': passengers,
      };

  SearchQuery copyWith({
    City? from,
    City? to,
    String? departureDate,
    String? busClass,
    int? passengers,
  }) {
    return SearchQuery(
      from: from ?? this.from,
      to: to ?? this.to,
      departureDate: departureDate ?? this.departureDate,
      busClass: busClass ?? this.busClass,
      passengers: passengers ?? this.passengers,
    );
  }

  factory SearchQuery.fromJson(Map<String, dynamic> json) {
    return SearchQuery(
      from: City.fromJson(asMap(json['from'] ?? json['departure_city'])),
      to: City.fromJson(asMap(json['to'] ?? json['arrival_city'])),
      departureDate: asString(json['departure_date']),
      busClass: asString(json['bus_class'], 'any'),
      passengers: asInt(json['passengers'], 1),
    );
  }
}
