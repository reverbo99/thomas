# HISGC Tickets — Flutter client app

Combined **guest + customer** Android app for HISGC:

- One-way bus ticketing: search → results → boarding/alighting → seat map →
  passengers & extras (insurance, excess luggage, coupon, wallet) → server
  quote → payment → ticket.
- Round trip: outbound + return legs combined into one checkout and payment.
- Guest "Find my ticket" lookup by phone (instant) or email (6-digit OTP).
- Post-booking actions: cancel, refund request, rebook, transfer,
  pay resaved ticket, cancel resaved ticket.
- Customer account: login, register, profile, change password, wallet, EN/SW.
- Special Hire (ported from `mobile/bushire_customer`): public browse, customer
  booking/payment/tracking/trips.

## API base URL

The server is the source of truth for prices, fees and statuses. All amounts
rendered in the UI come from server responses (`/quote`, `/bookings`).

```bash
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
flutter build apk --release --dart-define=API_BASE_URL=https://ticket.hisgc.net
```

Default base URL is `https://ticket.hisgc.net`.

### Backend prerequisite (Phase 0)

Bus ticketing and account calls target the JSON API described in
[`docs/AI_BUILD_CLIENT_ANDROID_APP.md`](../../docs/AI_BUILD_CLIENT_ANDROID_APP.md)
and [`docs/BUS_TICKETING_CLIENT_API.md`](../../docs/BUS_TICKETING_CLIENT_API.md):

`/api/client/settings`, `/cities`, `/routes/popular`, `/search`,
`/trips/{bus_id}`, `/trip/context`, `/trip/{draft_id}/seats`,
`/trip/{draft_id}/quote`, `/bookings`, `/bookings/{id}`,
`/bookings/{id}/status`, `/bookings/{id}/retry-payment`,
`/bookings/{id}/ticket.pdf`, `/bookings/{id}/cancel`,
`/bookings/{id}/refund-request`, `/bookings/{id}/rebook`,
`/bookings/{id}/transfer/options`, `/bookings/{id}/transfer`,
`/bookings/{id}/pay-resaved`, `/bookings/{id}/cancel-resaved`,
`/guest/session`, `/guest/lookup/request|verify|resend`, `/register`,
`/login`, `/logout`, `/profile`, `/profile/password`, `/wallet`,
`/round-trips/quote`, `/round-trips/bookings`, `/round-trips/{b1}/{b2}/status`.

Special Hire uses the existing `/api/special-hire/public/*` (guest browsing)
and `/api/special-hire/customer/*` (signed-in customers) endpoints.

## Release signing

Create `android/key.properties` (git-ignored) with:

```properties
storePassword=...
keyPassword=...
keyAlias=...
storeFile=/absolute/path/to/upload-keystore.jks
```

Never commit the keystore or `key.properties`. Without `key.properties` the
release build falls back to debug signing so it can be installed for testing.

## Tests

```bash
flutter analyze
flutter test
```

Tests cover the API envelope/error/401 handling, model parsing (ticketing +
Special Hire), the one-way booking flow payloads and draft recovery, payment
status polling, seat widget behaviour and status badge mapping.

## Package

- Application ID: `com.hisgc.client`
- App label: `HISGC Tickets`
- Min SDK: 23
