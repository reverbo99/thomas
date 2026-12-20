/// Bus ticketing + client account JSON endpoints (`/api/client`).
abstract final class ClientEndpoints {
  static const String prefix = '/api/client';

  static const settings = '$prefix/settings';
  static const cities = '$prefix/cities';
  static const popularRoutes = '$prefix/routes/popular';

  static const search = '$prefix/search';
  static String trip(int busId) => '$prefix/trips/$busId';
  static const tripContext = '$prefix/trip/context';
  static String tripSeats(String draftId) => '$prefix/trip/$draftId/seats';
  static String tripQuote(String draftId) => '$prefix/trip/$draftId/quote';

  static const bookings = '$prefix/bookings';
  static String booking(int id) => '$prefix/bookings/$id';
  static String bookingStatus(int id) => '$prefix/bookings/$id/status';
  static String retryPayment(int id) => '$prefix/bookings/$id/retry-payment';
  static String ticketPdf(int id) => '$prefix/bookings/$id/ticket.pdf';
  static String cancelBooking(int id) => '$prefix/bookings/$id/cancel';
  static String refundRequest(int id) => '$prefix/bookings/$id/refund-request';
  static String rebook(int id) => '$prefix/bookings/$id/rebook';
  static String transferOptions(int id) =>
      '$prefix/bookings/$id/transfer/options';
  static String transfer(int id) => '$prefix/bookings/$id/transfer';
  static String payResaved(int id) => '$prefix/bookings/$id/pay-resaved';
  static String cancelResaved(int id) => '$prefix/bookings/$id/cancel-resaved';

  static const guestSession = '$prefix/guest/session';
  static const lookupRequest = '$prefix/guest/lookup/request';
  static const lookupVerify = '$prefix/guest/lookup/verify';
  static const lookupResend = '$prefix/guest/lookup/resend';

  // Account auth lives on the existing `/api/auth/*` API (already deployed).
  static const register = '/api/auth/register';
  static const login = '/api/auth/login';
  static const logout = '/api/auth/logout';
  static const authUser = '/api/auth/user';
  static const profile = '$prefix/profile';
  static const profilePassword = '$prefix/profile/password';
  static const wallet = '$prefix/wallet';

  static const roundTripQuote = '$prefix/round-trips/quote';
  static const roundTripBookings = '$prefix/round-trips/bookings';
  static String roundTripStatus(int b1, int b2) =>
      '$prefix/round-trips/$b1/$b2/status';
}

/// Existing Special Hire JSON endpoints.
abstract final class SpecialHireEndpoints {
  static const String customerPrefix = '/api/special-hire/customer';
  static const String publicPrefix = '/api/special-hire/public';

  // ── Customer (Bearer) ─────────────────────────────────────────────────────
  static const login = '$customerPrefix/login';
  static const register = '$customerPrefix/register';
  static const logout = '$customerPrefix/logout';
  static const profile = '$customerPrefix/profile';

  static const coasters = '$customerPrefix/coasters';
  static String coaster(int id) => '$customerPrefix/coasters/$id';
  static const calculatePrice = '$customerPrefix/calculate-price';

  static const bookings = '$customerPrefix/bookings';
  static const preparePayment = '$customerPrefix/bookings/prepare-payment';
  static String syncIntentPayment(int intentId) =>
      '$customerPrefix/bookings/payment-intents/$intentId/sync';
  static String booking(int id) => '$customerPrefix/bookings/$id';
  static String cancelBooking(int id) => '$customerPrefix/bookings/$id/cancel';
  static String trackBooking(int id) => '$customerPrefix/bookings/$id/track';
  static String payDeposit(int id) => '$customerPrefix/bookings/$id/pay-deposit';
  static String payBalance(int id) => '$customerPrefix/bookings/$id/pay-balance';
  static String passengers(int id) => '$customerPrefix/bookings/$id/passengers';
  static String syncPayment(int id) =>
      '$customerPrefix/bookings/$id/sync-payment';
  static String reorderBooking(int id) =>
      '$customerPrefix/bookings/$id/reorder';
  static String transferBooking(int id) =>
      '$customerPrefix/bookings/$id/transfer';
  static String refundRequest(int id) =>
      '$customerPrefix/bookings/$id/refund-request';
  static String receiptPdf(int id) => '$customerPrefix/bookings/$id/receipt.pdf';
  static String receipt(int id) => '$customerPrefix/bookings/$id/receipt';

  // ── Public (no auth) ──────────────────────────────────────────────────────
  static const publicCoasters = '$publicPrefix/coasters';
  static String publicCoaster(int id) => '$publicPrefix/coasters/$id';
  static const publicEstimatePrice = '$publicPrefix/estimate-price';
}
