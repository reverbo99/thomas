import 'json_utils.dart';

class UserModel {
  const UserModel({
    required this.id,
    required this.name,
    required this.email,
    this.phone,
    this.contact,
    this.role,
  });

  final int id;
  final String name;
  final String email;
  final String? phone;
  final String? contact;
  final String? role;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: asInt(json['id']),
      name: asString(json['name']),
      email: asString(json['email']),
      phone: asStringOrNull(json['phone']),
      contact: asStringOrNull(json['contact']),
      role: asStringOrNull(json['role']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'phone': phone,
        'contact': contact,
        'role': role,
      };

  bool get isCustomer => (role ?? '').toLowerCase() == 'customer';

  /// Phone used for contact fields (falls back to contact).
  String? get preferredPhone =>
      (phone != null && phone!.isNotEmpty) ? phone : contact;
}
