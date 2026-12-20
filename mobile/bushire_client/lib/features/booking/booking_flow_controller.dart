import 'package:flutter/foundation.dart';

import '../../core/auth/session_controller.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/local/draft_store.dart';
import '../../data/models/booking.dart';
import '../../data/models/city.dart';
import '../../data/models/draft_context.dart';
import '../../data/models/passenger.dart';
import '../../data/models/quote.dart';
import '../../data/models/search_query.dart';
import '../../data/models/seat_map.dart';
import '../../data/models/trip_detail.dart';
import '../../data/models/trip_result.dart';

/// State machine for one-way ticketing: search → trip → context → seats →
/// passengers/extras → quote → booking.
class BookingFlowController extends ChangeNotifier {
  BookingFlowController({
    required ClientApi api,
    required DraftStore draftStore,
    required SessionController session,
  })  : _api = api,
        _draftStore = draftStore,
        _session = session;

  final ClientApi _api;
  final DraftStore _draftStore;
  final SessionController _session;

  SearchQuery? _query;
  TripResult? _selectedTrip;
  TripDetail? _tripDetail;
  DraftContext? _context;
  SeatMap? _seatMap;
  final List<String> _selectedSeats = [];
  List<Passenger> _passengers = [];
  Quote? _quote;

  String _couponCode = '';
  bool _insurance = false;
  String? _insuranceDate;
  bool _excessLuggage = false;
  String _estimatedWeight = '';
  String _luggageDescription = '';
  bool _applyWallet = false;
  String _contactNumber = '';
  String _contactEmail = '';
  BookingCreateResult? _bookingResult;

  // ── Getters ───────────────────────────────────────────────────────────────
  SearchQuery? get query => _query;
  TripResult? get selectedTrip => _selectedTrip;
  TripDetail? get tripDetail => _tripDetail;
  DraftContext? get context => _context;
  String? get draftId => _context?.draftId;
  SeatMap? get seatMap => _seatMap;
  List<String> get selectedSeats => List.unmodifiable(_selectedSeats);
  List<Passenger> get passengers => List.unmodifiable(_passengers);
  Quote? get quote => _quote;
  String get couponCode => _couponCode;
  bool get insurance => _insurance;
  String? get insuranceDate => _insuranceDate;
  bool get excessLuggage => _excessLuggage;
  String get estimatedWeight => _estimatedWeight;
  String get luggageDescription => _luggageDescription;
  bool get applyWallet => _applyWallet;
  String get contactNumber => _contactNumber;
  String get contactEmail => _contactEmail;
  BookingCreateResult? get bookingResult => _bookingResult;

  int get maxSeats =>
      _query?.passengers ??
      _seatMap?.seatCountMax ??
      1;

  num get seatSubtotal =>
      (_seatMap?.segmentPrice ?? _selectedTrip?.segmentPrice ?? 0) *
      _selectedSeats.length;

  bool get hasRestorableDraft => _context != null;

  // ── Actions ───────────────────────────────────────────────────────────────

  void startSearch(SearchQuery query) {
    _query = query;
    _selectedTrip = null;
    _tripDetail = null;
    _context = null;
    _seatMap = null;
    _selectedSeats.clear();
    _passengers = [];
    _quote = null;
    _bookingResult = null;
    _couponCode = '';
    _insurance = false;
    _insuranceDate = null;
    _excessLuggage = false;
    _estimatedWeight = '';
    _luggageDescription = '';
    _applyWallet = false;
    _contactNumber = '';
    _contactEmail = '';
    _draftStore.clear();
    notifyListeners();
  }

  Future<TripDetail> selectTrip(TripResult trip) async {
    _selectedTrip = trip;
    _context = null;
    _seatMap = null;
    _selectedSeats.clear();
    _passengers = [];
    _quote = null;
    notifyListeners();

    final date = _query?.departureDate ?? trip.scheduleDate;
    final detail = await _api.tripDetail(
      trip.busId,
      scheduleId: trip.scheduleId,
      searchFrom: trip.from,
      searchTo: trip.to,
      travelDate: date,
    );
    _tripDetail = detail;
    notifyListeners();
    return detail;
  }

  /// Loads the trip detail (seat layout, points) without resetting the draft.
  Future<TripDetail?> ensureTripDetail() async {
    if (_tripDetail != null) return _tripDetail;
    final trip = _selectedTrip;
    if (trip == null) return null;
    final date = _query?.departureDate ?? trip.scheduleDate;
    _tripDetail = await _api.tripDetail(
      trip.busId,
      scheduleId: trip.scheduleId,
      searchFrom: trip.from,
      searchTo: trip.to,
      travelDate: date,
    );
    notifyListeners();
    return _tripDetail;
  }

  Future<DraftContext> createContext({
    required String pickupPoint,
    required String droppingPoint,
    String boardingLocation = '',
    String alightingLocation = '',
    String? travelDate,
    String? searchFrom,
    String? searchTo,
    num? droppingPointAmount,
  }) async {
    final trip = _selectedTrip;
    if (trip == null) {
      throw ApiException(message: 'No trip selected');
    }
    final body = <String, dynamic>{
      'bus_id': trip.busId,
      'route_id': trip.routeId,
      'schedule_id': trip.scheduleId,
      'travel_date': travelDate ?? _query?.departureDate ?? trip.scheduleDate,
      'search_from': searchFrom ?? trip.from,
      'search_to': searchTo ?? trip.to,
      'pickup_point': pickupPoint,
      'dropping_point': droppingPoint,
      'boarding_location': boardingLocation.trim(),
      'alighting_location': alightingLocation.trim(),
      'dropping_point_amount': droppingPointAmount ?? trip.segmentPrice,
    };
    final ctx = await _api.tripContext(body);
    _context = ctx.copyWith(
      pickupPoint: ctx.pickupPoint.isEmpty ? pickupPoint : null,
      droppingPoint: ctx.droppingPoint.isEmpty ? droppingPoint : null,
      boardingLocation:
          ctx.boardingLocation.isEmpty ? boardingLocation.trim() : null,
      alightingLocation:
          ctx.alightingLocation.isEmpty ? alightingLocation.trim() : null,
      droppingPointAmount: ctx.droppingPointAmount == 0
          ? (droppingPointAmount ?? trip.segmentPrice)
          : null,
    );
    _seatMap = null;
    _selectedSeats.clear();
    _passengers = [];
    _quote = null;
    await _persist();
    notifyListeners();
    return _context!;
  }

  Future<SeatMap> loadSeatMap() async {
    final ctx = _context;
    if (ctx == null) throw ApiException(message: 'No booking draft');
    final map = await _api.seatMap(ctx.draftId);
    _seatMap = map;
    final taken = map.takenLabels;
    _selectedSeats.removeWhere(taken.contains);
    notifyListeners();
    return map;
  }

  bool isSeatTaken(String label) =>
      _seatMap?.takenLabels.contains(label) ?? false;

  /// Toggles [label]; returns false when the seat cannot be selected (taken or
  /// over the passenger limit).
  bool toggleSeat(String label) {
    if (isSeatTaken(label)) return false;
    if (_selectedSeats.contains(label)) {
      _selectedSeats.remove(label);
      notifyListeners();
      return true;
    }
    if (_selectedSeats.length >= maxSeats) return false;
    _selectedSeats.add(label);
    notifyListeners();
    return true;
  }

  void setSelectedSeats(List<String> seats) {
    _selectedSeats
      ..clear()
      ..addAll(seats);
    notifyListeners();
  }

  Future<void> submitSeats() async {
    final ctx = _context;
    if (ctx == null) throw ApiException(message: 'No booking draft');
    if (_selectedSeats.isEmpty) {
      throw ApiException(message: 'Select at least one seat');
    }
    if (_selectedSeats.length > maxSeats) {
      throw ApiException(
        message: 'You can select at most $maxSeats seat(s)',
      );
    }
    final response = await _api.selectSeats(
      ctx.draftId,
      selectedSeats: _selectedSeats,
      totalAmount: seatSubtotal,
    );
    // Sync server-returned draft state when provided.
    final total = response['total_amount'];
    final seatMap = _seatMap;
    if (seatMap != null && total is num) {
      _seatMap = SeatMap(
        seats: seatMap.seats,
        booked: seatMap.booked,
        segmentPrice: seatMap.segmentPrice,
        seatCountMax: seatMap.seatCountMax,
      );
    }
    _syncPassengersToSeats();
    await _persist();
    notifyListeners();
  }

  void _syncPassengersToSeats() {
    final next = <Passenger>[];
    for (var i = 0; i < _selectedSeats.length; i++) {
      if (i < _passengers.length) {
        final p = _passengers[i];
        next.add(Passenger(
          seat: _selectedSeats[i],
          name: p.name,
          phone: p.phone,
          ageGroup: p.ageGroup,
          gender: p.gender,
          age: p.age,
          infantChild: p.infantChild,
          category: p.category,
        ));
      } else {
        next.add(Passenger(
          seat: _selectedSeats[i],
          name: '',
          phone: '',
        ));
      }
    }
    _passengers = next;
  }

  Map<String, dynamic> buildQuoteBody() {
    final body = <String, dynamic>{
      'passengers': _passengers.map((p) => p.toJson()).toList(),
      'Insurance': _insurance ? 1 : 0,
      if (_insurance && _insuranceDate != null && _insuranceDate!.isNotEmpty)
        'insuranceDate': _insuranceDate,
      'excess_luggage': _excessLuggage ? 1 : 0,
      if (_excessLuggage) ...{
        'estimated_weight': num.tryParse(_estimatedWeight.trim()) ?? 0,
        'excess_luggage_description': _luggageDescription.trim(),
      },
      if (_couponCode.trim().isNotEmpty) 'discount': _couponCode.trim(),
      if (_session.isLoggedIn) 'wallet_apply': _applyWallet,
    };
    return body;
  }

  Future<Quote> requestQuote({
    required List<Passenger> passengers,
    required String contactNumber,
    String contactEmail = '',
    String couponCode = '',
    bool insurance = false,
    String? insuranceDate,
    bool excessLuggage = false,
    String estimatedWeight = '',
    String luggageDescription = '',
    bool applyWallet = false,
  }) async {
    final ctx = _context;
    if (ctx == null) throw ApiException(message: 'No booking draft');
    _passengers = _syncSeats(passengers);
    _contactNumber = contactNumber.trim();
    _contactEmail = contactEmail.trim();
    _couponCode = couponCode.trim();
    _insurance = insurance;
    _insuranceDate = insuranceDate;
    _excessLuggage = excessLuggage;
    _estimatedWeight = estimatedWeight.trim();
    _luggageDescription = luggageDescription.trim();
    _applyWallet = applyWallet;

    final quote = await _api.tripQuote(ctx.draftId, buildQuoteBody());
    _quote = quote;
    await _persist();
    notifyListeners();
    return quote;
  }

  List<Passenger> _syncSeats(List<Passenger> passengers) {
    final out = <Passenger>[];
    for (var i = 0; i < passengers.length; i++) {
      final p = passengers[i];
      out.add(Passenger(
        seat: i < _selectedSeats.length ? _selectedSeats[i] : p.seat,
        name: p.name,
        phone: p.phone,
        ageGroup: p.ageGroup,
        gender: p.gender,
        age: p.age,
        infantChild: p.infantChild,
        category: p.category,
      ));
    }
    return out;
  }

  Future<BookingCreateResult> createBooking({
    required String paymentMethod,
    String? paymentContact,
    bool resaveTicket = false,
  }) async {
    final ctx = _context;
    if (ctx == null) throw ApiException(message: 'No booking draft');
    if (_quote == null) throw ApiException(message: 'Get a quote before paying');
    if (_contactNumber.isEmpty) {
      throw ApiException(message: 'Contact number is required');
    }
    final body = <String, dynamic>{
      'draft_id': ctx.draftId,
      'contactNumber': _contactNumber,
      'contactEmail': _contactEmail.isEmpty ? null : _contactEmail,
      'payment_method': paymentMethod,
      if (paymentContact != null && paymentContact.isNotEmpty)
        'payment_contact': paymentContact,
      'resave_ticket': resaveTicket ? 1 : 0,
    }..removeWhere((_, v) => v == null);

    final result = await _api.createBooking(body);
    _bookingResult = result;
    await _draftStore.clear();
    notifyListeners();
    return result;
  }

  // ── Persistence ───────────────────────────────────────────────────────────

  Future<void> _persist() async {
    final trip = _selectedTrip;
    final ctx = _context;
    if (trip == null || ctx == null) return;
    await _draftStore.save({
      'query': _query == null
          ? null
          : {
              'from': _query!.from.toJson(),
              'to': _query!.to.toJson(),
              'departure_date': _query!.departureDate,
              'bus_class': _query!.busClass,
              'passengers': _query!.passengers,
            },
      'trip': trip.toJson(),
      'context': ctx.toJson(),
      'selected_seats': _selectedSeats,
      'passengers': _passengers.map((p) => p.toJson()).toList(),
      'coupon_code': _couponCode,
      'insurance': _insurance,
      'insurance_date': _insuranceDate,
      'excess_luggage': _excessLuggage,
      'estimated_weight': _estimatedWeight,
      'luggage_description': _luggageDescription,
      'apply_wallet': _applyWallet,
      'contact_number': _contactNumber,
      'contact_email': _contactEmail,
      'quote': _quote?.toJson(),
    });
  }

  /// Restores an in-progress draft saved by [DraftStore]. Returns true when a
  /// draft was found and loaded.
  Future<bool> restoreFromDraft() async {
    final raw = await _draftStore.load();
    if (raw == null) return false;
    try {
      final tripRaw = raw['trip'];
      final ctxRaw = raw['context'];
      if (tripRaw is! Map || ctxRaw is! Map) return false;
      final trip = TripResult.fromJson(Map<String, dynamic>.from(tripRaw));
      final ctx = DraftContext.fromJson(Map<String, dynamic>.from(ctxRaw));
      if (ctx.draftId.isEmpty) return false;

      final queryRaw = raw['query'];
      if (queryRaw is Map) {
        _query = SearchQuery.fromJson(Map<String, dynamic>.from(queryRaw));
      } else {
        _query = SearchQuery(
          from: City(id: 0, name: trip.from),
          to: City(id: 0, name: trip.to),
          departureDate: ctx.travelDate,
          passengers: (raw['selected_seats'] is List &&
                  (raw['selected_seats'] as List).isNotEmpty)
              ? (raw['selected_seats'] as List).length
              : 1,
        );
      }
      _selectedTrip = trip;
      _context = ctx;
      _selectedSeats
        ..clear()
        ..addAll(asStringListSafe(raw['selected_seats']));
      _passengers =
          asMapListSafe(raw['passengers']).map(Passenger.fromJson).toList();
      _couponCode = raw['coupon_code']?.toString() ?? '';
      _insurance = raw['insurance'] == true;
      _insuranceDate = raw['insurance_date']?.toString();
      _excessLuggage = raw['excess_luggage'] == true;
      _estimatedWeight = raw['estimated_weight']?.toString() ?? '';
      _luggageDescription = raw['luggage_description']?.toString() ?? '';
      _applyWallet = raw['apply_wallet'] == true;
      _contactNumber = raw['contact_number']?.toString() ?? '';
      _contactEmail = raw['contact_email']?.toString() ?? '';
      final quoteRaw = raw['quote'];
      if (quoteRaw is Map) {
        _quote = Quote.fromJson(Map<String, dynamic>.from(quoteRaw));
      }
      _seatMap = null;
      _tripDetail = null;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void reset() {
    _query = null;
    _selectedTrip = null;
    _tripDetail = null;
    _context = null;
    _seatMap = null;
    _selectedSeats.clear();
    _passengers = [];
    _quote = null;
    _bookingResult = null;
    _couponCode = '';
    _insurance = false;
    _insuranceDate = null;
    _excessLuggage = false;
    _estimatedWeight = '';
    _luggageDescription = '';
    _applyWallet = false;
    _contactNumber = '';
    _contactEmail = '';
    _draftStore.clear();
    notifyListeners();
  }
}

List<String> asStringListSafe(dynamic raw) {
  if (raw is! List) return const [];
  return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
}

List<Map<String, dynamic>> asMapListSafe(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
}
