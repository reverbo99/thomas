import 'json_utils.dart';

class QuoteBreakdown {
  const QuoteBreakdown({
    this.fare = 0,
    this.serviceFee = 0,
    this.insuranceAmount = 0,
    this.insuranceEligible = false,
    this.luggageFee = 0,
    this.discountCode,
    this.discountAmount = 0,
    this.walletBalance = 0,
    this.walletApplied = 0,
    this.payableTotal = 0,
  });

  final num fare;
  final num serviceFee;
  final num insuranceAmount;
  final bool insuranceEligible;
  final num luggageFee;
  final String? discountCode;
  final num discountAmount;
  final num walletBalance;
  final num walletApplied;
  final num payableTotal;

  factory QuoteBreakdown.fromJson(Map<String, dynamic> json) {
    return QuoteBreakdown(
      fare: asNum(json['fare']),
      serviceFee: asNum(json['service_fee']),
      insuranceAmount: asNum(json['insurance_amount']),
      insuranceEligible: asBool(json['insurance_eligible']),
      luggageFee: asNum(json['luggage_fee']),
      discountCode: asStringOrNull(json['discount_code']),
      discountAmount: asNum(json['discount_amount']),
      walletBalance: asNum(json['wallet_balance']),
      walletApplied: asNum(json['wallet_applied']),
      payableTotal: asNum(json['payable_total']),
    );
  }
}

class QuotePerSeat {
  const QuotePerSeat({
    this.seat,
    this.fare = 0,
    this.serviceFee = 0,
    this.luggageFee = 0,
    this.insurance = 0,
    this.discount = 0,
    this.total = 0,
  });

  final String? seat;
  final num fare;
  final num serviceFee;
  final num luggageFee;
  final num insurance;
  final num discount;
  final num total;

  factory QuotePerSeat.fromJson(Map<String, dynamic> json) {
    return QuotePerSeat(
      seat: asStringOrNull(json['seat']),
      fare: asNum(json['fare']),
      serviceFee: asNum(json['service_fee']),
      luggageFee: asNum(json['luggage_fee']),
      insurance: asNum(json['insurance']),
      discount: asNum(json['discount']),
      total: asNum(json['total']),
    );
  }
}

/// Response of `POST /api/client/trip/{draft_id}/quote`.
class Quote {
  const Quote({
    required this.draftId,
    this.breakdown = const QuoteBreakdown(),
    this.perSeat = const [],
    this.warnings = const [],
  });

  final String draftId;
  final QuoteBreakdown breakdown;
  final List<QuotePerSeat> perSeat;
  final List<String> warnings;

  factory Quote.fromJson(Map<String, dynamic> json) {
    final perSeatRaw = json['per_seat'];
    final perSeat = perSeatRaw is List
        ? perSeatRaw
            .whereType<Map>()
            .map((e) => QuotePerSeat.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <QuotePerSeat>[];
    return Quote(
      draftId: asString(json['draft_id']),
      breakdown: QuoteBreakdown.fromJson(asMap(json['breakdown'])),
      perSeat: perSeat,
      warnings: asStringList(json['warnings']),
    );
  }

  Map<String, dynamic> toJson() => {
        'draft_id': draftId,
        'breakdown': {
          'fare': breakdown.fare,
          'service_fee': breakdown.serviceFee,
          'insurance_amount': breakdown.insuranceAmount,
          'insurance_eligible': breakdown.insuranceEligible,
          'luggage_fee': breakdown.luggageFee,
          'discount_code': breakdown.discountCode,
          'discount_amount': breakdown.discountAmount,
          'wallet_balance': breakdown.walletBalance,
          'wallet_applied': breakdown.walletApplied,
          'payable_total': breakdown.payableTotal,
        },
        'warnings': warnings,
      };
}
