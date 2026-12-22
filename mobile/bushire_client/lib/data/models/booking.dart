import '../../core/ticket_schedule.dart';
import 'json_utils.dart';
import 'quote.dart';
import 'trip_detail.dart';

/// Booking payment status values used by the backend.
abstract final class PaymentStatus {
  static const unpaid = 'Unpaid';
  static const resaved = 'resaved';
  static const paid = 'Paid';
  static const fail = 'Fail';
  static const cancel = 'Cancel';
  static const refundPending = 'Refund Pending';
  static const refunded = 'Refunded';

  static bool isPaidLike(String? status) {
    final s = (status ?? '').toLowerCase();
    return s == 'paid' || s == 'reserved' || s == 'completed';
  }

  static bool isTerminalFailure(String? status) {
    final s = (status ?? '').toLowerCase();
    return s == 'fail' || s == 'failed' || s == 'cancel' ||
        s == 'cancelled' || s == 'refunded';
  }

  static String normalize(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return unpaid;
    final lower = s.toLowerCase();
    if (lower == 'unpaid') return unpaid;
    if (lower == 'resaved') return resaved;
    if (lower == 'paid' || lower == 'reserved' || lower == 'completed') {
      return paid;
    }
    if (lower == 'fail' || lower == 'failed') return fail;
    if (lower == 'cancel' || lower == 'cancelled') return cancel;
    if (lower == 'refund pending' || lower == 'refund_pending') {
      return refundPending;
    }
    if (lower == 'refunded') return refunded;
    return s;
  }
}

class BookingBus {
  const BookingBus({
    this.id,
    this.companyName = '',
    this.busNumber,
    this.features = '',
    this.busType = '',
    this.conductor,
    this.conductorName,
    this.registrationNumber,
    this.poBox,
    this.city,
    this.routeFrom = '',
    this.routeTo = '',
  });

  final int? id;
  final String companyName;
  final String? busNumber;
  final String features;
  final String busType;
  final String? conductor;
  final String? conductorName;
  final String? registrationNumber;
  final String? poBox;
  final String? city;
  final String routeFrom;
  final String routeTo;

  factory BookingBus.fromJson(dynamic raw) {
    final map = asMap(raw);
    return BookingBus(
      id: asIntOrNull(map['id'] ?? map['bus_id']),
      companyName: asString(
        map['company_name'] ?? map['company'] ?? map['bus_name'] ?? map['name'],
      ),
      busNumber: asStringOrNull(map['bus_number'] ?? map['plate_number']),
      features: asString(map['bus_features'] ?? map['features']),
      busType: asString(map['bus_type'] ?? map['bus_class']),
      conductor: asStringOrNull(map['conductor']),
      conductorName: asStringOrNull(map['conductor_name']),
      registrationNumber: asStringOrNull(map['registration_number']),
      poBox: asStringOrNull(map['box'] ?? map['po_box']),
      city: asStringOrNull(map['city'] ?? map['town']),
      routeFrom: asString(map['route_from']),
      routeTo: asString(map['route_to']),
    );
  }
}

class BookingRoute {
  const BookingRoute({
    this.from = '',
    this.to = '',
    this.busFrom = '',
    this.busTo = '',
    this.via = const [],
  });

  final String from;
  final String to;
  final String busFrom;
  final String busTo;
  final List<String> via;

  factory BookingRoute.fromJson(dynamic raw) {
    final map = asMap(raw);
    final viaRaw = map['via'];
    final via = <String>[];
    if (viaRaw is List) {
      for (final v in viaRaw) {
        if (v is Map) {
          final name = asString(asMap(v)['name'] ?? asMap(v)['city']);
          if (name.isNotEmpty) via.add(name);
        } else if (v != null && v.toString().isNotEmpty) {
          via.add(v.toString());
        }
      }
    } else if (viaRaw is String && viaRaw.isNotEmpty) {
      via.addAll(viaRaw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty));
    }
    return BookingRoute(
      from: asString(map['from'] ?? map['search_from']),
      to: asString(map['to'] ?? map['search_to']),
      busFrom: asString(map['bus_from'] ?? map['bus_route_from']),
      busTo: asString(map['bus_to'] ?? map['bus_route_to']),
      via: via,
    );
  }
}

class BookingAmounts {
  const BookingAmounts({
    this.fare = 0,
    this.serviceFee = 0,
    this.insurance = 0,
    this.luggage = 0,
    this.discount = 0,
    this.walletApplied = 0,
    this.paidTotal = 0,
  });

  final num fare;
  final num serviceFee;
  final num insurance;
  final num luggage;
  final num discount;
  final num walletApplied;
  final num paidTotal;

  factory BookingAmounts.fromJson(dynamic raw) {
    final map = asMap(raw);
    return BookingAmounts(
      fare: asNum(map['fare'] ?? map['bus_fare'] ?? map['bus_fee']),
      serviceFee: asNum(map['service_fee'] ?? map['service']),
      insurance: asNum(map['insurance'] ?? map['insurance_amount'] ?? map['bima']),
      luggage: asNum(map['luggage'] ?? map['luggage_fee'] ?? map['excess_luggage_fee']),
      discount: asNum(map['discount'] ?? map['discount_amount']),
      walletApplied: asNum(map['wallet_applied'] ?? map['wallet']),
      paidTotal: asNum(
        map['paid_total'] ?? map['total'] ?? map['total_amount'] ??
            map['payable_total'] ?? map['amount_paid'],
      ),
    );
  }
}

class BookingCan {
  const BookingCan({
    this.cancel = false,
    this.refund = false,
    this.rebook = false,
    this.transfer = false,
    this.payResaved = false,
    this.cancelResaved = false,
  });

  final bool cancel;
  final bool refund;
  final bool rebook;
  final bool transfer;
  final bool payResaved;
  final bool cancelResaved;

  factory BookingCan.fromJson(dynamic raw, String? status) {
    if (raw == null || raw is! Map) {
      final s = (status ?? '').toLowerCase();
      final paid = PaymentStatus.isPaidLike(s);
      final resaved = s == 'resaved';
      return BookingCan(
        cancel: paid,
        refund: paid,
        rebook: paid,
        transfer: paid,
        payResaved: resaved,
        cancelResaved: resaved,
      );
    }
    final map = asMap(raw);
    return BookingCan(
      cancel: asBool(map['cancel']),
      refund: asBool(map['refund']),
      rebook: asBool(map['rebook']),
      transfer: asBool(map['transfer']),
      payResaved: asBool(map['pay_resaved'] ?? map['payResaved']),
      cancelResaved: asBool(map['cancel_resaved'] ?? map['cancelResaved']),
    );
  }
}

class BookingPassenger {
  const BookingPassenger({
    this.seat = '',
    this.name = '',
    this.phone = '',
    this.ageGroup,
    this.gender,
    this.age,
  });

  final String seat;
  final String name;
  final String phone;
  final String? ageGroup;
  final String? gender;
  final int? age;

  factory BookingPassenger.fromJson(dynamic raw) {
    final map = asMap(raw);
    return BookingPassenger(
      seat: asString(map['seat']),
      name: asString(map['name']),
      phone: asString(map['phone']),
      ageGroup: asStringOrNull(map['age_group']),
      gender: asStringOrNull(map['gender']),
      age: asIntOrNull(map['age']),
    );
  }
}

class BookingVendor {
  const BookingVendor({this.name = '', this.contact = ''});

  final String name;
  final String contact;

  bool get isPresent => name.isNotEmpty || contact.isNotEmpty;

  factory BookingVendor.fromJson(dynamic raw) {
    final map = asMap(raw);
    return BookingVendor(
      name: asString(map['name']),
      contact: asString(map['contact'] ?? map['phone']),
    );
  }
}

class BookingInsurance {
  const BookingInsurance({
    this.enabled = false,
    this.company = '',
    this.type = '',
    this.policy = '',
    this.amount = 0,
    this.startDate,
    this.expireDate,
    this.days = 1,
  });

  final bool enabled;
  final String company;
  final String type;
  final String policy;
  final num amount;
  final String? startDate;
  final String? expireDate;
  final int days;

  factory BookingInsurance.fromJson(
    dynamic raw, {
    required bool fallbackEnabled,
    required num fallbackAmount,
    String? fallbackStart,
    String? fallbackExpire,
  }) {
    final map = asMap(raw);
    return BookingInsurance(
      enabled: map.isEmpty ? fallbackEnabled : asBool(map['enabled'], fallbackEnabled),
      company: asString(map['company']),
      type: asString(map['type']),
      policy: asString(map['policy']),
      amount: asNum(map['amount'], fallbackAmount),
      startDate: asStringOrNull(map['start_date']) ?? fallbackStart,
      expireDate: asStringOrNull(map['expire_date']) ?? fallbackExpire,
      days: asInt(map['days'], 1),
    );
  }
}

class BookingLuggage {
  const BookingLuggage({
    this.enabled = false,
    this.fee = 0,
    this.estimatedWeight,
    this.actualWeight,
    this.description,
    this.feePerKg = 0,
  });

  final bool enabled;
  final num fee;
  final num? estimatedWeight;
  final num? actualWeight;
  final String? description;
  final num feePerKg;

  bool get isEstimated => actualWeight == null && estimatedWeight != null;

  factory BookingLuggage.fromJson(
    dynamic raw, {
    required bool fallbackEnabled,
    required num fallbackFee,
  }) {
    final map = asMap(raw);
    return BookingLuggage(
      enabled: map.isEmpty ? fallbackEnabled : asBool(map['enabled'], fallbackEnabled),
      fee: asNum(map['fee'], fallbackFee),
      estimatedWeight: asDoubleOrNull(map['estimated_weight']),
      actualWeight: asDoubleOrNull(map['actual_weight']),
      description: asStringOrNull(map['description']),
      feePerKg: asNum(map['fee_per_kg']),
    );
  }
}

class BookingTra {
  const BookingTra({
    this.status,
    this.receiptNo,
    this.vnum,
    this.zNumber,
    this.qrUrl,
    this.governmentLevy = 0,
    this.governmentLevyPercent = 0,
  });

  final String? status;
  final String? receiptNo;
  final String? vnum;
  final String? zNumber;
  final String? qrUrl;
  final num governmentLevy;
  final num governmentLevyPercent;

  bool get hasDetails => [
        status,
        receiptNo,
        vnum,
        zNumber,
        qrUrl,
      ].any((v) => v != null && v.trim().isNotEmpty);

  factory BookingTra.fromJson(dynamic raw) {
    final map = asMap(raw);
    return BookingTra(
      status: asStringOrNull(map['status']),
      receiptNo: asStringOrNull(map['receipt_no']),
      vnum: asStringOrNull(map['vnum']),
      zNumber: asStringOrNull(map['z_number']),
      qrUrl: asStringOrNull(map['qr_url']),
      governmentLevy: asNum(map['government_levy']),
      governmentLevyPercent: asNum(map['government_levy_percent']),
    );
  }
}

class Booking {
  const Booking({
    required this.id,
    this.bookingCode = '',
    this.paymentStatus = 'Unpaid',
    this.resavedUntil,
    this.travelDate = '',
    this.scheduleStart = '',
    this.scheduleEnd = '',
    this.reportingTime,
    this.arrivalDate,
    this.issuedLabel,
    this.seatCsv = '',
    this.seats = const [],
    this.passengerName = '',
    this.contactPhone = '',
    this.contactEmail,
    this.bus = const BookingBus(),
    this.route = const BookingRoute(),
    this.passengers = const [],
    this.vendor = const BookingVendor(),
    this.insurance = const BookingInsurance(),
    this.luggage = const BookingLuggage(),
    this.tra = const BookingTra(),
    this.discountCode,
    this.discountPercentage,
    this.pickupPoint = '',
    this.droppingPoint = '',
    this.boardingLocation,
    this.alightingLocation,
    this.paymentMethod,
    this.amounts = const BookingAmounts(),
    this.bima,
    this.insuranceDate,
    this.excessLuggage = false,
    this.refundId,
    this.can = const BookingCan(),
    this.transactionRefId,
    this.createdAt,
    this.routeDistance,
  });

  final int id;
  final String bookingCode;
  final String paymentStatus;
  final String? resavedUntil;
  final String travelDate;
  final String scheduleStart;
  final String scheduleEnd;
  final String? reportingTime;
  final String? arrivalDate;
  final String? issuedLabel;
  final String seatCsv;
  final List<String> seats;
  final String passengerName;
  final String contactPhone;
  final String? contactEmail;
  final BookingBus bus;
  final BookingRoute route;
  final List<BookingPassenger> passengers;
  final BookingVendor vendor;
  final BookingInsurance insurance;
  final BookingLuggage luggage;
  final BookingTra tra;
  final String? discountCode;
  final num? discountPercentage;
  final String pickupPoint;
  final String droppingPoint;
  final String? boardingLocation;
  final String? alightingLocation;
  final String? paymentMethod;
  final BookingAmounts amounts;
  final num? bima;
  final String? insuranceDate;
  final bool excessLuggage;
  final dynamic refundId;
  final BookingCan can;
  final String? transactionRefId;
  final String? createdAt;
  final num? routeDistance;

  bool get isPaid => PaymentStatus.isPaidLike(paymentStatus);
  bool get isResaved => paymentStatus.toLowerCase() == 'resaved';
  bool get isUnpaid => paymentStatus.toLowerCase() == 'unpaid';

  /// Per-seat passenger rows, falling back to the single booking contact for
  /// older API responses that did not include `passengers`.
  List<BookingPassenger> get passengerEntries {
    if (passengers.isNotEmpty) return passengers;
    if (seats.isNotEmpty) {
      return [
        for (final seat in seats)
          BookingPassenger(
            seat: seat,
            name: passengerName,
            phone: contactPhone,
          ),
      ];
    }
    if (passengerName.isNotEmpty || contactPhone.isNotEmpty) {
      return [
        BookingPassenger(name: passengerName, phone: contactPhone),
      ];
    }
    return const [];
  }

  Booking copyWith({
    String? paymentStatus,
    String? bookingCode,
    String? resavedUntil,
    BookingCan? can,
  }) {
    return Booking(
      id: id,
      bookingCode: bookingCode ?? this.bookingCode,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      resavedUntil: resavedUntil ?? this.resavedUntil,
      travelDate: travelDate,
      scheduleStart: scheduleStart,
      scheduleEnd: scheduleEnd,
      reportingTime: reportingTime,
      arrivalDate: arrivalDate,
      issuedLabel: issuedLabel,
      seatCsv: seatCsv,
      seats: seats,
      passengerName: passengerName,
      contactPhone: contactPhone,
      contactEmail: contactEmail,
      bus: bus,
      route: route,
      passengers: passengers,
      vendor: vendor,
      insurance: insurance,
      luggage: luggage,
      tra: tra,
      discountCode: discountCode,
      discountPercentage: discountPercentage,
      pickupPoint: pickupPoint,
      droppingPoint: droppingPoint,
      boardingLocation: boardingLocation,
      alightingLocation: alightingLocation,
      paymentMethod: paymentMethod,
      amounts: amounts,
      bima: bima,
      insuranceDate: insuranceDate,
      excessLuggage: excessLuggage,
      refundId: refundId,
      can: can ?? this.can,
      transactionRefId: transactionRefId,
      createdAt: createdAt,
      routeDistance: routeDistance,
    );
  }

  factory Booking.fromJson(Map<String, dynamic> json) {
    final status = PaymentStatus.normalize(asStringOrNull(json['payment_status']));
    final seatRaw = json['seat'] ?? json['seats'] ?? json['seat_csv'];
    List<String> seats = [];
    String seatCsv = '';
    if (seatRaw is List) {
      seats = seatRaw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      seatCsv = seats.join(',');
    } else if (seatRaw != null) {
      seatCsv = seatRaw.toString();
      seats = seatCsv
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    final busRaw = json['bus'];
    final bus = busRaw is Map
        ? BookingBus.fromJson(busRaw)
        : BookingBus(
            id: asIntOrNull(json['bus_id']),
            companyName: asString(
              json['company_name'] ?? json['bus_name'] ?? json['company'],
            ),
            busNumber: asStringOrNull(json['bus_number']),
            features: asString(json['bus_features']),
            busType: asString(json['bus_type']),
          );
    final routeRaw = json['route'];
    final route = routeRaw is Map
        ? BookingRoute.fromJson(routeRaw)
        : BookingRoute(
            from: asString(json['from'] ?? json['search_from']),
            to: asString(json['to'] ?? json['search_to']),
          );
    final amountsRaw = json['amounts'];
    final amounts = amountsRaw is Map
        ? BookingAmounts.fromJson(amountsRaw)
        : BookingAmounts.fromJson(json);

    final travelDate = asString(json['travel_date'] ?? json['schedule_date']);
    final scheduleStart = asString(
      json['schedule_start'] ?? json['start'] ?? json['departure_time'],
    );
    final scheduleEnd = asString(
      json['schedule_end'] ?? json['end'] ?? json['arrival_time'],
    );
    final reportingTime = asStringOrNull(json['reporting_time']) ??
        TicketSchedule.reportingTime(travelDate, scheduleStart);
    final arrivalDate = asStringOrNull(json['arrival_date']) ??
        TicketSchedule.arrivalDate(travelDate, scheduleStart, scheduleEnd);

    final rawPassengers = asMapList(json['passengers'])
        .map(BookingPassenger.fromJson)
        .toList(growable: false);

    final bimaEnabled = asBool(json['bima']) || asNum(json['bima']) != 0;
    final insuranceDate = asStringOrNull(json['insurance_date']);
    final insuranceRaw = json['insurance'];
    final insurance = insuranceRaw is Map
        ? BookingInsurance.fromJson(
            insuranceRaw,
            fallbackEnabled: bimaEnabled || amounts.insurance > 0,
            fallbackAmount: amounts.insurance,
            fallbackStart: travelDate,
            fallbackExpire: insuranceDate,
          )
        : BookingInsurance(
            enabled: bimaEnabled || amounts.insurance > 0,
            amount: amounts.insurance,
            startDate: travelDate.isEmpty ? null : travelDate,
            expireDate: insuranceDate,
          );

    final excessLuggage = asBool(json['excess_luggage']) || amounts.luggage > 0;
    final luggageRaw = json['luggage'];
    final luggage = luggageRaw is Map
        ? BookingLuggage.fromJson(
            luggageRaw,
            fallbackEnabled: excessLuggage,
            fallbackFee: amounts.luggage,
          )
        : BookingLuggage(enabled: excessLuggage, fee: amounts.luggage);

    final vendorRaw = json['vendor'];
    final vendor = vendorRaw is Map
        ? BookingVendor.fromJson(vendorRaw)
        : BookingVendor(
            name: asString(json['vendor_name']),
            contact: asString(json['vendor_contact']),
          );

    return Booking(
      id: asInt(json['id'] ?? json['booking_id']),
      bookingCode: asString(
        json['booking_code'] ?? json['bookingCode'] ?? json['code'],
      ),
      paymentStatus: status,
      resavedUntil: asStringOrNull(json['resaved_until']),
      travelDate: travelDate,
      scheduleStart: scheduleStart,
      scheduleEnd: scheduleEnd,
      reportingTime: reportingTime,
      arrivalDate: arrivalDate,
      issuedLabel: asStringOrNull(json['issued_label']),
      seatCsv: seatCsv,
      seats: seats,
      passengerName: asString(
        json['passenger_name'] ?? json['name'] ?? json['passenger'],
      ),
      contactPhone: asString(
        json['contact_phone'] ?? json['contactNumber'] ?? json['phone'] ?? '',
      ),
      contactEmail: asStringOrNull(json['contact_email'] ?? json['email']),
      bus: bus,
      route: route,
      passengers: rawPassengers,
      vendor: vendor,
      insurance: insurance,
      luggage: luggage,
      tra: BookingTra.fromJson(json['tra']),
      discountCode: asStringOrNull(json['discount_code']),
      discountPercentage: asDoubleOrNull(json['discount_percentage']),
      pickupPoint: asString(json['pickup_point'] ?? json['pickup']),
      droppingPoint: asString(json['dropping_point'] ?? json['dropping']),
      boardingLocation: asStringOrNull(json['boarding_location']),
      alightingLocation: asStringOrNull(json['alighting_location']),
      paymentMethod: asStringOrNull(json['payment_method']),
      amounts: amounts,
      bima: asDoubleOrNull(json['bima'] ?? json['insurance_amount']),
      insuranceDate: insuranceDate,
      excessLuggage: excessLuggage,
      refundId: json['refund_id'],
      can: BookingCan.fromJson(json['can'], status),
      transactionRefId: asStringOrNull(
        json['transaction_ref_id'] ?? json['transactionRefId'],
      ),
      createdAt: asStringOrNull(json['created_at']),
      routeDistance: asDoubleOrNull(json['route_distance']),
    );
  }
}

/// Payment initiation descriptor returned by booking / retry / pay-resaved.
class PaymentInit {
  const PaymentInit({
    this.method = '',
    this.status = 'pending',
    this.instructions,
    this.redirectUrl,
    this.message,
  });

  final String method;

  /// `pending` | `paid` | `redirect` | `ussd_sent`.
  final String status;
  final String? instructions;
  final String? redirectUrl;
  final String? message;

  bool get isPaid => status.toLowerCase() == 'paid';
  bool get isRedirect => status.toLowerCase() == 'redirect';
  bool get isPending => !isPaid;

  factory PaymentInit.fromJson(dynamic raw) {
    final map = asMap(raw);
    return PaymentInit(
      method: asString(map['method'] ?? map['payment_method']),
      status: asString(map['status'], 'pending'),
      instructions: asStringOrNull(map['instructions']),
      redirectUrl: asStringOrNull(map['redirect_url'] ?? map['redirectUrl']),
      message: asStringOrNull(map['message']),
    );
  }
}

class BookingCreateResult {
  const BookingCreateResult({
    required this.bookingId,
    this.bookingCode = '',
    this.paymentStatus = 'Unpaid',
    this.booking,
    this.payment = const PaymentInit(),
    this.resavedUntil,
  });

  final int bookingId;
  final String bookingCode;
  final String paymentStatus;
  final Booking? booking;
  final PaymentInit payment;
  final String? resavedUntil;

  factory BookingCreateResult.fromJson(Map<String, dynamic> json) {
    final bookingMap = json['booking'];
    final booking =
        bookingMap is Map ? Booking.fromJson(asMap(bookingMap)) : null;
    final paymentMap = json['payment'];
    return BookingCreateResult(
      bookingId: asInt(
        json['booking_id'] ?? booking?.id ?? json['id'],
      ),
      bookingCode: asString(
        json['booking_code'] ?? booking?.bookingCode,
      ),
      paymentStatus: PaymentStatus.normalize(
        asStringOrNull(json['payment_status'] ?? booking?.paymentStatus),
      ),
      booking: booking,
      payment: paymentMap is Map
          ? PaymentInit.fromJson(paymentMap)
          : PaymentInit(
              method: asString(json['payment_method']),
              status: asString(json['payment_status']),
            ),
      resavedUntil: asStringOrNull(
        json['resaved_until'] ?? booking?.resavedUntil,
      ),
    );
  }
}

class BookingStatus {
  const BookingStatus({
    required this.id,
    this.bookingCode = '',
    this.paymentStatus = 'Unpaid',
    this.resavedUntil,
    this.travelDate = '',
    this.seat = '',
    this.bus = const BookingBus(),
    this.route = const BookingRoute(),
    this.paymentMethod,
    this.amounts = const BookingAmounts(),
    this.ticketReady = false,
    this.booking,
  });

  final int id;
  final String bookingCode;
  final String paymentStatus;
  final String? resavedUntil;
  final String travelDate;
  final String seat;
  final BookingBus bus;
  final BookingRoute route;
  final String? paymentMethod;
  final BookingAmounts amounts;
  final bool ticketReady;
  final Booking? booking;

  bool get isPaid => PaymentStatus.isPaidLike(paymentStatus);
  bool get isResaved => paymentStatus.toLowerCase() == 'resaved';
  bool get isFailed => PaymentStatus.isTerminalFailure(paymentStatus);
  bool get isUnpaid => paymentStatus.toLowerCase() == 'unpaid';

  factory BookingStatus.fromJson(Map<String, dynamic> json) {
    final status = PaymentStatus.normalize(asStringOrNull(json['payment_status']));
    final bookingMap = json['booking'];
    final booking =
        bookingMap is Map ? Booking.fromJson(asMap(bookingMap)) : null;
    return BookingStatus(
      id: asInt(json['id'] ?? json['booking_id'] ?? booking?.id),
      bookingCode: asString(
        json['booking_code'] ?? booking?.bookingCode,
      ),
      paymentStatus: status,
      resavedUntil: asStringOrNull(
        json['resaved_until'] ?? booking?.resavedUntil,
      ),
      travelDate: asString(
        json['travel_date'] ?? booking?.travelDate,
      ),
      seat: asString(json['seat'] ?? booking?.seatCsv),
      bus: json['bus'] is Map
          ? BookingBus.fromJson(json['bus'])
          : (booking?.bus ?? const BookingBus()),
      route: json['route'] is Map
          ? BookingRoute.fromJson(json['route'])
          : (booking?.route ?? const BookingRoute()),
      paymentMethod: asStringOrNull(
        json['payment_method'] ?? booking?.paymentMethod,
      ),
      amounts: json['amounts'] is Map
          ? BookingAmounts.fromJson(json['amounts'])
          : (booking?.amounts ?? const BookingAmounts()),
      ticketReady: asBool(
        json['ticket_ready'],
        status.toLowerCase() == 'paid',
      ),
      booking: booking,
    );
  }
}

class BookingListMeta {
  const BookingListMeta({
    this.currentPage = 1,
    this.lastPage = 1,
    this.total = 0,
  });

  final int currentPage;
  final int lastPage;
  final int total;

  factory BookingListMeta.fromJson(dynamic raw) {
    final map = asMap(raw);
    return BookingListMeta(
      currentPage: asInt(map['current_page'], 1),
      lastPage: asInt(map['last_page'], 1),
      total: asInt(map['total']),
    );
  }
}

class BookingListResult {
  const BookingListResult({
    this.items = const [],
    this.meta = const BookingListMeta(),
    this.groupedRoundTrips = const [],
  });

  final List<Booking> items;
  final BookingListMeta meta;
  final List<dynamic> groupedRoundTrips;

  factory BookingListResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((e) => Booking.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <Booking>[];
    final grouped = json['grouped_round_trips'];
    return BookingListResult(
      items: items,
      meta: BookingListMeta.fromJson(json['meta']),
      groupedRoundTrips: grouped is List ? grouped : const [],
    );
  }
}

class LookupResult {
  const LookupResult({
    this.method = 'phone',
    this.verificationRequired = false,
    this.lookupToken,
    this.expiresAt,
    this.bookings = const [],
  });

  /// `phone` | `email`.
  final String method;
  final bool verificationRequired;
  final String? lookupToken;
  final String? expiresAt;
  final List<Booking> bookings;

  factory LookupResult.fromJson(Map<String, dynamic> json) {
    final rawBookings = json['bookings'];
    final bookings = rawBookings is List
        ? rawBookings
            .whereType<Map>()
            .map((e) => Booking.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <Booking>[];
    return LookupResult(
      method: asString(json['method'], 'phone'),
      verificationRequired: asBool(json['verification_required']),
      lookupToken: asStringOrNull(json['lookup_token']),
      expiresAt: asStringOrNull(json['expires_at']),
      bookings: bookings,
    );
  }
}

class Wallet {
  const Wallet({this.balance = 0, this.currency = 'TZS'});

  final num balance;
  final String currency;

  factory Wallet.fromJson(Map<String, dynamic> json) {
    return Wallet(
      balance: asNum(json['balance']),
      currency: asString(json['currency'], 'TZS'),
    );
  }
}

class CancelResult {
  const CancelResult({
    required this.bookingId,
    this.paymentStatus = 'Cancel',
    this.refundAmount = 0,
    this.refundPercent = 0,
    this.refundedTo = 'wallet',
  });

  final int bookingId;
  final String paymentStatus;
  final num refundAmount;
  final num refundPercent;
  final String refundedTo;

  factory CancelResult.fromJson(Map<String, dynamic> json) {
    return CancelResult(
      bookingId: asInt(json['booking_id']),
      paymentStatus: asString(json['payment_status'], 'Cancel'),
      refundAmount: asNum(json['refund_amount']),
      refundPercent: asNum(json['refund_percent']),
      refundedTo: asString(json['refunded_to'], 'wallet'),
    );
  }
}

class RefundResult {
  const RefundResult({
    this.refundId,
    this.status = 'Pending',
    this.bookingPaymentStatus = 'Refund Pending',
    this.amount = 0,
  });

  final dynamic refundId;
  final String status;
  final String bookingPaymentStatus;
  final num amount;

  factory RefundResult.fromJson(Map<String, dynamic> json) {
    return RefundResult(
      refundId: json['refund_id'] ?? json['id'],
      status: asString(json['status'], 'Pending'),
      bookingPaymentStatus:
          asString(json['booking_payment_status'], 'Refund Pending'),
      amount: asNum(json['amount']),
    );
  }
}

class TransferBus {
  const TransferBus({
    this.id = 0,
    this.companyName = '',
    this.busFeatures = '',
    this.busType = '',
  });

  final int id;
  final String companyName;
  final String busFeatures;
  final String busType;

  factory TransferBus.fromJson(Map<String, dynamic> json) {
    return TransferBus(
      id: asInt(json['id'] ?? json['bus_id']),
      companyName: asString(json['company_name'] ?? json['company']),
      busFeatures: asString(json['bus_features']),
      busType: asString(json['bus_type']),
    );
  }
}

class TransferSchedule {
  const TransferSchedule({
    this.scheduleId = 0,
    this.busId = 0,
    this.date = '',
    this.start = '',
    this.end = '',
    this.points = const TripPoints(),
  });

  final int scheduleId;
  final int busId;
  final String date;
  final String start;
  final String end;
  final TripPoints points;

  factory TransferSchedule.fromJson(Map<String, dynamic> json) {
    return TransferSchedule(
      scheduleId: asInt(json['schedule_id'] ?? json['id']),
      busId: asInt(json['bus_id']),
      date: asString(json['date'] ?? json['schedule_date']),
      start: asString(json['start'] ?? json['departure_time']),
      end: asString(json['end'] ?? json['arrival_time']),
      points: TripPoints.fromJson(json['points']),
    );
  }
}

class TransferOptions {
  const TransferOptions({
    this.buses = const [],
    this.schedules = const [],
    this.amountDue = 0,
  });

  final List<TransferBus> buses;
  final List<TransferSchedule> schedules;
  final num amountDue;

  factory TransferOptions.fromJson(Map<String, dynamic> json) {
    final busesRaw = json['buses'];
    final schedulesRaw = json['schedules'];
    return TransferOptions(
      buses: busesRaw is List
          ? busesRaw
              .whereType<Map>()
              .map((e) => TransferBus.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false)
          : const [],
      schedules: schedulesRaw is List
          ? schedulesRaw
              .whereType<Map>()
              .map((e) =>
                  TransferSchedule.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false)
          : const [],
      amountDue: asNum(json['amount_due']),
    );
  }
}

/// Combined quote returned by `POST /api/client/round-trips/quote`.
class RoundTripQuote {
  const RoundTripQuote({
    this.roundTripToken = '',
    this.outboundBreakdown = const QuoteBreakdown(),
    this.returnBreakdown = const QuoteBreakdown(),
    this.totalPayable = 0,
    this.raw = const {},
  });

  final String roundTripToken;
  final QuoteBreakdown outboundBreakdown;
  final QuoteBreakdown returnBreakdown;
  final num totalPayable;
  final Map<String, dynamic> raw;

  factory RoundTripQuote.fromJson(Map<String, dynamic> json) {
    final outbound = asMap(json['outbound']);
    final inbound = asMap(json['return'] ?? json['inbound']);
    final combined = asMap(json['breakdown']);
    final total = asDoubleOrNull(
      json['total_payable'] ??
          json['payable_total'] ??
          combined['payable_total'] ??
          json['total'],
    );
    return RoundTripQuote(
      roundTripToken: asString(json['round_trip_token']),
      outboundBreakdown: QuoteBreakdown.fromJson(
        outbound['breakdown'] is Map ? asMap(outbound['breakdown']) : outbound,
      ),
      returnBreakdown: QuoteBreakdown.fromJson(
        inbound['breakdown'] is Map ? asMap(inbound['breakdown']) : inbound,
      ),
      totalPayable: total ??
          (asNum(combined['payable_total']) +
              asNum(asMap(outbound['breakdown'] ?? outbound)['payable_total']) +
              asNum(asMap(inbound['breakdown'] ?? inbound)['payable_total'])),
      raw: json,
    );
  }
}

class RoundTripBookingResult {
  const RoundTripBookingResult({
    this.booking1Id = 0,
    this.booking2Id = 0,
    this.paymentStatus = 'Unpaid',
    this.payment = const PaymentInit(),
    this.legs = const [],
  });

  final int booking1Id;
  final int booking2Id;
  final String paymentStatus;
  final PaymentInit payment;
  final List<Booking> legs;

  factory RoundTripBookingResult.fromJson(Map<String, dynamic> json) {
    final legsRaw = json['legs'];
    return RoundTripBookingResult(
      booking1Id: asInt(json['booking1_id'] ?? json['booking_1_id']),
      booking2Id: asInt(json['booking2_id'] ?? json['booking_2_id']),
      paymentStatus: PaymentStatus.normalize(
        asStringOrNull(json['payment_status']),
      ),
      payment: json['payment'] is Map
          ? PaymentInit.fromJson(json['payment'])
          : PaymentInit(
              method: asString(json['payment_method']),
              status: asString(json['payment_status']),
            ),
      legs: legsRaw is List
          ? legsRaw
              .whereType<Map>()
              .map((e) => Booking.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false)
          : const [],
    );
  }
}

/// Response of `GET /api/client/round-trips/{b1}/{b2}/status`.
class RoundTripStatus {
  const RoundTripStatus({
    this.leg1,
    this.leg2,
    this.paymentStatus = 'Unpaid',
  });

  final BookingStatus? leg1;
  final BookingStatus? leg2;
  final String paymentStatus;

  factory RoundTripStatus.fromJson(Map<String, dynamic> json) {
    final legsRaw = json['legs'];
    BookingStatus? leg1;
    BookingStatus? leg2;
    if (legsRaw is List && legsRaw.isNotEmpty) {
      if (legsRaw[0] is Map) {
        leg1 = BookingStatus.fromJson(asMap(legsRaw[0]));
      }
      if (legsRaw.length > 1 && legsRaw[1] is Map) {
        leg2 = BookingStatus.fromJson(asMap(legsRaw[1]));
      }
    }
    final rawLeg1 = json['leg1'] ?? json['booking1'];
    final rawLeg2 = json['leg2'] ?? json['booking2'];
    if (rawLeg1 is Map) leg1 = BookingStatus.fromJson(asMap(rawLeg1));
    if (rawLeg2 is Map) leg2 = BookingStatus.fromJson(asMap(rawLeg2));
    return RoundTripStatus(
      leg1: leg1,
      leg2: leg2,
      paymentStatus: PaymentStatus.normalize(
        asStringOrNull(json['payment_status'] ?? leg1?.paymentStatus),
      ),
    );
  }
}
