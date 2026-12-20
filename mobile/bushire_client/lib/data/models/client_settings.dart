import 'json_utils.dart';

/// Reference settings returned by `GET /api/client/settings`.
class ClientSettings {
  const ClientSettings({
    this.currency = 'TZS',
    this.locales = const ['en', 'sw'],
    this.servicePercentage = 0,
    this.serviceAdding = 0,
    this.excessLuggageFeePerKg = 2500,
    this.insuranceEligibleAboveKm = 99,
    this.insuranceNotToday = true,
    this.insuranceRate = 0,
    this.guestPaymentMethods = const ['clickpesa', 'mixx', 'dpo', 'airtel'],
    this.customerPaymentMethods = const [
      'clickpesa',
      'mixx',
      'dpo',
      'airtel',
      'wallet',
      'cash',
      'resave',
    ],
    this.testMode = false,
    this.clickpesaMin = 908,
    this.clickpesaMax = 3000000,
  });

  final String currency;
  final List<String> locales;
  final num servicePercentage;
  final num serviceAdding;
  final num excessLuggageFeePerKg;
  final num insuranceEligibleAboveKm;
  final bool insuranceNotToday;

  /// Server-provided insurance rate/premium hint (if any).
  final num insuranceRate;
  final List<String> guestPaymentMethods;
  final List<String> customerPaymentMethods;
  final bool testMode;
  final num clickpesaMin;
  final num clickpesaMax;

  factory ClientSettings.fromJson(Map<String, dynamic> json) {
    final insurance = asMap(json['insurance']);
    final payments = asMap(json['payment_methods']);
    final clickpesa = asMap(json['clickpesa']);

    return ClientSettings(
      currency: asString(json['currency'], 'TZS'),
      locales: json['locales'] is List
          ? asStringList(json['locales'])
          : const ['en', 'sw'],
      servicePercentage: asNum(json['service_percentage']),
      serviceAdding: asNum(json['service_adding']),
      excessLuggageFeePerKg: asNum(json['excess_luggage_fee_per_kg'], 2500),
      insuranceEligibleAboveKm: asNum(insurance['eligible_above_km'], 99),
      insuranceNotToday: asBool(insurance['not_today'], true),
      insuranceRate: asNum(
        insurance['rate'] ?? insurance['percentage'] ?? json['insurance_rate'],
      ),
      guestPaymentMethods: payments['guest'] is List
          ? asStringList(payments['guest'])
          : const ['clickpesa', 'mixx', 'dpo', 'airtel'],
      customerPaymentMethods: payments['customer'] is List
          ? asStringList(payments['customer'])
          : const [
              'clickpesa',
              'mixx',
              'dpo',
              'airtel',
              'wallet',
              'cash',
              'resave',
            ],
      testMode: asBool(json['test_mode']),
      clickpesaMin: asNum(clickpesa['min'], 908),
      clickpesaMax: asNum(clickpesa['max'], 3000000),
    );
  }

  List<String> paymentMethods({required bool isCustomer}) =>
      isCustomer ? customerPaymentMethods : guestPaymentMethods;
}
