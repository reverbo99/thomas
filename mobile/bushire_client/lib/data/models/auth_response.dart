import 'json_utils.dart';
import 'user_model.dart';

class AuthResponse {
  const AuthResponse({
    required this.user,
    required this.token,
    this.tokenType = 'Bearer',
    this.verificationRequired = false,
  });

  final UserModel user;
  final String token;
  final String tokenType;
  final bool verificationRequired;

  factory AuthResponse.fromJson(Map<String, dynamic> json) {
    final userJson = json['user'];
    if (userJson is! Map) {
      throw const FormatException('Auth response missing user object');
    }
    final token = asStringOrNull(json['token']);
    if (token == null) {
      throw const FormatException('Auth response missing token');
    }
    return AuthResponse(
      user: UserModel.fromJson(asMap(userJson)),
      token: token,
      tokenType: asString(json['token_type'], 'Bearer'),
      verificationRequired: asBool(json['verification_required']),
    );
  }
}
