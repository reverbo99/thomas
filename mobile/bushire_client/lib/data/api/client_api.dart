import 'dart:typed_data';

import '../models/auth_response.dart';
import '../models/booking.dart';
import '../models/city.dart';
import '../models/client_settings.dart';
import '../models/draft_context.dart';
import '../models/json_utils.dart';
import '../models/quote.dart';
import '../models/search_query.dart';
import '../models/seat_map.dart';
import '../models/trip_detail.dart';
import '../models/trip_result.dart';
import '../models/user_model.dart';
import 'api_client.dart';
import 'api_endpoints.dart';
import 'api_exception.dart';

/// Typed client for the Phase 0 `/api/client/*` contract.
class ClientApi {
  ClientApi(this._api);

  final ApiClient _api;

  ApiClient get raw => _api;

  // ── Reference ─────────────────────────────────────────────────────────────

  Future<ClientSettings> settings() async {
    final data = await _api.get(ClientEndpoints.settings, auth: false);
    return ClientSettings.fromJson(asMap(data));
  }

  Future<List<City>> cities({String? q}) async {
    final data = await _api.get(
      ClientEndpoints.cities,
      query: (q != null && q.trim().isNotEmpty) ? {'q': q.trim()} : null,
      auth: false,
    );
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((e) => City.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<List<PopularRoute>> popularRoutes() async {
    final data = await _api.get(ClientEndpoints.popularRoutes, auth: false);
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((e) => PopularRoute.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  // ── Search & trip ─────────────────────────────────────────────────────────

  Future<SearchResponse> search(SearchQuery query) async {
    final data = await _api.post(
      ClientEndpoints.search,
      body: query.toJson(),
      auth: false,
    );
    return SearchResponse.fromJson(asMap(data));
  }

  Future<TripDetail> tripDetail(
    int busId, {
    required int scheduleId,
    required String searchFrom,
    required String searchTo,
    required String travelDate,
  }) async {
    final data = await _api.get(
      ClientEndpoints.trip(busId),
      query: {
        'schedule_id': '$scheduleId',
        'search_from': searchFrom,
        'search_to': searchTo,
        'travel_date': travelDate,
      },
      auth: false,
    );
    return TripDetail.fromJson(asMap(data));
  }

  Future<DraftContext> tripContext(Map<String, dynamic> body) async {
    final data = await _api.post(ClientEndpoints.tripContext, body: body);
    return DraftContext.fromJson(asMap(data));
  }

  Future<SeatMap> seatMap(String draftId) async {
    final data = await _api.get(ClientEndpoints.tripSeats(draftId));
    return SeatMap.fromJson(asMap(data));
  }

  /// Updates the draft's selected seats; returns the raw response data.
  Future<Map<String, dynamic>> selectSeats(
    String draftId, {
    required List<String> selectedSeats,
    required num totalAmount,
  }) async {
    final data = await _api.post(
      ClientEndpoints.tripSeats(draftId),
      body: {
        'selected_seats': selectedSeats,
        'total_amount': totalAmount,
      },
    );
    return asMap(data);
  }

  Future<Quote> tripQuote(String draftId, Map<String, dynamic> body) async {
    final data = await _api.post(
      ClientEndpoints.tripQuote(draftId),
      body: body,
    );
    return Quote.fromJson(asMap(data));
  }

  // ── Booking & payment ─────────────────────────────────────────────────────

  Future<BookingCreateResult> createBooking(Map<String, dynamic> body) async {
    final data = await _api.post(ClientEndpoints.bookings, body: body);
    return BookingCreateResult.fromJson(asMap(data));
  }

  Future<BookingStatus> bookingStatus(int id) async {
    final data = await _api.get(ClientEndpoints.bookingStatus(id));
    return BookingStatus.fromJson(asMap(data));
  }

  Future<PaymentInit> retryPayment(int id, Map<String, dynamic> body) async {
    final data = await _api.post(
      ClientEndpoints.retryPayment(id),
      body: body,
    );
    final map = asMap(data);
    if (map.containsKey('payment') && map['payment'] is Map) {
      return PaymentInit.fromJson(map['payment']);
    }
    return PaymentInit.fromJson(map);
  }

  Future<Uint8List> ticketPdf(int id) {
    return _api.getBytes(ClientEndpoints.ticketPdf(id));
  }

  Future<Booking> booking(int id) async {
    final data = await _api.get(ClientEndpoints.booking(id));
    return Booking.fromJson(asMap(data));
  }

  Future<BookingListResult> bookings({
    String? status,
    String? period,
    int page = 1,
  }) async {
    final query = <String, String>{'page': '$page'};
    if (status != null && status.isNotEmpty) query['status'] = status;
    if (period != null && period.isNotEmpty) query['period'] = period;
    final data = await _api.get(ClientEndpoints.bookings, query: query);
    return BookingListResult.fromJson(asMap(data));
  }

  // ── Guest session & lookup ────────────────────────────────────────────────

  Future<String?> guestSession() async {
    final data = await _api.post(ClientEndpoints.guestSession, auth: false);
    final map = asMap(data);
    return asStringOrNull(map['guest_token'] ?? map['token']);
  }

  Future<LookupResult> lookupRequest(String data) async {
    final result = await _api.post(
      ClientEndpoints.lookupRequest,
      body: {'data': data.trim()},
      auth: false,
    );
    return LookupResult.fromJson(asMap(result));
  }

  Future<LookupResult> lookupVerify({
    required String email,
    required String code,
  }) async {
    final result = await _api.post(
      ClientEndpoints.lookupVerify,
      body: {'email': email.trim(), 'code': code.trim()},
      auth: false,
    );
    return LookupResult.fromJson(asMap(result));
  }

  Future<void> lookupResend(String email) async {
    await _api.post(
      ClientEndpoints.lookupResend,
      body: {'email': email.trim()},
      auth: false,
    );
  }

  // ── Post-booking actions ──────────────────────────────────────────────────

  Future<CancelResult> cancelBooking(int id) async {
    final data = await _api.post(ClientEndpoints.cancelBooking(id), body: {});
    return CancelResult.fromJson(asMap(data));
  }

  Future<RefundResult> refundRequest(
    int id,
    Map<String, dynamic> body,
  ) async {
    final data = await _api.post(
      ClientEndpoints.refundRequest(id),
      body: body,
    );
    return RefundResult.fromJson(asMap(data));
  }

  Future<Booking> rebook(int id, Map<String, dynamic> body) async {
    final data = await _api.post(ClientEndpoints.rebook(id), body: body);
    return Booking.fromJson(asMap(data));
  }

  Future<TransferOptions> transferOptions(int id, {String? searchDate}) async {
    final data = await _api.get(
      ClientEndpoints.transferOptions(id),
      query: (searchDate != null && searchDate.isNotEmpty)
          ? {'search_date': searchDate}
          : null,
    );
    return TransferOptions.fromJson(asMap(data));
  }

  Future<Booking> transfer(int id, Map<String, dynamic> body) async {
    final data = await _api.post(ClientEndpoints.transfer(id), body: body);
    return Booking.fromJson(asMap(data));
  }

  Future<PaymentInit> payResaved(
    int id,
    Map<String, dynamic> body,
  ) async {
    final data = await _api.post(
      ClientEndpoints.payResaved(id),
      body: body,
    );
    final map = asMap(data);
    if (map.containsKey('payment') && map['payment'] is Map) {
      return PaymentInit.fromJson(map['payment']);
    }
    return PaymentInit.fromJson(map);
  }

  Future<void> cancelResaved(int id) async {
    await _api.post(ClientEndpoints.cancelResaved(id), body: {});
  }

  // ── Account ───────────────────────────────────────────────────────────────

  Future<AuthResponse> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String passwordConfirmation,
  }) async {
    final data = await _api.post(
      ClientEndpoints.register,
      body: {
        'name': name.trim(),
        'email': email.trim(),
        'phone': phone.trim(),
        'contact': phone.trim(),
        'role': 'customer',
        'password': password,
        'password_confirmation': passwordConfirmation,
      },
      auth: false,
    );
    if (data is! Map) {
      throw ApiException(message: 'Unexpected register response');
    }
    return AuthResponse.fromJson(asMap(data));
  }

  Future<AuthResponse> login({
    required String email,
    required String password,
  }) async {
    final data = await _api.post(
      ClientEndpoints.login,
      body: {'email': email.trim(), 'password': password},
      auth: false,
    );
    if (data is! Map) {
      throw ApiException(message: 'Unexpected login response');
    }
    return AuthResponse.fromJson(asMap(data));
  }

  Future<void> logout() async {
    await _api.post(ClientEndpoints.logout);
  }

  Future<UserModel> profile() async {
    final data = await _api.get(ClientEndpoints.authUser);
    final map = asMap(data);
    final userMap = map['user'] is Map ? asMap(map['user']) : map;
    return UserModel.fromJson(userMap);
  }

  Future<UserModel> updateProfile(Map<String, dynamic> body) async {
    final data = await _api.put(ClientEndpoints.profile, body: body);
    final map = asMap(data);
    final userMap = map['user'] is Map ? asMap(map['user']) : map;
    return UserModel.fromJson(userMap);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String password,
    required String passwordConfirmation,
  }) async {
    await _api.post(
      ClientEndpoints.profilePassword,
      body: {
        'current_password': currentPassword,
        'password': password,
        'password_confirmation': passwordConfirmation,
      },
    );
  }

  Future<Wallet> wallet() async {
    final data = await _api.get(ClientEndpoints.wallet);
    return Wallet.fromJson(asMap(data));
  }

  // ── Round trip ────────────────────────────────────────────────────────────

  Future<RoundTripQuote> roundTripQuote({
    required String outboundDraftId,
    required String returnDraftId,
  }) async {
    final data = await _api.post(
      ClientEndpoints.roundTripQuote,
      body: {
        'outbound_draft_id': outboundDraftId,
        'return_draft_id': returnDraftId,
      },
      auth: false,
    );
    return RoundTripQuote.fromJson(asMap(data));
  }

  Future<RoundTripBookingResult> roundTripBookings(
    Map<String, dynamic> body,
  ) async {
    final data = await _api.post(
      ClientEndpoints.roundTripBookings,
      body: body,
    );
    return RoundTripBookingResult.fromJson(asMap(data));
  }

  Future<RoundTripStatus> roundTripStatus(int b1, int b2) async {
    final data = await _api.get(ClientEndpoints.roundTripStatus(b1, b2));
    return RoundTripStatus.fromJson(asMap(data));
  }
}
