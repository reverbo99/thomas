import '../api/api_client.dart';
import '../api/api_endpoints.dart';
import '../api/api_exception.dart';
import '../models/booking_requests.dart';
import '../models/coaster_model.dart';
import '../models/price_quote.dart';

/// Coaster browse (+ optional price calculator) against Special Hire API.
///
/// Guests use the public endpoints (`/api/special-hire/public/*`); signed-in
/// customers use `/api/special-hire/customer/*`.
class CoasterRepository {
  CoasterRepository({
    required ApiClient apiClient,
    bool Function()? isLoggedIn,
  })  : _api = apiClient,
        _isLoggedIn = isLoggedIn ?? (() => false);

  final ApiClient _api;
  final bool Function() _isLoggedIn;

  /// GET `/coasters` — optional availability check.
  Future<List<CoasterModel>> getCoasters({
    String? date,
    String? time,
  }) async {
    final loggedIn = _isLoggedIn();
    final query = <String, String>{};
    if (loggedIn) {
      final d = date;
      final t = time;
      if (d != null && d.isNotEmpty) query['date'] = d;
      if (t != null && t.isNotEmpty) query['time'] = t;
    }

    final data = await _api.get(
      loggedIn ? SpecialHireEndpoints.coasters : SpecialHireEndpoints.publicCoasters,
      query: query.isEmpty ? null : query,
      auth: loggedIn,
    );

    if (data is! List) {
      throw ApiException(message: 'Unexpected coasters response');
    }

    return data
        .whereType<Map>()
        .map((e) => CoasterModel.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  /// Alias used by existing UI screens.
  Future<List<CoasterModel>> listCoasters({
    String? date,
    String? time,
  }) =>
      getCoasters(date: date, time: time);

  /// GET `/coasters/{id}`
  Future<CoasterModel> getCoaster(int id) async {
    final loggedIn = _isLoggedIn();
    final data = await _api.get(
      loggedIn
          ? SpecialHireEndpoints.coaster(id)
          : SpecialHireEndpoints.publicCoaster(id),
      auth: loggedIn,
    );
    if (data is! Map) {
      throw ApiException(message: 'Unexpected coaster response');
    }
    return CoasterModel.fromJson(Map<String, dynamic>.from(data));
  }

  /// POST `/calculate-price` (customer) or `/estimate-price` (public).
  Future<PriceQuote> calculatePrice({
    required int coasterId,
    required String hireDate,
    required String hireTime,
    double? pickupLatitude,
    double? pickupLongitude,
    double? dropoffLatitude,
    double? dropoffLongitude,
    num? distanceKm,
    num? routedDistanceKm,
    String? distanceMode,
    String? returnDate,
    String? returnTime,
  }) async {
    final request = CalculatePriceRequest(
      coasterId: coasterId,
      hireDate: hireDate,
      hireTime: hireTime,
      pickupLatitude: pickupLatitude,
      pickupLongitude: pickupLongitude,
      dropoffLatitude: dropoffLatitude,
      dropoffLongitude: dropoffLongitude,
      distanceKm: distanceKm,
      routedDistanceKm: routedDistanceKm,
      distanceMode: distanceMode,
      returnDate: returnDate,
      returnTime: returnTime,
    );

    if (!request.hasCoordinates && distanceKm == null) {
      throw ApiException(
        message: 'Provide coordinates or distance_km for price calculation',
      );
    }

    final loggedIn = _isLoggedIn();
    final data = await _api.post(
      loggedIn
          ? SpecialHireEndpoints.calculatePrice
          : SpecialHireEndpoints.publicEstimatePrice,
      body: request.toJson(),
      auth: loggedIn,
    );
    if (data is! Map) {
      throw ApiException(message: 'Unexpected price response');
    }
    return PriceQuote.fromJson(Map<String, dynamic>.from(data));
  }
}
