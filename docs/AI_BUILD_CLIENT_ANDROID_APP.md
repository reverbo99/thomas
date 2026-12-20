# AI Build Playbook — Client Android App (Guest + Customer in ONE APK)

> Audience: an AI coding agent (or developer following an AI) that must build **one Flutter Android app** for the HISGC / HIGHLINK bus platform where:
> - **Guest users (no account)** can search buses, book seats, pay, and manage a ticket via phone/email lookup.
> - **Customer users (with account)** get everything a guest gets **plus** saved profile, My Tickets, wallet, round-trip history, and Special Hire.
> - The same APK serves both; login is optional and can happen at any time.
>
> Read alongside: [CLIENT_APPS_GUIDE.md](CLIENT_APPS_GUIDE.md) (domain rules), [BUS_TICKETING_CLIENT_API.md](BUS_TICKETING_CLIENT_API.md) (existing web routes + proposed API), [SPECIAL_HIRE_APP_API.md](SPECIAL_HIRE_APP_API.md) (existing Special Hire JSON API).
>
> **Status of endpoints:** Special Hire (`/api/special-hire/*`) and generic auth (`/api/auth/*`) **already exist**. Bus-ticketing JSON endpoints (`/api/client/*` in Phase 0 below) are **not implemented yet** — Phase 0 must be built in this Laravel repo before the app can ship ticketing features. Everything else in this playbook is implementation-ready.

---

## 0. Product definition (what "done" looks like)

One APK, package `com.hisgc.client` (rename if product decides), app name **HISGC Tickets** (or HIGHLINK). Bottom navigation with 4 tabs:

| Tab | Guest sees | Signed-in customer sees |
|---|---|---|
| **Home** | Search box (from city, to city, date, passengers, bus class), popular routes, quick action "Find my ticket" | Same + greeting, wallet balance chip, "next trip" card |
| **Trips** | "Find my ticket" lookup (phone or email+OTP) and tickets viewed in this session | My Tickets list (upcoming/past), ticket detail & actions |
| **Special Hire** | Public coasters browse + price estimate | Full Special Hire booking, trips, tracking, receipts |
| **Account** | Login / Register buttons, language, about | Profile, wallet, change password, logout |

Core capabilities (all must work in the APK):

1. Guest one-way booking: search → boarding/alighting → seats → passengers & extras (coupon, insurance, excess luggage) → payment → ticket.
2. Customer one-way booking: same flow, wallet available, `cash` and `resave` allowed, booking auto-linked to account (`user_id`), and **guest bookings with the same email/phone are auto-claimed** when the customer opens My Tickets.
3. Guest ticket lookup: phone → list; email → 6-digit OTP → list.
4. Post-booking actions (guest via lookup token, customer via bearer): cancel, refund request, rebook, transfer, pay resaved ticket.
5. Round trip (two legs, one payment).
6. Special Hire: port/reuse the working `mobile/bushire_customer` app as a feature module (public + authenticated).
7. Profile, wallet (customer), logout, token persistence, locale `en`/`sw`, TZS formatting.
8. Release APK builds with `flutter build apk --release --dart-define=API_BASE_URL=https://ticket.hisgc.net`.

Non-goals: driver app, admin/operator/vender pages, parcel booking, POS printing, iOS (keep code portable but only Android APK is required).

---

## 1. Ground rules for the AI (must / must not)

**Must**
- Treat the Laravel backend as the single source of truth for price, availability, fees, discounts and statuses. Always render the server's `quote`/`booking` numbers; never compute a payable total on the client.
- Re-validate seats at quote and again at booking creation; surface `422` field errors next to inputs.
- Use the response envelope parser (existing `ApiClient` pattern in `mobile/bushire_customer/lib/data/api/api_client.dart`): unwrap `data`; throw `ApiException` with `message` + `errors` on non-2xx or `success:false`.
- Keep the current API base URL pattern: `String.fromEnvironment('API_BASE_URL', defaultValue: 'https://ticket.hisgc.net')`.
- Store the Sanctum bearer token and guest lookup/draft tokens in `flutter_secure_storage`.
- Send timestamps/dates as `YYYY-MM-DD` and times as `HH:MM` (backend uses `Africa/Nairobi`).
- Normalize phone numbers before sending: strip spaces; accept `07XXXXXXXX`, `0XXXXXXXXX`, `+255XXXXXXXXX`, `255XXXXXXXXX`; always send to the server as the user typed or canonical `+255…` — the server normalizes again.
- Fail gracefully offline: show retry buttons; keep booking drafts locally (`shared_preferences` or provider state persisted as JSON) so a network drop does not lose the form.
- Write unit tests for models/parsers and widget tests for the seat map and payment polling state machine (see §11).

**Must not**
- Do not call gateway callback routes (`/clickpesa/callback`, `/airtel/webhook`, `/dpo/callback`, etc.) from the app.
- Do not call any `/admin/*`, `/bus-company/*`, `/vender/*`, `/customer/*` web (CSRF/session) routes from the app.
- Do not use `/api/auth/register` with operator roles; the app only registers `role=customer` via `POST /api/special-hire/customer/register`.
- Do not trust `total_amount` from the user; the server recomputes and rejects mismatches where implemented.
- Do not hard-code credentials, API keys, or keystore passwords in the repo (use `key.properties` ignored by git / env defines).

---

## 2. Environment & prerequisites

| Tool | Version / note |
|---|---|
| Flutter | Dart SDK `^3.12.2` (matches `mobile/bushire_customer`) |
| Packages (copy from `mobile/bushire_customer/pubspec.yaml`) | `http ^1.6.0`, `flutter_secure_storage ^10.3.1`, `flutter_map ^8.3.1`, `latlong2 ^0.10.1`, `geolocator ^14.0.2`, `intl ^0.20.2`, `google_fonts ^8.2.0`, `path_provider ^2.1.5`, `open_filex ^4.7.0`; add `shared_preferences` (draft persistence), `provider` or `flutter_riverpod` (pick one; recommend `provider` for smallest diff) |
| Backend repo | this Laravel repo (`routes/api.php`, `app/Http/Controllers/Api/*`, `app/Services/*`) |
| Base URL | production `https://ticket.hisgc.net`; local emulator `http://10.0.2.2/thomas/public` (WAMP) |
| Test flags | backend `settings.test_mode` auto-approves payments (use on staging) |

Existing reference app: `mobile/bushire_customer/` — reuse its `ApiClient`, `TokenStore`, theme, widgets, geo services and all Special Hire feature pages. New app location: **`mobile/bushire_client/`** (new Flutter project) to avoid breaking the existing Special Hire app.

---

## 3. Phase 0 — Backend JSON API to implement first (in this repo)

All endpoints return `{ "success": true, "data": ... }` on success; `422 { "success": false, "message": "...", "errors": { field: [ "..."] } }`; `401` unauth; `404`; `409/422` business rule failures with `message`. Implement in `app/Http/Controllers/Api/ClientTicketingController.php` (+ `ClientAuthController.php` if extending auth), register in `routes/api.php`. Reuse existing services/controllers — **do not re-implement pricing rules**:
`RouteSearchService`, `RouteDistanceService`, `FareFormulaService`, `DiscountService`, `ExcessLuggageService`, `BookingSettlementService`, `BookingTransferService`, `RebookController` logic, `CancelController` & `RefundController` logic, `ClickPesaController`, `TigosecureController`, `PDOController`, `AirtelPaymentController`, `ResaveController`, `helpers.php` (`booking_payment_amounts`, `booking_insurance_eligible`, `calculate_booking_bima_amount`, phone normalizers).

### 3.1 Auth model for the app

- Customer: `Authorization: Bearer <sanctum token>` from `POST /api/special-hire/customer/login` or `/api/client/register` (register `role=customer`, email verification optional for API — match web rule if `enforce_customer_email_verification` is on: return `verification_required` and add `POST /api/client/auth/verify-email`; if you skip email verification for API, document it).
- Guest: no login. Server issues a random `guest_token` (UUID) returned from `POST /api/client/guest/session`; store it in `guest_drafts` table or signed token. Guest endpoints accept header `X-Guest-Token: <token>`. Lookup token (`X-Guest-Lookup`) is returned after successful phone lookup or email OTP and authorises only the matched booking IDs (`guest_lookup_token -> booking ids`, e.g. `guest_tokens` table with `token, type(session|lookup), booking_ids json, expires_at`).

### 3.2 Endpoint contract (implement exactly)

#### Reference
| Method | Path | Auth | Response `data` |
|---|---|---|---|
| GET | `/api/client/settings` | none | `{currency:"TZS", locales:["en","sw"], service_percentage, service_adding, excess_luggage_fee_per_kg, insurance:{eligible_above_km:99, not_today:true, /*rate keys*/}, payment_methods:{guest:["clickpesa","mixx","dpo","airtel","resave_guest?"], customer:["clickpesa","mixx","dpo","airtel","wallet","cash","resave"]}, test_mode:false, clickpesa:{min:908,max:3000000}}` |
| GET | `/api/client/cities` | none | `[{id, name}]` (optional `?q=` filter) |
| GET | `/api/client/routes/popular` | none | `[{from_city:{id,name}, to_city:{id,name}, price_from}]` |

#### Search & trip
| Method | Path | Auth | Request | Response `data` |
|---|---|---|---|---|
| POST | `/api/client/search` | none | `{departure_city, arrival_city, departure_date, bus_class?, passengers?}` | `{search:{departure_city,arrival_city,departure_date,passengers}, results:[{schedule_id, bus_id, route_id, company_name, bus_features, bus_type, from, to, via:[names], schedule_date, start, end, segment_price, remain_seats, total_seats, matched_via_intermediate, boarding_points:[{point,amount}], dropping_points:[{point,amount}]}]}` — logic identical to `BookingController::by_route_search` |
| GET | `/api/client/trips/{bus_id}` | none | `?schedule_id=&search_from=&search_to=&travel_date=` | `{bus_id, route_id, schedule_id, company_name, bus_features, bus_type, total_seats, seat_layout_from: seate_json parsed, from, to, travel_date, route_distance, points:{boarding:[{point,amount}], dropping:[{point,amount}]}, schedule:{start,end}}` |
| POST | `/api/client/trip/context` | none (guest token optional) | `{bus_id, route_id, schedule_id, travel_date, search_from, search_to, pickup_point, dropping_point, boarding_location?, alighting_location?, route_distance?, dropping_point_amount?}` | `{draft_id, bus_id, route_id, schedule_id, travel_date, search_from, search_to, pickup_point, dropping_point, boarding_location, alighting_location, dropping_point_amount, route_distance}` — server resolves `route_distance` via `RouteDistanceService::resolveForBooking` (reject <1 km with 422) and stores a **booking draft** (`booking_drafts` table or cache keyed by `draft_id`+guest_token/user_id) |
| GET | `/api/client/trip/{draft_id}/seats` | draft owner | — | `{seats:[{label, taken, type?}], booked:[labels], segment_price, seat_count_max?}` — occupied via `bookedSeatsForSegment(bus_id, travel_date, schedule, route, search_from, search_to, ['Paid','Reserved','resaved'])` |
| POST | `/api/client/trip/{draft_id}/seats` | draft owner | `{selected_seats:[...], total_amount}` | updates draft; returns `{draft_id, seats, total_amount, total_amount_before_coupon}`; rejects taken seats (`422 seats_no_longer_available`) |
| POST | `/api/client/trip/{draft_id}/quote` | draft owner | `{passengers:[{seat?, name, phone, age_group, gender?, age?, infant_child?, category?}], discount?, Insurance?(0/1), insuranceDate?, excess_luggage?(0/1), estimated_weight?, excess_luggage_description?, wallet_apply?(bool, customer only)}` | Updates draft with passenger/extras; computes using `FareFormulaService::calculateTravellerServiceFee`, `ExcessLuggageService::computeBookingFee`, `calculate_booking_bima_amount` (only if `booking_insurance_eligible`: route_distance > 99 km and travel_date != today), `DiscountService::applyToBookingCheckout` (insurance never discounted); wallet balance check for customers. Returns `{draft_id, breakdown:{fare, service_fee, insurance_amount, insurance_eligible, luggage_fee, discount_code, discount_amount, wallet_balance, wallet_applied, payable_total}, per_seat:[{seat, fare, service_fee, luggage_fee, insurance, discount, total}], warnings:[]}`; invalid coupon/insurance/weight → `422` with `errors` |

#### Booking & payment
| Method | Path | Auth | Request | Response `data` |
|---|---|---|---|---|
| POST | `/api/client/bookings` | none (guest token) or Bearer | `{draft_id, contactNumber, contactEmail?, payment_method, payment_contact?, resave_ticket?(0/1)}` | Idempotent per draft: creates `bookings` row status `Unpaid` (or `resaved` with `resaved_until = +1 day` when `resave_ticket=1` and customer), sets `user_id` for customer else null, `vender_id=''`, `booking_channel='customer'/'guest'`; initiates gateway. Returns `{booking_id, booking_code, payment_status, booking:{full ticket fields}, payment:{method, status:"pending|paid|redirect|ussd_sent", instructions?, redirect_url?, message?}, resaved_until?}`. `wallet`: settle immediately via `BookingSettlementService::settlePaidBooking` (`trans_token WALLET-…`) and return `payment_status:"Paid"`. `cash`: customer only, creates booking (status per existing `cash` behaviour — mirror `CustomerController::pay`). `test_mode`: mark paid via `TestPaymentController` logic. `guest` may not use `wallet`, `cash`, `resave_ticket` |
| GET | `/api/client/bookings/{id}/status` | owner (Bearer) or guest token/lookup token | — | `{id, booking_code, payment_status, resaved_until, travel_date, seat, bus:{...}, route:{...}, payment_method, amounts:{...}, ticket_ready:bool}` — poll every 3 s while `Unpaid` for up to 3 min; server also verifies ClickPesa via `verifyTransaction` when method is `clickpesa` and status still `Unpaid` |
| POST | `/api/client/bookings/{id}/retry-payment` | owner | `{payment_method, payment_contact?, resave_ticket?}` | Only when `payment_status='Unpaid'`; initiates a new gateway push; returns same `payment` object as create |
| GET | `/api/client/bookings/{id}/ticket.pdf` | owner | — | `application/pdf` ticket (booking code + QR optional); `422` if not Paid |
| GET | `/api/client/bookings/{id}` | owner | — | Full booking: all ticket fields + `amounts` from `booking_payment_amounts()` + `can:{cancel, refund, rebook, transfer, pay_resaved, cancel_resaved}` computed from the same rules as `ConstData`/`isCancelAllowed`/refund eligibility |

#### Guest lookup & self-service (owner = Bearer customer or lookup token; guest token for drafts/payment only)
| Method | Path | Auth | Request | Response `data` |
|---|---|---|---|---|
| POST | `/api/client/guest/lookup/request` | none | `{data}` (email or phone) | Phone with matches → `{method:"phone", lookup_token, expires_at, bookings:[...]}`; email with matches → sends 6-digit code (15 min), `{method:"email", verification_required:true}`; no matches → `404` `{success:false, message:"no bookings found"}` |
| POST | `/api/client/guest/lookup/verify` | none | `{email, code}` | `{lookup_token, expires_at, bookings:[...]}` or `422 invalid/expired code` |
| POST | `/api/client/guest/lookup/resend` | none | `{email}` | resend code |
| GET | `/api/client/bookings` | Bearer or lookup token | `?status=&period=upcoming|past|all&page=` | `{items:[{...booking summary}], meta:{current_page,last_page,total}, grouped_round_trips?}` — customer: own `user_id` bookings; before listing call the same claim logic as `CustomerController::claimGuestBookingsForCustomer` (claim unowned bookings by email/phone variants) |
| POST | `/api/client/bookings/{id}/cancel` | owner | `{}` | Uses `CancelController`/`ConstData` rules (Paid/Reserved and >24 h before travel): `{booking_id, payment_status:"Cancel", refund_amount, refund_percent, refunded_to:"wallet"}`; guest refund recorded to wallet keyed to booking/guest |
| POST | `/api/client/bookings/{id}/refund-request` | owner | `{fullname, payout_method:"mobile_money"|"bank", mobile_number?, bank_number?}` | Uses `RefundController::get_booking` rules (>6 h before travel, phone must match booking phone, no pending refund): `{refund_id, status:"Pending", booking_payment_status:"Refund Pending", amount}` |
| POST | `/api/client/bookings/{id}/rebook` | owner | `{bus_id, route_id, schedule_id, travel_date, pickup_point, dropping_point, selected_seats:[...], total_amount}` | Validates future travel date, owned booking, new fare ≤ original `busFee`; applies `RebookController::rebook_data` update; returns updated booking |
| GET | `/api/client/bookings/{id}/transfer/options` | owner | `?search_date=` | `{buses:[{id, company_name, bus_features, bus_type}], schedules:[{schedule_id, bus_id, date, start, end, points}], amount_due}` — same-company scheduled trips only |
| POST | `/api/client/bookings/{id}/transfer` | owner | `{new_bus_id, new_schedule_id, new_travel_date, new_pickup_point, new_dropping_point}` | Applies `BookingTransferService`; returns updated booking (`booking_code` changes) |
| POST | `/api/client/bookings/{id}/pay-resaved` | owner | `{payment_method:"clickpesa"|"mixx"|"dpo"|"wallet", payment_contact?}` | Initiates payment for a `resaved` booking (reuse `ResaveController` logic), returns `payment` object |
| POST | `/api/client/bookings/{id}/cancel-resaved` | owner | `{}` | Sets `Cancel` (and partner round-trip leg if resaved partner) |

#### Account
| Method | Path | Auth | Request | Response `data` |
|---|---|---|---|---|
| POST | `/api/client/register` | none | `{name, email, phone, password, password_confirmation}` | `{user:{id,name,email,phone,role:"customer"}, token, token_type:"Bearer", verification_required:bool}` |
| POST | `/api/client/login` | none | `{email, password}` | same; reject non-customer roles with `403`; 5 failures → `429` locked message |
| POST | `/api/client/logout` | Bearer | — | revoke current token |
| GET | `/api/client/profile` | Bearer | — | `{user:{id,name,email,phone,contact}}` |
| PUT | `/api/client/profile` | Bearer | `{name?, email?, phone?}` | updated user |
| POST | `/api/client/profile/password` | Bearer | `{current_password, password, password_confirmation}` | `{changed:true}` |
| GET | `/api/client/wallet` | Bearer | — | `{balance, currency:"TZS"}` from `temp_wallets` |

#### Round trip
| Method | Path | Auth | Request | Response `data` |
|---|---|---|---|---|
| POST | `/api/client/round-trips/quote` | none | `{outbound_draft_id, return_draft_id}` (two drafts created via `/trip/context` + seats + quote) | Combined breakdown, two legs, total payable, `round_trip_token` |
| POST | `/api/client/round-trips/bookings` | none/Bearer | `{round_trip_token, contactNumber, contactEmail?, payment_method, payment_contact?, resave_ticket?}` | Creates **two** bookings sharing one `transaction_ref_id`; one gateway initiation for combined amount; returns `{booking1_id, booking2_id, payment_status, payment, legs:[...]}` |
| GET | `/api/client/round-trips/{booking1Id}/{booking2Id}/status` | owner | — | status of both legs |

Implementation notes for Phase 0:
- Put draft state in a table `booking_drafts` (`id, token/user_id, payload json, expires_at, timestamps`) rather than PHP session. Drafts expire after 2 h; one `draft_id` → at most one active `Unpaid` booking (return the existing one on repeat POST if still `Unpaid`).
- Guest ownership after payment: a guest can always retrieve a booking they just created because the guest token is stored against the booking (`guest_token_hash` column on `bookings` or lookup table `guest_booking_links`), and via lookup by phone/email. That makes "guest returns later" work even if the app kept the token.
- Keep a `booking_events` or rely on existing SMS/notifications; not required for the app.
- Write feature tests (`tests/Feature/ClientTicketingApiTest.php`) covering: search results, seat conflict 422, quote math (service fee, insurance eligibility, coupon, luggage), booking create idempotency, status polling, lookup phone/email, cancel tiers, refund rules, transfer/rebook constraints, ownership isolation (user A cannot read/cancel user B booking → 404).

---

## 4. Phase 1 — Flutter project scaffold (`mobile/bushire_client/`)

```bash
cd mobile
flutter create --org com.hisgc --project-name bushire_client --platforms=android,ios bushire_client
cd bushire_client
# copy reusable files from ../bushire_customer:
#   lib/core/theme/*, lib/core/format.dart, lib/core/ui_errors.dart, lib/widgets/* (generic ones),
#   lib/data/api/api_client.dart (adapt), lib/data/local/token_store.dart,
#   lib/data/geo/*, lib/features/{auth,booking,coaster,payments,trips,profile,home} + special-hire endpoints
```

Target structure:

```
lib/
  main.dart                      # ProviderScope/MultiProvider, MaterialApp, theme, locale
  app.dart                       # root: SplashGate → MainShell
  core/
    config/api_config.dart       # API_BASE_URL define; clientApiPath='/api/client'; specialHirePath='/api/special-hire/customer'
    auth/session_controller.dart # ChangeNotifier: user, token, guestToken, lookupToken, isLoggedIn, restore(), login(), register(), logout(), upgradeGuest()
    di/app_scope.dart
    theme/, format.dart          # TZS money format "TZS 12,000", dates dd MMM yyyy, time HH:mm
    strings.dart                 # localizations en/sw (see §9)
    navigation/main_shell.dart   # 4 tabs
  data/
    api/api_client.dart          # base client: baseUrl, optional bearer, X-Guest-Token, X-Guest-Lookup; methods get/post/put/getBytes; envelope parser; onUnauthorized only if token present
    api/client_api.dart          # typed methods per Phase 0 endpoint
    api/special_hire_api.dart    # existing endpoints
    api/api_exception.dart
    local/token_store.dart       # secure storage keys: auth_token, guest_token, lookup_token, lookup_expiry
    local/draft_store.dart       # shared_preferences JSON for in-progress booking draft
    models/                      # see §5
    repositories/                # thin wrappers over APIs
  features/
    home/                        # home_page (search card, popular routes, find-my-ticket, next trip)
    search/                      # search_form, search_results_page, filters, trip_card
    booking/                     # boarding_form_page, seat_map_page, passengers_page, extras_section, quote_review_page, payment_method_page, payment_waiting_page, ticket_page
    mine/                        # guest_lookup_page, otp_page, trips_page, trip_detail_page, cancel_sheet, refund_form_page, rebook_page, transfer_page
    roundtrip/                   # roundtrip_search_page, outbound/return pickers, roundtrip_checkout
    special_hire/                # ported screens from bushire_customer
    account/                     # login_page, register_page, forgot_password? (API), profile_page, wallet_page, settings (locale)
  widgets/                       # seat_widget, price_breakdown, status_chip, payment_waiting_card, error_banner, primary_button, empty_state
```

State management: `provider` + `ChangeNotifier` (simple, matches existing app's `AppScope` DI). One `SessionController` (auth + guest tokens), feature-level controllers (`BookingFlowController` holding the draft/quote, `TripsController`, `SearchController`). Persist draft via `DraftStore` after every step.

`ApiClient` requirements:
- `baseUrl` default `https://ticket.hisgc.net`; paths start with `/api/...`.
- Attach `Authorization: Bearer` **only when a token exists**; attach `X-Guest-Token` when present; attach `X-Guest-Lookup` when present.
- On `401`: if a Bearer token was sent, clear it and set `isLoggedIn=false` (do not log out for guest-only calls); rethrow `ApiException`.
- Parse `errors` map for field-level messages.
- `getBytes` for PDF tickets/receipts (existing implementation — reuse).
- Timeouts: 20 s connect/request; payment polls use separate timeout.

---

## 5. Data models (Dart) — required JSON keys

Write `fromJson`/`toJson` with defensive casts and defaults; unit-test parsing fixtures for each.

| Model | Fields |
|---|---|
| `User` | `id, name, email, phone, contact, role` |
| `City` | `id, name` |
| `SearchQuery` | `departureCity, arrivalCity, departureDate, busClass(any/10/20/30/40), passengers` |
| `TripResult` | `scheduleId, busId, routeId, companyName, busFeatures, busType, from, to, via[], scheduleDate, start, end, segmentPrice, remainSeats, totalSeats, matchedViaIntermediate, boardingPoints[{point,amount}], droppingPoints[{point,amount}]` |
| `TripDetail` | `busId, routeId, scheduleId, companyName, busFeatures, busType, totalSeats, seatLayout, from, to, travelDate, routeDistance, points(boarding/dropping), schedule` — `seatLayout` helper: parse `seate_json` into rows/columns/aisle (inspect existing `buses.seate_json` format in DB; support both flat grid and `{rows,cols,layout}` shapes, fall back to numbered grid `1..total_seats`) |
| `DraftContext` | `draftId, busId, routeId, scheduleId, travelDate, searchFrom, searchTo, pickupPoint, droppingPoint, boardingLocation, alightingLocation, droppingPointAmount, routeDistance` |
| `SeatMap` | `seats[{label, taken, type}], booked[], segmentPrice` |
| `Passenger` | `seat?, name, phone, ageGroup, gender?, age?, infantChild?, category?` — `ageGroup` values from server/UI: `adult`, `child`, `infant` (verify against web form options; accept any server string) |
| `Quote` | `draftId, breakdown{fare, serviceFee, insuranceAmount, insuranceEligible, luggageFee, discountCode, discountAmount, walletBalance, walletApplied, payableTotal}, perSeat[], warnings[]` |
| `Booking` | `id, bookingCode, paymentStatus, resavedUntil, travelDate, scheduleStart/End?, seatCsv, seats[], passengerName, contactPhone, contactEmail, bus{id, companyName, busNumber?, features, busType}, route{from,to,via}, pickupPoint, droppingPoint, boardingLocation, alightingLocation, paymentMethod, amounts{fare, serviceFee, insurance, luggage, discount, paidTotal}, bima, insuranceDate, excessLuggage, refundId?, can{cancel, refund, rebook, transfer, payResaved, cancelResaved}, transactionRefId?` |
| `PaymentInit` | `method, status(pending|paid|redirect|ussd_sent), instructions?, redirectUrl?, message?` |
| `BookingStatus` | `id, bookingCode, paymentStatus, resavedUntil?, ticketReady, booking?` |
| `LookupResult` | `method(phone|email), verificationRequired, lookupToken?, expiresAt?, bookings[]` |
| `Wallet` | `balance, currency` |
| `Coaster`, `PriceQuote`, `SpecialHireOrder`, `TrackInfo`, `AuthResponse` | reuse from `mobile/bushire_customer/lib/data/models/` unchanged |

Booking status enum map: `Unpaid`, `resaved`, `Paid`, `Fail`, `Cancel`, `Refund Pending`, `Refunded` (+ handle unknown strings gracefully). Badge colors: unpaid/resaved = amber, Paid = green, Fail/Cancel/Refunded = red/grey, Refund Pending = blue.

---

## 6. Session, guest-vs-account behaviour (single app logic)

```
App start:
  read auth_token → GET /api/client/profile → if 401 clear
  read or create guest_token (POST /api/client/guest/session if Phase 0 implements it; otherwise generate UUID locally and send X-Guest-Token)
  route → MainShell (never block on login)
```

Rules:
- Browsing, search, seat selection, quote and **booking** work logged-out. At payment step show method list from `settings.payment_methods.guest`; if the user picks a customer-only method or taps "Pay with wallet", prompt login and then continue the same draft (`draft_id` is carried; after login re-attach the draft to the user via `Authorization` instead of guest token — server should accept either).
- Login/Register pages are reachable from Account tab and from any "Login to continue" prompt. After login: refresh home (wallet + next trip), keep current navigation, refresh Trips list. On login the server claims matching guest bookings automatically when listing; app simply reloads `/api/client/bookings`.
- Logout: revoke token, clear secure storage auth token + lookup token; **keep guest_token** (the device can still look up tickets by phone/email); clear customer-scoped caches.
- Guest "Find my ticket" (Trips tab when logged out): phone → immediate list + lookup token stored in secure storage (expires per server); email → OTP screen → verify → list. Lookup token is sent as `X-Guest-Lookup` on booking detail/actions. If 401/403/404 ownership error → clear lookup token and return to lookup form.
- After a guest completes a booking, immediately show the ticket from the booking-create response / status endpoint (the guest token authorises it); also offer "Save with account" (opens register prefilled with contact phone/email).
- Deep links / back stack: payment waiting screen should survive app backgrounding; on resume re-poll status.

---

## 7. Screen-by-screen specification (with acceptance criteria)

Implement each screen with: loading state, empty state, error state with retry, pull-to-refresh where lists, and accessibility labels.

### 7.1 Home (`HomeTab`)
- Header: app name + login/avatar button; if guest: "Login / Register" chip; if customer: name + wallet balance.
- **Search card**: From city picker (searchable bottom sheet from `/api/client/cities`), To city picker, swap button, date picker (min today), passengers stepper (1–6), bus class dropdown (Any / 10 / 20 / 30 / 40), Search button (disabled if from==to or date past).
- Popular routes chips from `/api/client/routes/popular` (tap prefills search and runs it).
- Next upcoming trip card (customer with bookings, or guest with saved lookup token: nearest future Paid booking).
- "Find my ticket" shortcut → lookup page (guest) or Trips tab (customer).
- Done when: search navigates to Results with all params; city lists cached per session; guest never sees a login wall.

### 7.2 Search results (`SearchResultsPage`)
- Shows summary bar (from→to, date, passengers, class) + result cards list.
- Each card: company name, bus features tags, class label, departure time → arrival time, duration if computable, via stops, price per seat `TZS x`, "X seats left" (red if ≤ 5), "Board at intermediate stop" badge when `matchedViaIntermediate`.
- Sort: departure time (default, server order). Keep server order; no client re-sorting needed.
- Empty state: "No buses found for this date" with "Try next day" button (re-run `departure_date + 1 day`).
- Tap card → `BoardingFormPage` (fetch `GET /api/client/trips/{bus_id}` with schedule/search params). Or use inline flow: open bottom-sheet wizard step-by-step within the results page (recommended: dedicated pages for clarity; keep state in `BookingFlowController`).
- Error 422 from search → inline form errors; network error → retry.

### 7.3 Boarding & alighting form (`BoardingFormPage`)
- Shows trip summary; Pickup point dropdown (boarding points; default city `from`), Dropping point dropdown (dropping points; default city `to`); validate dropping != pickup and order valid; optional boarding location / alighting location text fields (free text, max 255).
- "Continue" → `POST /api/client/trip/context` → store `DraftContext`; on 422 route distance error show message.
- Acceptance: pickup/dropping points match route direction (server filters); changing pickup/dropping updates segment price shown after seat map load.

### 7.4 Seat map (`SeatMapPage`)
- Load `GET /api/client/trip/{draftId}/seats`; render grid from `seatLayout` (driver icon at front); seat states: available (outlined), selected (primary), taken (grey, disabled). Support seat labels like `1A`, `2`, etc. as strings.
- Max seats = `passengers` from search (default 1); selecting shows total `segment_price × selected count`; bottom bar: "N seat(s) · TZS total" + Continue.
- Continue → `POST /api/client/trip/{draftId}/seats` with `{selected_seats, total_amount}`; on `422 seats_no_longer_available` reload seat map and show snackbar.
- Acceptance: cannot select taken seats; cannot continue with 0 seats; taken seats refreshed on entry.

### 7.5 Passengers & extras (`PassengersPage`)
- For each selected seat: passenger card with `name` (required), `phone` (required, TZ validation), `age_group` dropdown (Adult/Child/Infant; check `age_group` values accepted by web form — use same values as `resources/views/customer/payment.blade.php`), optional `gender`, `age`, `infant_child` checkbox, `category`.
- **Extras section** (single booking-level, matching web):
  - Coupon code text field (`discount`).
  - Insurance toggle (`Insurance=1`) + `insuranceDate` picker — **only enabled** when quote says `insurance_eligible`; show eligibility note otherwise ("Insurance is available for trips over 99 km and not departing today").
  - Excess luggage toggle (`excess_luggage=1`) → description text + estimated weight (kg, number, required >0); show live estimated fee from `settings.excess_luggage_fee_per_kg` (final number from quote).
  - Wallet toggle (customer only, if `walletBalance > 0`): "Apply wallet balance".
- Contact section: `contactNumber` (prefill profile phone/contact for customer or typed passenger phone), `contactEmail` (optional but recommended).
- "Get total" → `POST /api/client/trip/{draftId}/quote` with all fields → show `QuoteReviewPage` (or inline bottom bar with breakdown) → server errors shown inline on fields / banner for coupon errors.
- Acceptance: required-field validation before network call; quote always fetched before payment; totals displayed match quote response exactly.

### 7.6 Payment method (`PaymentMethodPage`)
- Show payable total + read-only breakdown card (fare, service fee, insurance, luggage, discount, wallet applied).
- Method radio list from `settings.payment_methods` for current auth state:
  - **ClickPesa** (mobile money USSD push) — phone field prefilled with contact/payment number; instructions "Approve the prompt on your phone".
  - **Mixx by Yas** (Tigo) — redirect/USSD; handle `redirect_url` via in-app WebView? (no webview package currently — either add `webview_flutter` or open external browser via `url_launcher`; add `url_launcher` dependency) and re-poll status on return.
  - **DPO** — card; open `redirect_url` externally (add `url_launcher`) and poll status on return; or show WebView with `webview_flutter`.
  - **Airtel Money** — phone field; initiates Airtel push server-side.
  - **Wallet** (customer, balance ≥ total) — confirm dialog.
  - **Cash** (customer) — confirm dialog; show "pay at office/agent" instructions.
  - **Resave / Reserve now, pay later** (customer) — explain 24 h hold and `resaved_until`.
- Pay button → `POST /api/client/bookings` → navigate:
  - `payment_status == Paid` (wallet, test_mode) → `TicketPage`.
  - `resave` → `TicketPage` with countdown + "Pay now" button (`pay-resaved`).
  - `pending`/`ussd_sent` → `PaymentWaitingPage`.
  - `redirect` → open URL (WebView/browser), on return poll `GET /api/client/bookings/{id}/status`; stop at Paid (→Ticket) or Fail/timeout (→ retry options: "Check again", "Try another method" via `retry-payment`).
- `PaymentWaitingPage`: shows method-specific instructions, phone number, amount, countdown timer (e.g. 3 min); polls `/status` every 3–5 s (backoff after 60 s), stops on `Paid`/`Fail`/`Cancel`; manual "I've paid — check now" button; on timeout offers Retry / Change method / Cancel (call `cancel` if Paid? no — Unpaid bookings can be abandoned; provide "Cancel booking" to `/cancel` only if server allows; otherwise leave Unpaid and return home).
- Handle double-tap: disable pay button while request in flight; `draft_id` idempotency prevents duplicate bookings.
- Acceptance: guest sees no wallet/cash/resave; customer sees wallet only when balance exists; test_mode completes instantly; polling survives background/resume; back button from waiting shows confirm dialog.

### 7.7 Ticket (`TicketPage`)
- Green success header (or amber for resaved), large `booking_code`, company, date/time, from→to with boarding/dropping points and optional detailed locations, seat list, passenger names, payment status badge, amount paid breakdown, "Download PDF ticket" (→ `getBytes` `/ticket.pdf` → save to app temp dir via `path_provider` → open with `open_filex`, same pattern as existing Special Hire receipt download).
- Actions from `can{}`: Pay now (resaved, countdown), Cancel (confirm dialog with **refund amount preview** from cancel response; before confirming show policy tiers from §8), Request refund (form), Rebook, Transfer.
- If HTTP 404/403 after linking changed, refresh.
- Pull-to-refresh reloads `GET /api/client/bookings/{id}`.

### 7.8 Guest lookup & Trips
- **GuestLookupPage** (Trips tab logged out): one input "Phone number or email" + Find. Phone → results; email → OTP page (6-digit input, resend with 30 s cooldown). No match → friendly message + suggestion to check the phone/email used at booking.
- **TripsPage** (logged in): segmented filter Upcoming / Past / All; list cards (company, date, from→to, seats, status badge, booking code); grouped indicator for round trips (two legs same group); pull-to-refresh; empty state with "Book a trip".
- **TripDetailPage** = `TicketPage`.
- **Cancel sheet**: show cancel policy (see §8) + computed refund preview via tapping Cancel → server computes and returns `refund_amount`; confirm step then executes. If `422` (≤24 h) show server message.
- **RefundFormPage**: fields; payout method toggle mobile_money (phone, prefilled booking phone) / bank (bank number); validation; success state "Refund request submitted — status: Refund Pending".
- **RebookPage**: pick new date → reuse `SearchResultsPage` in "rebook mode" → boarding form → seats (validate new fare ≤ original `busFee`) → confirm → `POST /rebook` → success → trip detail.
- **TransferPage**: date picker → load options (same company buses/schedules/points) → price difference display → confirm → `POST /transfer` → updated ticket (new booking code).
- Acceptance: lookup token persists across app restarts until expiry; actions hidden when not `can.*`.

### 7.9 Round trip
- Entry from Home ("Round trip" toggle in search card) or a button on Home: outbound search (date) + return search (return date, default +1 day) → choose outbound trip (reuses results list in selection mode) → outbound boarding/seats/passengers? (simplification: collect passengers per leg if server requires; per Phase 0, create two drafts and quote each) → choose return trip → return boarding/seats/passengers → combined `RoundTripCheckout` showing both legs and combined total → payment (same `PaymentMethodPage` logic, calls `/round-trips/bookings`) → waiting/ticket showing both legs grouped.
- Acceptance: both legs created with one payment; status page shows both; failure state offers retry.

### 7.10 Special Hire (port existing app)
- Copy `features/{home/browse,booking,payments,trips,profile,coaster}`, `data/models/{coaster,price_quote,booking,payment,track}`, `data/geo/*`, `widgets/{map,place,price,waiting,datetime}*` from `mobile/bushire_customer`, adapting:
  - Auth unified through new `SessionController` (login also works for Special Hire; token same Sanctum user). Special Hire register fields include `phone` — new app's Register page must collect phone and use `/api/special-hire/customer/register` (one registration works for both bus tickets and Special Hire).
  - Endpoints prefix `/api/special-hire/customer` + public `/api/special-hire/public` for logged-out browsing/estimate. Logged-out user tapping "Book" on a coaster → prompt login (preserving selected coaster/date/distance).
  - Keep pay-first flow: `prepare-payment` → poll `payment-intents/{id}/sync`; legacy pay-deposit/pay-balance kept as fallback if order `hire_next_step` requires it; passengers page when `enter_passengers`.
  - Add transfer/reorder/refund-request/receipt actions (API exists; existing app has some — wire remaining: `POST /bookings/{id}/transfer`, `reorder`, `refund-request`).
- Acceptance: all `mobile/bushire_customer` flows work inside the new shell; public coasters visible before login.

### 7.11 Account
- Guest: Welcome card ("Login or create an account to save tickets and use wallet"), Login button, Register button, language switch (EN/SW), app version, policy links (web URLs in external browser: `/booking/policy`, `/terms`).
- Customer: profile form (name, email, phone/contact), change password form, wallet card (balance + note "wallet is credited by refunds"), logout with confirm.
- Login/Register pages: email + password; Register: name, email, phone, password, confirm; show 422 errors; loading; link between pages; "Continue as guest" back action.

---

## 8. Business rules the UI must display correctly (do not recompute)

| Rule | Display/behaviour |
|---|---|
| Service fee | `fare × service_percentage% + service_adding × seat_count` — just show `service_fee` from quote |
| Insurance | Only if `route_distance > 99 km` AND travel date ≠ today; premium server-calculated; never discounted |
| Excess luggage | Fee = `estimated_weight × excess_luggage_fee_per_kg` (fallback 2500); stage declared → weighed by operator |
| Coupons | Valid if not expired and usage limit not reached; products ticket/luggage/parcel/special_hire; invalid → show server error |
| Cancel tiers (allowed only if Paid/Reserved and > 24 h before departure) | >72 h: 100% of bus fare; >48 h: 80%; >24 h: 50%; ≤24 h: not allowed. Refund credited to wallet |
| Refund request (Paid or Refund Rejected, > 6 h before departure, no pending refund, phone matches booking) | ≥48 h: 100%; 24–48 h: 80%; 6–24 h: 50%; <6 h: not allowed. Booking → Refund Pending |
| Payment statuses | `Unpaid`, `resaved` (24 h hold), `Paid`, `Fail`, `Cancel`, `Refund Pending`, `Refunded` |
| Round trip | Two bookings share `transaction_ref_id`; one payment settles both |
| Special Hire pricing | `billable_km = max(distance_km, min_km)`; `km = billable_km × price_per_km`; + weekend % (Sat/Sun) + night % (18:00–06:00, cumulative) on `km_amount`; total = km + surcharge; `base_price` not charged |
| Special Hire availability | Coaster busy if any `pending|confirmed|in_progress` order window overlaps `hire_date..return_date`; `maintenance` hidden |
| Wallet | Customer-only balance from cancellation refunds; applied at payment as discount |
| Test mode | Server auto-approves; UI just follows status |

---

## 9. Localization & formatting

- Keep both `en` and `sw` string maps in `core/strings.dart` (same style as existing app); default `en`, switch persisted in `shared_preferences`.
- Money: `TZS 12,000` (no decimals unless the value has decimals: show `TZS 143,437.50` when `.50` present).
- Dates: `dd MMM yyyy` in list/ticket; times `HH:mm`. All server dates are already `Africa/Nairobi` wall-clock; do not convert timezone.
- Phone display/input: keyboard `phone`, hint `07XX XXX XXX`; accept `+255`.

---

## 10. Phase 8 — Android build & release checklist

1. `android/app/build.gradle.kts`: `applicationId = "com.hisgc.client"` (confirm with product), `minSdk = flutter.minSdkVersion` (if `geolocator`/`flutter_secure_storage` need higher, set `minSdk = 23`), `compileSdk/targetSdk = flutter.*`.
2. `AndroidManifest.xml`: permissions `INTERNET`, `ACCESS_FINE_LOCATION` + `ACCESS_COARSE_LOCATION` (Special Hire map only — request at runtime), `POST_NOTIFICATIONS` only if push added later. Do **not** enable `usesCleartextTraffic` in release; for local WAMP dev create `android/app/src/debug/AndroidManifest.xml` with cleartext allowed.
3. App label in `AndroidManifest` `android:label="HISGC Tickets"`, launcher icons via `flutter_launcher_icons` using `assets/icon/app_icon.png`, optional splash via `flutter_native_splash`.
4. Signing: create `android/key.properties` (ignored by git) + upload/release keystore; configure `signingConfigs.release` in `build.gradle.kts` reading from key.properties; never commit the keystore.
5. Minify/shrink: `flutter build apk --release` (add `--split-per-abi` to produce `app-arm64-v8a-release.apk` etc. if size matters; a universal APK is simplest for distribution).
6. Build command:
   ```bash
   cd mobile/bushire_client
   flutter pub get
   flutter analyze
   flutter test
   flutter build apk --release --dart-define=API_BASE_URL=https://ticket.hisgc.net
   ```
   Output: `build/app/outputs/flutter-apk/app-release.apk`.
7. Staging build: same with `--dart-define=API_BASE_URL=https://<staging-host>` (use `test_mode` on the server).
8. Smoke test on a physical Android device (install via `adb install -r ...` or `flutter install`): guest search → book (test_mode) → ticket; guest lookup phone & email; register → login → My Tickets shows claimed guest booking; Special Hire public list → login → pay-first (test_mode); airplane-mode booking draft survives.

---

## 11. Testing & acceptance

Unit/widget tests (minimum):
- `ApiClient`: envelope unwrap, 422 errors map, 401 clears token only when bearer present.
- Model parsing fixtures for `TripResult`, `SeatMap`, `Quote`, `Booking`, `LookupResult`, Special Hire `Coaster`/`SpecialHireOrder`.
- `BookingFlowController`: step order, seat-count validation, draft persistence/restore.
- `PaymentWaitingController`: polling stops on Paid/Fail/Cancel; timeout path; manual check.
- `SeatWidget`: taken seats disabled, selection limit.
- Status badge mapping for all payment_status values.

Manual acceptance matrix (both staging test_mode and a real gateway on a low-value booking):
1. Guest: search → book → pay → ticket → PDF download.
2. Guest: leave app after booking → reopen → Trips → Find my ticket (phone) → see ticket; email path with OTP.
3. Guest lookup ownership: changing `booking id` in a request returns 404/403 (not another booking).
4. Customer: register (phone required) → login → wallet section visible → book with wallet (0 balance disabled) → book with resave → countdown → pay resaved.
5. Customer claims guest booking: create guest booking with same phone/email → register/login → My Tickets includes it.
6. Cancel >72 h / 48–72 h / 24–48 h shows correct refund amounts; ≤24 h blocked; ticket status updates and disappears from Upcoming.
7. Refund request >48 h / 24–48 h / 6–24 h; <6 h blocked; wrong phone rejected.
8. Rebook cheaper/equal fare succeeds; more expensive blocked by server message.
9. Transfer lists only same-company trips; new booking code shown.
10. Round trip: both legs booked, one payment, status page shows both, grouped in list.
11. Special Hire: public browse without login; quote; pay-first intent sync; trip track; receipt PDF; transfer/reorder/refund.
12. Offline/error: kill network mid-flow → errors shown, retry works, no duplicate booking on double tap.
13. Locale switch EN/SW persists; TZS formatting correct.

---

## 12. Suggested work breakdown for the AI (execute in order)

| # | Task | Done when |
|---|---|---|
| 1 | Phase 0 backend: routes + `ClientTicketingController` (reference, search, trips, drafts, seats, quote) | `php artisan route:list` shows `/api/client/*`; feature tests for search/trips/seats/quote pass |
| 2 | Phase 0 backend: bookings, gateways, status polling, retry-payment, ticket PDF | Feature tests: create idempotent, wallet settle, resave, status, ownership |
| 3 | Phase 0 backend: guest session/lookup, list/detail, cancel/refund/rebook/transfer/options/pay-resaved/cancel-resaved | Feature tests for every action + ownership isolation |
| 4 | Phase 0 backend: account endpoints (register/login/profile/password/wallet) + round-trip endpoints | Feature tests pass; `php artisan test` green |
| 5 | Flutter scaffold `mobile/bushire_client`: deps, theme, `ApiClient`, `SessionController`, `DraftStore`, models + unit tests | `flutter analyze` clean; model tests pass |
| 6 | Shell + Home + Search + Results + Boarding + Seat map wired to Phase 0 APIs | Guest can reach quote review on staging |
| 7 | Passengers/extras + Quote review + Payment methods + Waiting + Ticket | Guest booking end-to-end in test_mode |
| 8 | Guest lookup + Trips + Ticket actions (cancel/refund/rebook/transfer/pay-resaved) | Acceptance items 1–3, 6–9 pass |
| 9 | Auth pages + Account/Profile/Wallet + auto-claim refresh | Acceptance items 4–5 pass |
| 10 | Round trip flow | Acceptance item 10 passes |
| 11 | Port Special Hire module into the new shell (public + auth) | Acceptance item 11 passes |
| 12 | Localization, polish, offline handling, error states | Acceptance items 12–13 pass |
| 13 | Android config, signing, icons, release build | `app-release.apk` installs and smoke test passes with production URL |

Commit after each task with a clear message; do not mix backend and Flutter changes in one commit.

---

## 13. Quick endpoint reference (final list)

Existing (do not rebuild):
- `POST /api/special-hire/customer/register|login`, `POST /logout`, `GET/PUT /profile`
- `GET /api/special-hire/customer/coasters`, `GET /coasters/{id}`, `POST /calculate-price`
- `POST /bookings/prepare-payment`, `POST /bookings/payment-intents/{id}/sync`
- `GET/POST /bookings`, `GET /bookings/{id}`, `POST /bookings/{id}/cancel|reorder|transfer|refund-request|pay-deposit|pay-balance|passengers|sync-payment`, `GET /bookings/{id}/track|receipt.pdf|receipt`
- `GET /api/special-hire/public/coasters`, `GET /coasters/{id}`, `POST /estimate-price`

To build in Phase 0 (this doc §3.2):
`/api/client/settings`, `/cities`, `/routes/popular`, `/search`, `/trips/{bus_id}`, `/trip/context`, `/trip/{draft_id}/seats` (GET/POST), `/trip/{draft_id}/quote`, `/bookings` (POST), `/bookings` (GET), `/bookings/{id}`, `/bookings/{id}/status`, `/bookings/{id}/retry-payment`, `/bookings/{id}/ticket.pdf`, `/bookings/{id}/cancel`, `/refund-request`, `/rebook`, `/transfer/options`, `/transfer`, `/pay-resaved`, `/cancel-resaved`, `/guest/session`, `/guest/lookup/request|verify|resend`, `/register`, `/login`, `/logout`, `/profile` (GET/PUT), `/profile/password`, `/wallet`, `/round-trips/quote`, `/round-trips/bookings`, `/round-trips/{b1}/{b2}/status`.
