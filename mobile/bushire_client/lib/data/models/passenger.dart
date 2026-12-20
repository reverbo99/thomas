import 'json_utils.dart';

class Passenger {
  const Passenger({
    this.seat,
    required this.name,
    required this.phone,
    this.ageGroup = 'adult',
    this.gender,
    this.age,
    this.infantChild = false,
    this.category,
  });

  final String? seat;
  final String name;
  final String phone;

  /// `adult` | `child` | `infant` (server string accepted as-is).
  final String ageGroup;
  final String? gender;
  final int? age;
  final bool infantChild;
  final String? category;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'name': name,
      'phone': phone,
      'age_group': ageGroup,
      'infant_child': infantChild ? 1 : 0,
    };
    if (seat != null && seat!.isNotEmpty) map['seat'] = seat;
    if (gender != null && gender!.isNotEmpty) map['gender'] = gender;
    if (age != null) map['age'] = age;
    if (category != null && category!.isNotEmpty) map['category'] = category;
    return map;
  }

  factory Passenger.fromJson(Map<String, dynamic> json) {
    return Passenger(
      seat: asStringOrNull(json['seat']),
      name: asString(json['name']),
      phone: asString(json['phone']),
      ageGroup: asString(json['age_group'], 'adult'),
      gender: asStringOrNull(json['gender']),
      age: asIntOrNull(json['age']),
      infantChild: asBool(json['infant_child']),
      category: asStringOrNull(json['category']),
    );
  }
}
