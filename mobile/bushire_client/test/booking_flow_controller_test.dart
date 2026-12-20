import 'dart:convert';

import 'package:bushire_client/core/auth/session_controller.dart';
import 'package:bushire_client/data/api/api_client.dart';
import 'package:bushire_client/data/api/client_api.dart';
import 'package:bushire_client/data/local/draft_store.dart';
import 'package:bushire_client/data/local/token_store.dart';
import 'package:bushire_client/data/models/city.dart';
import 'package:bushire_client/data/models/passenger.dart';
import 'package:bushire_client/data/models/search_query.dart';
import 'package:bushire_client/data/models/trip_result.dart';
import 'package:bushire_client/features/booking/booking_flow_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _ok(Object data) => http.Response(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {'content-type': 'application/json'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Map<String, dynamic>> captured;
  late BookingFlowController flow;
  late DraftStore draftStore;

  const tripJson = {
    'schedule_id': 10,
    'bus_id': 3,
    'route_id': 7,
    'company_name': 'Hood',
    'bus_class': '30',
    'from': 'Dar es Salaam',
    'to': 'Arusha',
    'schedule_date': '2026-12-25',
    'start': '06:00',
    'end': '15:30',
    'segment_price': 20000,
    'remain_seats': 20,
    'total_seats': 8,
    'boarding_points': [
      {'point': 'Ubungo', 'amount': 20000},
      {'point': 'Morogoro', 'amount': 12000},
    ],
    'dropping_points': [
      {'point': 'Arusha', 'amount': 20000},
    ],
  };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    captured = [];

    final mockHttp = MockClient((request) async {
      final path = request.url.path;
      dynamic body;
      if (request.body.isNotEmpty) {
        body = jsonDecode(request.body);
      }
      captured.add({
        'method': request.method,
        'path': path,
        'query': request.url.queryParameters,
        'body': body,
      });

      if (path == '/api/client/search') {
        return _ok({
          'results': [tripJson],
        });
      }
      if (path == '/api/client/trips/3') {
        return _ok({
          'bus_id': 3,
          'route_id': 7,
          'schedule_id': 10,
          'company_name': 'Hood',
          'total_seats': 8,
          'route_distance': 560,
          'travel_date': '2026-12-25',
          'seat_layout_from': {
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
              {'row': 2, 'col': 2, 'label': 'B2'},
              {'row': 2, 'col': 4, 'label': 'B3'},
              {'row': 2, 'col': 5, 'label': 'B4'},
            ],
          },
          'points': {
            'boarding': [
              {'point': 'Ubungo', 'amount': 20000},
              {'point': 'Morogoro', 'amount': 12000},
            ],
            'dropping': [
              {'point': 'Arusha', 'amount': 20000},
            ],
          },
          'schedule': {'start': '06:00', 'end': '15:30'},
        });
      }
      if (path == '/api/client/trip/context') {
        final b = body as Map<String, dynamic>;
        return _ok({
          'draft_id': 'draft-1',
          'bus_id': b['bus_id'],
          'route_id': b['route_id'],
          'schedule_id': b['schedule_id'],
          'travel_date': b['travel_date'],
          'search_from': b['search_from'],
          'search_to': b['search_to'],
          'pickup_point': b['pickup_point'],
          'dropping_point': b['dropping_point'],
          'boarding_location': b['boarding_location'],
          'alighting_location': b['alighting_location'],
          'dropping_point_amount': b['dropping_point_amount'],
          'route_distance': 560,
        });
      }
      if (path == '/api/client/trip/draft-1/seats' && request.method == 'GET') {
        return _ok({
          'seats': [
            {'label': 'A1', 'taken': false},
            {'label': 'A2', 'taken': false},
            {'label': 'A3', 'taken': false},
            {'label': 'A4', 'taken': false},
            {'label': 'B1', 'taken': false},
            {'label': 'B2', 'taken': false},
            {'label': 'B3', 'taken': false},
            {'label': 'B4', 'taken': false},
          ],
          'booked': ['A1'],
          'segment_price': 20000,
          'seat_count_max': 6,
        });
      }
      if (path == '/api/client/trip/draft-1/seats' && request.method == 'POST') {
        return _ok({'ok': true});
      }
      if (path == '/api/client/trip/draft-1/quote') {
        return _ok({
          'draft_id': 'draft-1',
          'breakdown': {
            'fare': 40000,
            'service_fee': 2000,
            'insurance_amount': 1000,
            'insurance_eligible': true,
            'luggage_fee': 5000,
            'discount_code': 'SAVE10',
            'discount_amount': 4000,
            'payable_total': 44000,
          },
          'per_seat': [
            {'seat': 'A2', 'fare': 20000, 'total': 22000},
            {'seat': 'A3', 'fare': 20000, 'total': 22000},
          ],
          'warnings': <String>[],
        });
      }
      if (path == '/api/client/bookings' && request.method == 'POST') {
        return _ok({
          'booking_id': 99,
          'booking_code': 'HIS-0099',
          'payment_status': 'Unpaid',
          'payment': {
            'method': 'clickpesa',
            'status': 'pending',
          },
        });
      }
      return http.Response(
        jsonEncode({'success': false, 'message': 'Unhandled $path'}),
        404,
      );
    });

    final apiClient = ApiClient(
      baseUrl: 'https://test.local',
      httpClient: mockHttp,
    );
    final clientApi = ClientApi(apiClient);
    final session = SessionController(
      tokenStore: TokenStore(),
      clientApi: clientApi,
    );
    draftStore = DraftStore();
    flow = BookingFlowController(
      api: clientApi,
      draftStore: draftStore,
      session: session,
    );
  });

  test('full one-way flow sends expected payloads and clears draft on booking',
      () async {
    final query = SearchQuery(
      from: const City(id: 1, name: 'Dar es Salaam'),
      to: const City(id: 2, name: 'Arusha'),
      departureDate: '2026-12-25',
      passengers: 2,
    );
    flow.startSearch(query);
    expect(flow.draftId, isNull);

    final trip = TripResult.fromJson(Map<String, dynamic>.from(tripJson));
    final detail = await flow.selectTrip(trip);
    expect(detail.routeDistance, 560);
    expect(flow.tripDetail, isNotNull);

    await flow.createContext(
      pickupPoint: 'Ubungo',
      droppingPoint: 'Arusha',
      boardingLocation: 'Gate 2',
      alightingLocation: 'Terminal',
    );
    expect(flow.draftId, 'draft-1');
    expect(flow.context?.pickupPoint, 'Ubungo');

    await flow.loadSeatMap();
    expect(flow.seatMap?.takenLabels, {'A1'});
    expect(flow.isSeatTaken('A1'), isTrue);
    expect(flow.toggleSeat('A1'), isFalse);

    expect(flow.toggleSeat('A2'), isTrue);
    expect(flow.toggleSeat('A3'), isTrue);
    // No third seat: passenger count is 2.
    expect(flow.toggleSeat('A4'), isFalse);
    expect(flow.selectedSeats, ['A2', 'A3']);

    await flow.submitSeats();
    final seatsPost = captured.firstWhere((c) =>
        c['path'] == '/api/client/trip/draft-1/seats' && c['method'] == 'POST');
    expect(seatsPost['body'], {
      'selected_seats': ['A2', 'A3'],
      'total_amount': 40000,
    });

    final quote = await flow.requestQuote(
      passengers: const [
        Passenger(seat: 'A2', name: 'Jane Doe', phone: '+255712345678'),
        Passenger(seat: 'A3', name: 'John Doe', phone: '+255713345678'),
      ],
      contactNumber: '+255712345678',
      contactEmail: 'jane@example.com',
      couponCode: 'SAVE10',
      insurance: true,
      insuranceDate: '2026-12-25',
      excessLuggage: true,
      estimatedWeight: '5',
      luggageDescription: 'Big bag',
      applyWallet: true,
    );

    expect(quote.breakdown.payableTotal, 44000);
    final quoteReq = captured
        .lastWhere((c) => c['path'] == '/api/client/trip/draft-1/quote');
    final body = quoteReq['body'] as Map<String, dynamic>;
    expect(body['Insurance'], 1);
    expect(body['insuranceDate'], '2026-12-25');
    expect(body['excess_luggage'], 1);
    expect(body['estimated_weight'], 5);
    expect(body['excess_luggage_description'], 'Big bag');
    expect(body['discount'], 'SAVE10');
    expect(body.containsKey('wallet_apply'), isFalse,
        reason: 'guests cannot apply wallet');
    expect((body['passengers'] as List), hasLength(2));
    expect((body['passengers'] as List).first['name'], 'Jane Doe');

    // Draft persisted with selected seats for crash/airplane recovery.
    final saved = await draftStore.load();
    expect(saved, isNotNull);
    expect(saved!['selected_seats'], ['A2', 'A3']);
    expect(saved['context']['draft_id'], 'draft-1');

    final result = await flow.createBooking(
      paymentMethod: 'clickpesa',
      paymentContact: '+255712345678',
    );
    expect(result.bookingId, 99);
    expect(result.bookingCode, 'HIS-0099');
    final createReq = captured
        .lastWhere((c) => c['path'] == '/api/client/bookings' && c['method'] == 'POST');
    expect(createReq['body'], {
      'draft_id': 'draft-1',
      'contactNumber': '+255712345678',
      'contactEmail': 'jane@example.com',
      'payment_method': 'clickpesa',
      'payment_contact': '+255712345678',
      'resave_ticket': 0,
    });
    expect(await draftStore.load(), isNull);

    // Restoring after reset finds no draft.
    expect(await flow.restoreFromDraft(), isFalse);
  });

  test('submitSeats requires at least one seat', () async {
    flow.startSearch(SearchQuery(
      from: const City(id: 1, name: 'A'),
      to: const City(id: 2, name: 'B'),
      departureDate: '2026-12-25',
    ));
    await flow.selectTrip(TripResult.fromJson(Map<String, dynamic>.from(tripJson)));
    await flow.createContext(pickupPoint: 'Ubungo', droppingPoint: 'Arusha');
    await flow.loadSeatMap();
    await expectLater(flow.submitSeats(), throwsA(isA<Exception>()));
  });

  test('draft restore reloads seats and passengers', () async {
    await draftStore.save({
      'query': {
        'from': {'id': 1, 'name': 'Dar es Salaam'},
        'to': {'id': 2, 'name': 'Arusha'},
        'departure_date': '2026-12-25',
        'bus_class': 'any',
        'passengers': 2,
      },
      'trip': tripJson,
      'context': {
        'draft_id': 'draft-1',
        'bus_id': 3,
        'route_id': 7,
        'schedule_id': 10,
        'travel_date': '2026-12-25',
        'search_from': 'Dar es Salaam',
        'search_to': 'Arusha',
        'pickup_point': 'Ubungo',
        'dropping_point': 'Arusha',
        'route_distance': 560,
      },
      'selected_seats': ['A2', 'A3'],
      'passengers': [
        {'seat': 'A2', 'name': 'Jane Doe', 'phone': '+255712345678'},
        {'seat': 'A3', 'name': 'John Doe', 'phone': '+255713345678'},
      ],
      'insurance': true,
      'insurance_date': '2026-12-25',
    });

    final restored = await flow.restoreFromDraft();
    expect(restored, isTrue);
    expect(flow.draftId, 'draft-1');
    expect(flow.selectedSeats, ['A2', 'A3']);
    expect(flow.passengers, hasLength(2));
    expect(flow.passengers.first.name, 'Jane Doe');
    expect(flow.insurance, isTrue);
    expect(flow.maxSeats, 2);
  });
}
