import 'package:bushire_client/data/models/booking.dart';
import 'package:bushire_client/data/models/booking_model.dart';
import 'package:bushire_client/data/models/coaster_model.dart';
import 'package:bushire_client/data/models/quote.dart';
import 'package:bushire_client/data/models/seat_layout.dart';
import 'package:bushire_client/data/models/seat_map.dart';
import 'package:bushire_client/data/models/trip_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TripResult & search', () {
    test('parses search response with via and stop points', () {
      final response = SearchResponse.fromJson({
        'search': {
          'departure_city': 'Dar es Salaam',
          'arrival_city': 'Arusha',
          'departure_date': '2026-12-25',
          'passengers': 2,
        },
        'results': [
          {
            'schedule_id': 10,
            'bus_id': 3,
            'route_id': 7,
            'company_name': 'Hood',
            'bus_features': 'AC, WiFi',
            'bus_class': '30',
            'from': 'Dar es Salaam',
            'to': 'Arusha',
            'via': ['Morogoro', {'name': 'Moshi'}],
            'schedule_date': '2026-12-25',
            'start': '06:00:00',
            'end': '15:30:00',
            'segment_price': '25000',
            'remain_seats': 12,
            'total_seats': 40,
            'matched_via_intermediate': 1,
            'boarding_points': [
              {'point': 'Ubungo', 'amount': 25000},
              {'point': 'Morogoro', 'amount': 15000},
            ],
            'dropping_points': [
              {'point': 'Arusha', 'amount': 25000},
            ],
          }
        ],
      });

      expect(response.from, 'Dar es Salaam');
      expect(response.to, 'Arusha');
      expect(response.passengers, 2);
      expect(response.results, hasLength(1));
      final trip = response.results.first;
      expect(trip.scheduleId, 10);
      expect(trip.busId, 3);
      expect(trip.companyName, 'Hood');
      expect(trip.busType, '30');
      expect(trip.via, ['Morogoro', 'Moshi']);
      expect(trip.segmentPrice, 25000);
      expect(trip.remainSeats, 12);
      expect(trip.matchedViaIntermediate, isTrue);
      expect(trip.boardingPoints.map((p) => p.point), ['Ubungo', 'Morogoro']);
      expect(trip.boardingPoints[1].amount, 15000);
      expect(trip.droppingPoints.single.point, 'Arusha');
    });
  });

  group('SeatLayout', () {
    test('parses JSON layout with aisles', () {
      final layout = SeatLayout.parse({
        'rows': 2,
        'cols': 5,
        'aisles': [
          {'row': 1, 'col': 3},
        ],
        'seats': [
          {'row': 1, 'col': 1, 'label': 'A1'},
          {'row': 1, 'col': 2, 'label': 'A2'},
          {'row': 1, 'col': 4, 'label': 'A3'},
          {'row': 1, 'col': 5, 'label': 'A4'},
          {'row': 2, 'col': 1, 'label': 'B1'},
        ],
      });
      expect(layout.rows, 2);
      expect(layout.cols, 5);
      final labels = layout.cells.where((c) => c.hasSeat).map((c) => c.label);
      expect(labels, ['A1', 'A2', 'A3', 'A4', 'B1']);
      final aisle = layout.cells.firstWhere((c) => c.row == 1 && c.col == 3);
      expect(aisle.hasSeat, isFalse);
      expect(aisle.isAisle, isTrue);
    });

    test('parses JSON string layout and falls back for garbage', () {
      final layout = SeatLayout.parse(
        '{"rows":1,"cols":2,"seats":[{"row":1,"col":1,"label":"1"},'
        '{"row":1,"col":2,"label":"2"}]}',
      );
      expect(layout.rows, 1);
      expect(layout.cells.where((c) => c.hasSeat).length, 2);

      final fallback = SeatLayout.parse('not json', totalSeats: 8);
      expect(fallback.rows, 2);
      expect(fallback.cells.where((c) => c.hasSeat).length, 8);
    });

    test('fallback layout has numbered seat labels', () {
      final layout = SeatLayout.fallback(40);
      final labels = layout.cells
          .where((c) => c.hasSeat)
          .map((c) => c.label)
          .toList();
      expect(labels, hasLength(40));
      expect(labels.first, 'A1');
      expect(labels.toSet().length, 40);
    });
  });

  group('SeatMap', () {
    test('takenLabels unions booked list and taken flags', () {
      final map = SeatMap.fromJson({
        'seats': [
          {'label': 'A1', 'taken': true},
          {'label': 'A2', 'taken': false},
          'A3',
        ],
        'booked': ['A4'],
        'segment_price': 20000,
        'seat_count_max': 6,
      });
      expect(map.segmentPrice, 20000);
      expect(map.seatCountMax, 6);
      expect(map.takenLabels, {'A1', 'A4'});
      expect(map.seats.map((s) => s.label), ['A1', 'A2', 'A3']);
    });
  });

  group('Quote', () {
    test('parses breakdown, per-seat rows and warnings', () {
      final quote = Quote.fromJson({
        'draft_id': 'draft-1',
        'breakdown': {
          'fare': 40000,
          'service_fee': 2000,
          'insurance_amount': 1000,
          'insurance_eligible': true,
          'luggage_fee': 5000,
          'discount_code': 'SAVE10',
          'discount_amount': 4000,
          'wallet_balance': 3000,
          'wallet_applied': 3000,
          'payable_total': 41000,
        },
        'per_seat': [
          {'seat': 'A2', 'fare': 20000, 'service_fee': 1000, 'total': 20500},
          {'seat': 'A3', 'fare': 20000, 'service_fee': 1000, 'total': 20500},
        ],
        'warnings': ['Seats are held for 10 minutes'],
      });
      expect(quote.draftId, 'draft-1');
      expect(quote.breakdown.fare, 40000);
      expect(quote.breakdown.serviceFee, 2000);
      expect(quote.breakdown.insuranceEligible, isTrue);
      expect(quote.breakdown.discountCode, 'SAVE10');
      expect(quote.breakdown.discountAmount, 4000);
      expect(quote.breakdown.walletApplied, 3000);
      expect(quote.breakdown.payableTotal, 41000);
      expect(quote.perSeat.map((s) => s.seat), ['A2', 'A3']);
      expect(quote.warnings, ['Seats are held for 10 minutes']);
    });
  });

  group('Booking', () {
    test('parses full booking with can flags and seat csv', () {
      final booking = Booking.fromJson({
        'id': 55,
        'booking_code': 'HIS-0055',
        'payment_status': 'Paid',
        'travel_date': '2026-12-25',
        'start': '06:00',
        'end': '15:30',
        'seat': 'A2,A3',
        'passenger_name': 'Jane Doe',
        'contact_phone': '+255712345678',
        'contact_email': 'jane@example.com',
        'bus': {'id': 3, 'company_name': 'Hood', 'bus_number': 'T123ABC'},
        'route': {'from': 'Dar es Salaam', 'to': 'Arusha', 'via': ['Moshi']},
        'pickup_point': 'Ubungo',
        'dropping_point': 'Arusha',
        'boarding_location': 'Gate 2',
        'payment_method': 'clickpesa',
        'amounts': {
          'fare': 40000,
          'service_fee': 2000,
          'insurance': 1000,
          'paid_total': 43000,
        },
        'excess_luggage': true,
        'transaction_ref_id': 'RTX-1',
        'can': {
          'cancel': true,
          'refund': true,
          'rebook': true,
          'transfer': false,
          'pay_resaved': false,
          'cancel_resaved': false,
        },
      });
      expect(booking.id, 55);
      expect(booking.bookingCode, 'HIS-0055');
      expect(booking.isPaid, isTrue);
      expect(booking.isResaved, isFalse);
      expect(booking.travelDate, '2026-12-25');
      expect(booking.scheduleStart, '06:00');
      expect(booking.seats, ['A2', 'A3']);
      expect(booking.seatCsv, 'A2,A3');
      expect(booking.bus.companyName, 'Hood');
      expect(booking.route.via, ['Moshi']);
      expect(booking.amounts.paidTotal, 43000);
      expect(booking.excessLuggage, isTrue);
      expect(booking.can.cancel, isTrue);
      expect(booking.can.transfer, isFalse);
      expect(booking.transactionRefId, 'RTX-1');
    });

    test('infers can flags from status when can is absent', () {
      final resaved = Booking.fromJson({
        'id': 1,
        'payment_status': 'resaved',
        'resaved_until': '2026-12-21 10:00:00',
      });
      expect(resaved.isResaved, isTrue);
      expect(resaved.can.payResaved, isTrue);
      expect(resaved.can.cancelResaved, isTrue);
      expect(resaved.can.cancel, isFalse);

      final paid = Booking.fromJson({'id': 2, 'payment_status': 'Reserved'});
      expect(paid.isPaid, isTrue);
      expect(paid.can.cancel, isTrue);
      expect(paid.can.refund, isTrue);
    });

    test('normalizes payment statuses', () {
      expect(PaymentStatus.normalize('reserved'), PaymentStatus.paid);
      expect(PaymentStatus.normalize('completed'), PaymentStatus.paid);
      expect(PaymentStatus.normalize('cancelled'), PaymentStatus.cancel);
      expect(PaymentStatus.normalize('refund_pending'),
          PaymentStatus.refundPending);
      expect(PaymentStatus.normalize(''), PaymentStatus.unpaid);
      expect(PaymentStatus.isTerminalFailure('Fail'), isTrue);
      expect(PaymentStatus.isTerminalFailure('Paid'), isFalse);
    });

    test('parses full web-ticket details from the booking API', () {
      final booking = Booking.fromJson({
        'id': 88,
        'booking_code': 'OC-0088',
        'payment_status': 'Paid',
        'travel_date': '2026-12-22',
        'schedule_start': '23:45',
        'schedule_end': '06:15',
        'reporting_time': '23:15',
        'arrival_date': '2026-12-23',
        'issued_label': '21 Dec 2026 09:30 AM',
        'seat': 'A2,A3',
        'passenger_name': 'Jane Doe',
        'contact_phone': '+255712345678',
        'bus': {
          'id': 3,
          'company_name': 'Hood',
          'bus_number': 'T123ABC',
          'bus_type': 'Luxury',
          'conductor': 'C-11',
          'conductor_name': 'Musa',
          'registration_number': 'REG-778',
          'box': '1234',
          'city': 'Dar es Salaam',
          'route_from': 'Dar es Salaam',
          'route_to': 'Arusha',
        },
        'route': {
          'from': 'Ubungo',
          'to': 'Arusha',
          'bus_from': 'Dar es Salaam',
          'bus_to': 'Arusha',
          'via': ['Moshi'],
        },
        'passengers': [
          {'seat': 'A2', 'name': 'Jane Doe', 'phone': '+255712345678'},
          {'seat': 'A3', 'name': 'John Roe', 'phone': '+255700000001'},
        ],
        'vendor': {'name': 'Vendor One', 'contact': '+255711111111'},
        'insurance': {
          'enabled': true,
          'company': 'G.A Insurance',
          'type': 'Local',
          'policy': 'Safiri salama - Domestic',
          'amount': 1000,
          'start_date': '2026-12-22',
          'expire_date': '2026-12-23',
          'days': 2,
        },
        'luggage': {
          'enabled': true,
          'fee': 5000,
          'actual_weight': 12.5,
          'description': 'Suitcase',
          'fee_per_kg': 2500,
        },
        'tra': {
          'status': 'verified',
          'receipt_no': 'RCPT-1',
          'vnum': 'VNUM-2',
          'z_number': 'Z-3',
          'qr_url': 'https://tra.example/qr',
          'government_levy': 900,
          'government_levy_percent': 18,
        },
        'discount_code': 'SAVE10',
        'discount_percentage': 10,
        'amounts': {
          'fare': 40000,
          'service_fee': 2000,
          'insurance': 1000,
          'luggage': 5000,
          'discount': 4000,
          'paid_total': 44000,
        },
        'transaction_ref_id': 'RTX-88',
      });

      expect(booking.reportingTime, '23:15');
      expect(booking.arrivalDate, '2026-12-23');
      expect(booking.issuedLabel, '21 Dec 2026 09:30 AM');
      expect(booking.bus.conductor, 'C-11');
      expect(booking.bus.registrationNumber, 'REG-778');
      expect(booking.bus.poBox, '1234');
      expect(booking.bus.city, 'Dar es Salaam');
      expect(booking.bus.routeFrom, 'Dar es Salaam');
      expect(booking.bus.routeTo, 'Arusha');
      expect(booking.route.busFrom, 'Dar es Salaam');
      expect(booking.passengerEntries.map((p) => p.seat), ['A2', 'A3']);
      expect(booking.passengerEntries[1].name, 'John Roe');
      expect(booking.vendor.name, 'Vendor One');
      expect(booking.insurance.enabled, isTrue);
      expect(booking.insurance.policy, 'Safiri salama - Domestic');
      expect(booking.luggage.enabled, isTrue);
      expect(booking.luggage.actualWeight, 12.5);
      expect(booking.luggage.isEstimated, isFalse);
      expect(booking.tra.hasDetails, isTrue);
      expect(booking.tra.receiptNo, 'RCPT-1');
      expect(booking.tra.governmentLevy, 900);
      expect(booking.discountCode, 'SAVE10');
      expect(booking.discountPercentage, 10);
    });

    test('derives reporting and overnight arrival for older responses', () {
      final booking = Booking.fromJson({
        'id': 3,
        'travel_date': '2026-12-22',
        'schedule_start': '23:45',
        'schedule_end': '06:15',
        'seat': 'A2',
        'passenger_name': 'Jane Doe',
        'contact_phone': '+255712345678',
      });
      expect(booking.reportingTime, '23:15');
      expect(booking.arrivalDate, '2026-12-23');
      expect(booking.passengerEntries.single.seat, 'A2');
      expect(booking.passengerEntries.single.name, 'Jane Doe');
      expect(booking.passengerEntries.single.phone, '+255712345678');
      expect(booking.tra.hasDetails, isFalse);
    });
  });

  group('Lookup & round trip', () {
    test('lookup email requires verification', () {
      final result = LookupResult.fromJson({
        'method': 'email',
        'verification_required': true,
      });
      expect(result.method, 'email');
      expect(result.verificationRequired, isTrue);
      expect(result.lookupToken, isNull);
      expect(result.bookings, isEmpty);
    });

    test('lookup phone returns token and bookings', () {
      final result = LookupResult.fromJson({
        'method': 'phone',
        'verification_required': false,
        'lookup_token': 'lt-123',
        'expires_at': '2026-12-20T12:00:00Z',
        'bookings': [
          {'id': 9, 'booking_code': 'BK-9', 'payment_status': 'Paid'},
        ],
      });
      expect(result.lookupToken, 'lt-123');
      expect(result.bookings.single.bookingCode, 'BK-9');
    });

    test('round trip quote exposes breakdowns and total', () {
      final quote = RoundTripQuote.fromJson({
        'round_trip_token': 'rt-token',
        'outbound': {
          'breakdown': {'fare': 20000, 'payable_total': 21000},
        },
        'return': {
          'breakdown': {'fare': 22000, 'payable_total': 23000},
        },
        'total_payable': 44000,
      });
      expect(quote.roundTripToken, 'rt-token');
      expect(quote.outboundBreakdown.payableTotal, 21000);
      expect(quote.returnBreakdown.payableTotal, 23000);
      expect(quote.totalPayable, 44000);
    });
  });

  group('Special Hire models', () {
    test('CoasterModel parses availability and pricing', () {
      final coaster = CoasterModel.fromJson({
        'id': 4,
        'name': 'Coaster A',
        'plate_number': 'T456XYZ',
        'capacity': 30,
        'is_available': 1,
        'availability_status': 'available',
        'has_location': 1,
        'latitude': '-6.8',
        'longitude': '39.2',
        'pricing': {
          'base_price': 50000,
          'price_per_km': 1500,
          'min_km': 10,
        },
      });
      expect(coaster.id, 4);
      expect(coaster.name, 'Coaster A');
      expect(coaster.capacity, 30);
      expect(coaster.canBook, isTrue);
      expect(coaster.showsOnMap, isTrue);
      expect(coaster.latitude, closeTo(-6.8, 0.0001));
      expect(coaster.pricing?.basePrice, 50000);
      expect(coaster.pricing?.pricePerKm, 1500);
    });

    test('BookingModel parses order, payment and total', () {
      final order = BookingModel.fromJson({
        'id': 12,
        'order_code': 'SH-0012',
        'coaster': {'id': 4, 'name': 'Coaster A'},
        'customer_name': 'John Doe',
        'customer_phone': '0712345678',
        'pickup_location': 'Airport',
        'dropoff_location': 'Arusha',
        'hire_date': '2026-12-25 00:00:00',
        'hire_time': '08:30:00',
        'passengers_count': 10,
        'distance_km': 80,
        'total_amount': 170000,
        'order_status': 'confirmed',
        'payment_status': 'paid',
      });
      expect(order.id, 12);
      expect(order.orderCode, 'SH-0012');
      expect(order.coasterName, 'Coaster A');
      expect(order.hireDate, '2026-12-25');
      expect(order.hireTime, '08:30');
      expect(order.totalAmount, 170000);
      expect(order.orderStatus, 'confirmed');
      expect(order.paymentStatus, 'paid');
    });
  });
}
