import 'json_utils.dart';

class City {
  const City({required this.id, required this.name});

  final int id;
  final String name;

  factory City.fromJson(Map<String, dynamic> json) {
    return City(
      id: asInt(json['id']),
      name: asString(json['name']),
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  @override
  bool operator ==(Object other) =>
      other is City && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => name;
}

class PopularRoute {
  const PopularRoute({
    required this.fromCity,
    required this.toCity,
    required this.priceFrom,
  });

  final City fromCity;
  final City toCity;
  final num? priceFrom;

  factory PopularRoute.fromJson(Map<String, dynamic> json) {
    return PopularRoute(
      fromCity: City.fromJson(asMap(json['from_city'])),
      toCity: City.fromJson(asMap(json['to_city'])),
      priceFrom: asDoubleOrNull(json['price_from']),
    );
  }
}
