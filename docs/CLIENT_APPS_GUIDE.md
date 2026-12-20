# Client Apps Build Guide — HISGC / HIGHLINK Ticketing

> Scope: the **two client-facing surfaces** of the platform only:
>
> | Client | Who | Login? | Main job |
> |---|---|---|---|
> | **A. Guest / Traveler** | Anyone visiting the website or app | No (guest checkout) | Search buses, pick seats, pay, look up a ticket by phone/email, cancel / rebook / transfer / refund |
> | **B. Customer** (`users.role = customer`) | Registered traveler (also covers Special Hire customers) | Yes (Sanctum token or web session) | Everything the guest can do **plus** saved profile, My Tickets, wallet balance, trip history, receipts, round-trip, Special Hire |
>
> Explicitly **out of scope**: `admin`, `local_admin`, `bus_campany`, `local_bus_owner`, `vender` (agent), `driver`, `special_hire` operator accounts. Those are staff/operator portals.

Companion documents:

- [AI_BUILD_CLIENT_ANDROID_APP.md](AI_BUILD_CLIENT_ANDROID_APP.md) — **start here to build the APK**: AI-oriented playbook for one Flutter Android app serving both guests (no account) and customers (with account), including the backend JSON API to add first, screen specs, acceptance tests, and release build steps.
- [BUS_TICKETING_CLIENT_API.md](BUS_TICKETING_CLIENT_API.md) — every bus-ticketing route the web site uses today, full field list, plus the recommended JSON contract for a native app.
- [SPECIAL_HIRE_APP_API.md](SPECIAL_HIRE_APP_API.md) — the **already-implemented JSON API** for Special Hire customers (`/api/special-hire/customer/*`), current pay-first flow included.
- [api/SPECIAL_HIRE_CUSTOMER_API.md](api/SPECIAL_HIRE_CUSTOMER_API.md) and `/CUSTOMER_APP_INTEGRATION_GUIDE.md` — older Special Hire notes (some flow details superseded by `SPECIAL_HIRE_APP_API.md`).
- Existing Flutter app: `mobile/bushire_customer/` (Special Hire customer app) — reuse its structure and packages.

---

## 1. The single most important architectural fact

**Only Special Hire has a JSON API today.**

| Surface | JSON API? | How the website works |
|---|---|---|
| Special Hire customer | ✅ Yes — `/api/special-hire/customer/*` (Sanctum bearer token) + `/api/special-hire/public/*` | Blade + session, plus the API |
| Bus ticketing — guest | ❌ No | Blade views + PHP session + CSRF |
| Bus ticketing — customer | ❌ No | Blade views + PHP session + CSRF |
| Auth for customer | ✅ Partial — `/api/auth/register`, `/api/auth/login`, `/api/auth/user`, `/logout`, `/logout-all`, `/refresh` | `/login`, `/register`, email/OTP verification |

Consequences for building the **bus ticketing client app**:

1. Option 1 — **Add thin JSON controllers** on the Laravel side that reuse the existing services (`RouteSearchService`, `FareFormulaService`, `DiscountService`, `BookingSettlementService`, `BookingTransferService`, `CancelController` logic, `RefundController` logic, `ClickPesaController`). The contract is specified in [BUS_TICKETING_CLIENT_API.md](BUS_TICKETING_CLIENT_API.md) §12. **Recommended** — the web booking flow depends on session state (`booking_form`, `departure_date`, `guest_booking_lookup_ids`), CSRF tokens, HTML fragments (inline wizard returns rendered HTML), and redirect-based gateway callbacks, all of which are fragile to drive from a native app.
2. Option 2 — Drive the existing web routes from the app using a cookie jar + `X-XSRF-TOKEN` header. Possible (Laravel Sanctum's SPA cookie flow or a plain session), but you must keep session cookies across requests, parse HTML/CSRF tokens, and handle redirects. Every field is documented in [BUS_TICKETING_CLIENT_API.md](BUS_TICKETING_CLIENT_API.md) §3–§11 so nothing is guesswork.

Guest state in the web flow lives in the **session**, not the client. An app must either keep a persistent cookie session or (preferred) implement the JSON contract where the client carries all state.

---

## 2. Production URLs & configuration

| Item | Value |
|---|---|
| Production base URL | `https://ticket.hisgc.net` (older guide mentions `ticket.hisgc.co.tz` — prefer `.net`, verify DNS with ops) |
| Existing Flutter compile-time define | `--dart-define=API_BASE_URL=https://ticket.hisgc.net` |
| Special Hire customer API prefix | `/api/special-hire/customer` |
| Special Hire public API prefix | `/api/special-hire/public` |
| Generic auth API prefix | `/api/auth` |
| Timezone the backend stores/queries travel dates in | `Africa/Nairobi` |
| Currency | TZS (stored as integers/decimals; website has `/currency/{currency}` and `/set-locale` `en`/`sw` toggles) |
| Laravel Sanctum | Bearer tokens, `Authorization: Bearer <token>` |
| Phone numbers | Tanzania normalisation helpers on server (`normalize_tanzania_phone_to_canonical`, `normalize_tanzania_phone_for_booking`); send local format `07XXXXXXXX` or `+255...` and accept whatever the server returns |

Configuration flags on `settings` that change client behaviour:

| Setting | Effect on client |
|---|---|
| `test_mode` | Payments auto-approve (no real USSD push); check response / redirect target. Use only on staging. |
| `service_percentage`, `service_adding` | Traveler service fee = `fare × service_percentage% + service_adding × seat_count` (defaults 2.0% and 100 TZS/seat). Displayed as `breakdownServiceFee`. |
| `excess_luggage_fee_per_kg` | Excess luggage fee = `estimated_weight × fee` (fallback 2500 TZS/kg). |
| `local`, `international` + `insuranceDate` | Insurance ("bima") premium inputs. |
| `enforce_customer_email_verification` (default **on**) | Web registration must verify a 6-digit code sent by email. |
| `enforce_2fa` | Web customer routes are wrapped in `2fa` middleware when enabled. |
| `special_hire_platform_percent` / per-owner override | Special Hire commission preview only; customer price is unaffected. |

`config/clickpesa.php`: min amount **908 TZS**, max **3,000,000 TZS** — enforce/validate on the client before initiating ClickPesa.

---

## 3. Accounts, auth & security

### 3.1 Roles relevant to clients

- Guest: not a `users` row. Bookings created by guests have `bookings.user_id = null`, `vender_id = ''`, and are matched later by email/phone.
- `customer`: created by `/register` (web) or `/api/auth/register` (API) with `role=customer`, `status='accept'`.
- `special_hire` role is an operator, not a client. Special Hire *customers* are ordinary `customer` rows.

### 3.2 Auth endpoints

Generic JSON API (`app/Http/Controllers/Api/AuthApiController.php`, `routes/api.php`):

| Method | Path | Body | Notes |
|---|---|---|---|
| POST | `/api/auth/register` | `name, email, password, password_confirmation, role, contact?` | `role` may be `bus_campany`, `vender`, `customer`, `special_hire`. **Client apps must hard-code `role=customer`** and additionally prefer the Special Hire register endpoint for Special Hire onboarding. |
| POST | `/api/auth/login` | `email, password` | Returns token for **any** role — the app must verify `data.user.role === 'customer'` and reject anything else. 5 failed attempts → 5-minute lock (`failed_attempts`, `locked_until`). |
| GET | `/api/auth/user` | — | Bearer token required. |
| POST | `/api/auth/logout` | — | Revoke current token. |
| POST | `/api/auth/logout-all` | — | Revoke all tokens. |
| POST | `/api/auth/refresh` | — | New token. |

Login response shape:

```json
{
  "success": true,
  "data": {
    "user": { "id": 12, "name": "Asha", "email": "asha@example.com", "role": "customer", "contact": "0754123456" },
    "token": "1|xxxxxxxx",
    "token_type": "Bearer"
  }
}
```

Special Hire–scoped auth (role-checked, returns `phone` too):
`POST /api/special-hire/customer/register` (`name, email, phone, password, password_confirmation`), `POST /api/special-hire/customer/login` (`email, password`, must be `role=customer`). See [SPECIAL_HIRE_APP_API.md](SPECIAL_HIRE_APP_API.md).

Web session auth (only if driving web routes): `POST /login` (`email, password`), `POST /register` (`name, email, password, password_confirmation, role=customer`), `POST /logout`. Customer login redirects to `customer.index`. Registration stores `status='accept'` and logs in immediately; if customer email verification is enforced the user is logged out and a 6-digit code (15-minute expiry) must be entered at the email verification page.

Password reset web flow: `/password/email` → code by mail; `/password/reset` → SMS code to phone; `/reset/otp` → verify; `/reset/form` → new password.

### 3.3 Token storage & client rules

- Store the Sanctum token in `flutter_secure_storage` (already used in `mobile/bushire_customer`).
- Attach `Authorization: Bearer` to every protected call; on `401` clear the token and route to login (the existing app's `ApiClient` already does this via `onUnauthorized`).
- SMS/phone verification for guest lookups is session-bound on the web; an app implementing the JSON contract should get a short-lived signed lookup token instead of a session.
- Never trust client-supplied price: the server recomputes fees (`payment_info`, `prepare-payment`, `calculate-price`). The app should still show a breakdown for transparency.

---

## 4. Shared domain concepts every client screen needs

### 4.1 Trip structure

- A **city** (`cities`) is what the traveler searches from/to.
- A **route** (`routes`: bus_id, from, to, route_start, route_end, price, distance) belongs to a bus; a **schedule** (`schedules`: bus_id, route_id, from, to, schedule_date, start, end) is one dated departure.
- **Via points** (`via`: ordered stop names) and **points** (`points`: `point_mode` 1 = boarding/pickup, 2 = alighting/dropping; `amount`; `state`) let a traveler board/alight at intermediate points. Segment price = route price, or the relevant point `amount` when boarding/alighting at an intermediate point (`RouteSearchService::resolveSegmentPrice`).
- Search matches a city pair against schedules with via-point ordering (`RouteSearchService::matchesSearch`); boarding at the final destination or alighting at the origin is rejected; an intermediate stop match returns `matched_via_intermediate = true`.
- `buses` carry `bus_type` (10/20/30/40 — the website's "bus class" filter, plus `any`), `total_seats`, `seate_json` (seat layout), features, company (`busname`/`campanies` with `status=1` active only).

### 4.2 Seat map & occupancy

- Occupancy is **segment-aware**: two bookings conflict only if their boarded/alighted stop intervals overlap, and opposite-direction rows are excluded. A seat is taken for a segment if any booking for the bus+date with status in `Paid`, `Reserved`, `resaved` overlaps the queried segment (`RouteSearchService::bookedSeatsForSegment`).
- Seats in a booking are stored as a comma-separated string (`bookings.seat`), e.g. `"3,4,5"`.
- A seat must be re-checked at checkout (`get_seats` / `inlinePreparePayment` reject already-booked seats with 422 "seats no longer available").

### 4.3 Pricing breakdown (what the customer pays)

| Component | Formula / source |
|---|---|
| Bus fare | segment price × number of seats (or `total_amount` sent from seat step, validated server-side) |
| Traveler service fee | `fare × service_percentage/100 + service_adding × seat_count` (`FareFormulaService::calculateTravellerServiceFee`) |
| Insurance (bima) | Only offered when `route_distance > 99 km` **and** travel date ≠ today. Premium depends on local/international setting × days between `travel_date` and `insuranceDate` (`calculate_booking_bima_amount`). Insurance is never discounted by coupons. |
| Excess luggage | Optional. `estimated_weight × settings.excess_luggage_fee_per_kg` (default 2500 TZS/kg). Creates an `excess_luggage_escrow` record in status `declared` (later `weighed` → `awaiting_payment`/`ready` → `assigned` → `retrieved`). |
| Coupon (`discount` table) | Products: `ticket`, `luggage`, `parcel`, `special_hire`. Applied by `DiscountService::applyToBookingCheckout` (ticket & luggage only; not insurance) or `applyToSpecialHireTotal`. Coupon is valid if not expired and `usedCount < used` across paid bookings/parcels/special-hire orders. |
| **Wallet (customers only)** | `temp_wallets` balance (credited from cancellation refunds) reduces the amount due. Shown in the customer sidebar/nav and applied at payment. |
| **Total payable** | fare + service fee + insurance + excess luggage − discount − wallet (if used). Persisted breakdown fields include `amount`, `busFee`, `bima_amount`, `discount`, `discount_amount`, `excess_luggage_fee`, `customer_paid_total`. |

`booking_payment_amounts($booking)` helper returns `breakdownTicketFee`, `breakdownLuggageFee`, `breakdownInsurance`, `breakdownServiceFee`, `breakdownAmountPaid` — use these for receipts/history.

### 4.4 Payment statuses (`bookings.payment_status`)

| Value | Meaning | Client treatment |
|---|---|---|
| `Unpaid` | Booking created, waiting for gateway confirmation | Poll status / show "pending payment" |
| `resaved` | Hold booking unpaid for 24 h (`resaved_until`) without a gateway ("reserve now, pay later") | Show countdown + "Pay now" |
| `Paid` | Confirmed & settled | Ticket is valid; enable cancel/refund/transfer |
| `Fail` | Payment failed | Retry payment / start over |
| `Cancel` | Cancelled (by user/admin) or refunded after cancel | Read-only |
| `Refund Pending` | Refund request submitted, awaiting admin approval | Read-only + status |
| `Refunded` | Refund completed | Read-only |

Booking lifecycle for a paid ticket uses `excess_luggage_escrow.status` for luggage and `refunds.status` (Pending/Approved/Rejected) for refunds. Round-trip bookings are two `bookings` rows sharing the same `transaction_ref_id` (and a group for resaved round trips).

### 4.5 Cancellation vs refund rules (server-enforced)

Uses `ConstData` — the client should only *display* these rules and let the server compute the amount.

**Cancel** (only allowed when `payment_status` is `Paid`/`Reserved` and departure is **more than 24 h away**; refund is a percentage of `busFee`):

| Time before departure | Refund % of bus fare |
|---|---|
| > 72 h | 100% |
| > 48 h (≤ 72 h) | 80% |
| > 24 h (≤ 48 h) | 50% |
| ≤ 24 h | Not allowed |

On cancel: booking → `Cancel`, a `cancelled_bookings` row and admin wallet credit / owner debit are recorded, and the refund goes to `temp_wallets` for the logged-in customer (or a guest key).

**Refund request** (separate from cancel; allowed when `payment_status` is `Paid` or `Refund Rejected`, no existing pending refund, and departure is **more than 6 h away**; the mobile number must match the booking phone unless the actor is the owning vendor):

| Time before departure | Refund % |
|---|---|
| ≥ 48 h | 100% |
| 24 h – 48 h | 80% |
| 6 h – 24 h | 50% |
| < 6 h | Not allowed |

Refund payout methods: `mobile_money` (phone) or `bank` (`bank_number`). Booking becomes `Refund Pending` with `refund_id`.

### 4.6 Guest booking ownership

Guest bookings have no `user_id`. The guest proves ownership in one of two ways:

1. **Phone lookup** — enter the phone used at booking; server finds all matching bookings (across canonical TZ formats) and stores their IDs in the session (`guest_booking_lookup_ids`), which authorises cancel / refund / pay-resaved / transfer for those bookings only.
2. **Email lookup** — enter the email; a 6-digit code (15 min) is emailed; entering it authorises the lookup.

When a `customer` signs in and opens **My Tickets**, `CustomerController::claimGuestBookingsForCustomer()` automatically claims unowned bookings whose `customer_email` or phone matches the logged-in customer's email/phone. This is why a guest who later registers sees their old tickets.

---

## 5. Client A — Guest / Traveler (no account)

### 5.1 Screen map (mirrors website)

1. **Home** (`/`) — hero search (from city, to city, date, passengers), links to routes/schedules, about/contact, policies (`/booking/policy`, `/ticket_purchase`, `/terms`), language (`/set-locale`) and currency (`/currency/{currency}`) switchers.
2. **Search results** (`POST /by_route_search`) — list of departure cards: company, bus type/class, from→to (with via stops), date, start/end time, remaining seats, segment price, bus features. Tap → booking form.
3. **Trip / boarding form** (`GET /booking_form/{bus_id}/{from}/{to}`) — choose pickup point and dropping point (filtered to boarding vs alighting points in the travel direction), optional free-text boarding/alighting location, travel date; route distance is resolved server-side. → seats.
4. **Seat selection** (`GET /booking/seates`) — seat layout from `seate_json`, booked seats overlaid, total price for selected seats. → payment details.
5. **Passenger & extras** (`GET /booking/payment`) — per-seat passenger name, phone, age group (`adult`/`child`/`infant` etc. via `age_group`, `infant_child`), gender, age, category; optional coupon, insurance (if eligible), excess luggage; contact phone + email. → pay.
6. **Payment** — choose method: ClickPesa (mobile money USSD), Airtel Money (mixx/Tigo? see §6 — Airtel is a separate AJAX endpoint), DPO (card/redirect), or **Reserve (resave)** to hold 24 h. Shows amount breakdown.
7. **Booking status / ticket** (`/booking-status/{bookingId}`) — confirmation, booking code, ticket details; print/receipt.
8. **My Booking lookup** (`GET/POST /booking_info`) — look up by phone or email (verification), then view ticket(s), **Pay resaved**, **Cancel**, **Rebook**, **Transfer**, **Request refund**.

### 5.2 Guest flow, step by step

```
Home → search (cities + date + passengers)
  → results (POST /by_route_search; session stores departure_date)
  → boarding form (GET /booking_form/{id}/{from}/{to}; POST /booking/get_form stores booking_form in session)
  → seats (GET /booking/seates; POST /booking/get_seats stores seats + total_amount)
  → passenger/extras (GET /booking/payment; POST /booking/payment = payment_info)
  → pay (POST /booking/payment/data = get_payment → gateway redirect/USSD)
  → status page (/booking-status/{bookingId}) / lookup (/booking_info)
```

An alternative **inline wizard** exists inside search results (`/booking/inline/{id}/{from}/{to}` → `POST /booking/get_form` with header `X-Inline-Booking: 1` returns JSON `{ok, step:2, html}`; `POST /booking/inline/prepare` validates seats + `passengers[{name, phone, age_group}]` and forwards to payment). It returns rendered HTML — not suitable for a native app as-is; useful as a reference for validation rules.

### 5.3 What a guest can do after booking

- View/lookup ticket (phone or email verification).
- Pay a **resaved** ticket within 24 h (`/pay-resaved/{id}` after lookup).
- **Cancel** (if >24 h before departure) — refund credited to the wallet keyed by session.
- **Rebook**: choose a new future trip; the existing booking is updated if the new fare is ≤ the original `busFee` (`RebookController`).
- **Transfer**: move a paid/reserved/resaved booking to another bus **of the same company** with a schedule on the new date (scheduled trips only, not Special Hire). AJAX helpers list buses, schedules and price difference.
- **Refund request** (>6 h before departure) with mobile-money or bank payout details.

---

## 6. Client B — Registered Customer

Everything in §5 applies, plus:

### 6.1 Web portal map (`/customer/*`, middleware `role:customer` + `2fa`)

| Page | Route (name) | Notes |
|---|---|---|
| Dashboard | `GET /customer`, `/customer/home` (`customer.index`, `customer.dashboard`) | Stat cards: Paid / Failed / Unpaid / Cancelled counts + quick actions |
| My Tickets | `GET /customer/mybooking` (`customer.mybooking`) | Own bookings (plus auto-claimed guest bookings) grouped for round-trip legs (`group_ticket_list_rows`), date-period filter, **Print report PDF** (`POST /customer/mybooking/print-report`) |
| Search buses | `GET /customer/by_route`, `GET/POST /customer/mybooking/search` + `/search/form` | Same search as guest, customer layout |
| Booking (one-way) | `/customer/booking_form/{id}/{from}/{to}`, `POST /customer/get_form`, `/customer/seats`, `POST /customer/get_seats`, `/customer/booking/payment` (GET/POST), `POST /customer/booking/payment/data` | Same steps as guest; `booking_channel=customer`; wallet available |
| Round trip | `/customer/round-trip/*` | Search outbound + return, select two trips, checkout creates two linked bookings |
| Special Hire | `GET /customer/special-hire`, `/customer/special-hire/{id}`, POST `reorder`, `transfer`, `refund-request`, GET `receipt.pdf` / `receipt` | Thin web wrapper over the same Special Hire rules as the API |
| Rebook / Cancel | `GET /customer/rebook`, `/customer/cancel` | Customer actor (ownership check by `user_id`) |
| Resaved ticket | `POST /customer/cancel-resaved/{id}`, `GET /customer/pay-resaved/{id}` | |
| Transfer | `/customer/booking/transfer/{booking_id?}` + AJAX `get-transfer-buses`, `get-filtered-schedules`, `calculate-transfer-amounts` | |
| Edit contact | `GET /customer/edit/{id}`, `POST /customer/edit` | |
| Profile | `GET /customer/profile`, `POST /customer/profile/update` | `name, email, contact, password` (optional) |
| Company name lookup | `GET /customer/campany/id` | name lookup by company id |

### 6.2 Customer-only payment methods

- **Wallet** — `payment_method=wallet`. Only when authenticated as customer. Deducts `temp_wallets.amount`, settles booking via `BookingSettlementService::settlePaidBooking` with `trans_token` `WALLET-…`, then fiscalises via TraVfdService.
- **Cash** — `payment_method=cash` (recorded booking, no gateway) — present for customer and in the web form.
- **Resave** — hold unpaid for 24 h.
- All gateways (ClickPesa, Mixx/Tigo, DPO, Airtel) are also available.

### 6.3 Wallet

- Balance shown in the customer sidebar from `temp_wallets` (`user_id`, `amount`, `status`).
- Credited by cancellation refunds; optionally applied as a discount at payment (inline wallet lookup endpoint `/customer/booking/inline/wallet` returns balance/eligibility).
- No top-up endpoint exists on the client side.

### 6.4 Special Hire (customer)

The customer app (and the customer website section) uses the JSON API under `/api/special-hire/customer/*`. Full contract, pricing, state machine, and the pay-first intent flow are in [SPECIAL_HIRE_APP_API.md](SPECIAL_HIRE_APP_API.md). Summary of capabilities:

- Register / login (customer role) / profile / logout.
- Browse coasters (available or on_hire with live driver + location), check availability for a date window, calculate price from coordinates or distance.
- **Pay-first booking**: `POST /bookings/prepare-payment` creates a 45-minute payment intent and sends a ClickPesa USSD push → `POST /bookings/payment-intents/{intentId}/sync` verifies and creates a `paid`/`confirmed` order.
- Legacy two-step flow: `POST /bookings` creates a pending order → `pay-deposit` / `pay-balance` / `sync-payment`.
- List/detail orders with `hire_next_step`, download/print PDF receipt, live track (`track`), reorder prefill, transfer to another coaster, refund request, cancel.

---

## 7. Round trips

- Routes: guest `/round-trip/*` and customer `/customer/round-trip/*` (plus `/round-trip/by-routesearch` search with `departure_city, arrival_city, departure_date, return_date?, bus_type/bus_class, passengers`).
- Two trips (outbound, return) are held in session (`firstbooking`, `secondbooking`, `booking1`, `booking2`, `is_round`) and on payment two `bookings` rows are created **sharing one `transaction_ref_id`** so a single gateway payment settles both. Resaved round trips share a group prefix (`round_trip_resaved_partner`, `sort_round_trip_resaved_legs`).
- Status page: `/roundtrip-booking-status/{booking1Id}/{booking2Id}`.
- In **My Tickets** the two legs are grouped into one row via `group_ticket_list_rows`; cancelling one leg can also cancel the partner resaved leg.

---

## 8. Data model cheat-sheet (tables clients read/write through the backend)

| Table | Key columns for clients |
|---|---|
| `users` | `name, email, password, role, phone, contact, status ('accept' active), campany_id, special_hire_platform_percent, verification_code, verification_expires_at` |
| `cities` | `id, name` |
| `buses` | `campany_id, bus_number, route_id, bus_features, bus_type, total_seats, seate_json, driver_name, driver_contact, accept_parcels` |
| `routes` | `bus_id, from, to, route_start, route_end, price, distance` |
| `schedules` | `bus_id, route_id, from, to, schedule_date, start, end` |
| `points` | `bus_id, route_id, point_mode (1 board / 2 alight), point, amount, state` |
| `via` | `bus_id, route_id, name` (ordered stops) |
| `campanies` | `name, user_id, payment_number, status, percentage, commission_amount` |
| `bookings` | `booking_code, campany_id, bus_id, route_id, schedule_id, search_from, search_to, pickup_point, dropping_point, boarding_location, alighting_location, travel_date, seat (csv), amount, busFee, gender, age, infant_child, age_group, customer_name, customer_phone, customer_email, passengers (JSON), user_id, vender_id, bima, bima_amount, insuranceDate, discount, discount_amount, has_excess_luggage, excess_luggage_fee, excess_luggage_description, estimated_weight, distance, payment_method, payment_status, resaved_until, transaction_ref_id, trans_token, tra_* fields, booking_channel, customer_paid_total, status` |
| `temp_wallets` | `user_id, user_key, amount, status` — refund wallet |
| `discount` | coupon code, product (`ticket| luggage| parcel| special_hire`), amount/percent, expiry, used limit/count |
| `refund` | `booking_code, amount, status (Pending/Approved/Rejected), phone, fullname, payout_method, bank_number` |
| `cancelled_bookings` | cancellation audit rows |
| `coasters` | `user_id (owner), driver_user_id, name, plate_number, capacity, model, color, status (available|on_hire|maintenance), image, driver_name, driver_contact, latitude, longitude, last_location_update, features` |
| `special_hire_pricing` | `coaster_id, base_price, price_per_km, min_km, weekend_surcharge_percent, night_surcharge_percent` |
| `special_hire_orders` | `order_code (SH-YYYYMMDD-NNN), user_id (owner), customer_user_id, coaster_id, customer_name/phone/email, pickup/dropoff + lat/lng, hire_date/time, return_date/time, purpose, passengers_count, distance_km, base_price, price_per_km, km_amount, surcharge_percent, surcharge_amount, total_amount, discount_code/amount/total_before_discount, deposit_amount, balance_amount, deposit_paid_at, balance_paid_at, owner_accepted_at, passenger_seats (JSON), clickpesa_deposit_ref, clickpesa_balance_ref, platform_commission_percent/amount, payment_method, payment_status (pending|paid|refunded|refund_pending), order_status (pending|confirmed|in_progress|completed|cancelled), notes` |
| `special_hire_payment_intents` | `customer_user_id, coaster_id, payload (JSON), amount, phone, clickpesa_ref, status (pending|consumed|expired), special_hire_order_id, expires_at, paid_at` |
| `settings` | single row: fees, insurance, test_mode, verification flags |

`bookings.booking_channel` is auto-set on create (`guest`, `customer`, `vender`); `sales_channel_for_booking`.

---

## 9. Recommended app architecture (Flutter, matching `mobile/bushire_customer`)

```
lib/
  main.dart                 # MaterialApp, DI, theme
  data/
    api/
      api_endpoints.dart    # base URL from --dart-define=API_BASE_URL
      api_client.dart       # http wrapper, Bearer token, JSON envelope, ApiException, getBytes, onUnauthorized
    models/                 # User, Booking, Coaster, PriceQuote, ...
  features/
    auth/                   # login, register, email verification, profile
    home/                   # search box, banners, "my next trip"
    search/                 # cities, results, filters
    booking/                # boarding form → seats → passengers/extras → payment
    payments/               # method picker, USSD/redirect handling, status polling
    trips/                  # my tickets, ticket detail, cancel/rebook/transfer/refund
    special_hire/           # browse, detail/map, quote, pay-first, tracking
    profile/                # profile, wallet, settings (locale/currency)
```

Packages already used by the Special Hire app: `http`, `flutter_secure_storage`, `flutter_map`, `geolocator`, `path_provider`, `open_filex`. For push notifications note that FCM is wired server-side for the **driver** app (`mobile/bushire_driver`, topic/type `hire_request`); there is **no customer device-token endpoint yet** — add one if the client app needs push (see §11).

Key state rules:

- Keep `booking_draft` (bus, schedule, from/to, points, date, seats, passengers, extras, coupon) in app state/local persistence so a back navigation or app restart does not lose a half-finished booking; on the web this is the PHP session `booking_form`. The server must re-validate seat availability and recompute prices at checkout.
- Show the price breakdown returned by the server, not a locally computed total.
- Treat `test_mode` as a server concern; UI should just follow the response (redirect or status).

---

## 10. Build roadmap (suggested order)

1. **Backend prerequisites** — implement the JSON endpoints listed in [BUS_TICKETING_CLIENT_API.md](BUS_TICKETING_CLIENT_API.md) §12 (auth for customer already exists; add ticketing endpoints) and optional customer device-token registration. Special Hire API is ready.
2. **App shell + auth** — Splash (token check → `/api/auth/user`), onboarding, login/register/verify email, forgot password, profile, logout; locale (en/sw) and currency toggles.
3. **Bus ticketing (guest then customer)** — cities & search → results → boarding/alighting → seat map → passengers & extras → payment method → status polling → ticket screen (QR/PDF if added). Then My Tickets (list/group/filter/print), lookup for guests.
4. **Post-booking actions** — cancel, refund request, rebook, transfer, pay resaved, resaved countdown.
5. **Round trip** — combine two searches, dual seat maps, single checkout, grouped ticket view.
6. **Wallet + coupons + luggage + insurance** — surface breakdown and validation errors.
7. **Special Hire** — either fold into the same customer app or keep the existing `mobile/bushire_customer` (it already covers browse, quote, pay-first, trips, passengers, tracking, receipts, transfer/reorder/refund).
8. **Hardening** — offline/error states, idempotent payment retries (poll booking status rather than re-paying), deep links to ticket, analytics, accessibility, Swahili strings.

---

## 11. Gaps & cautions for app builders

- **No JSON API for bus ticketing** — this is the biggest gap; §12 of the companion doc specifies the contract to implement.
- **Web flows depend on session + CSRF + HTML** — `inline*` endpoints return rendered HTML; gateway callbacks hit server web routes; a native app cannot complete booking purely with the current API.
- **Generic `/api/auth/register` allows operator roles** (`bus_campany`, `vender`, `special_hire`) from the public API. The client app must send `role=customer` and reject non-customer roles after login. Consider tightening the server endpoint.
- **No customer push notification registration endpoint** (FCM currently targets drivers).
- **No wallet top-up** endpoint; wallet only accumulates via cancellation refunds.
- **No ticket PDF/QR endpoint for bus bookings in the JSON API** (Special Hire has `receipt.pdf`/`receipt`; web print routes are staff-oriented). Add `GET /bookings/{id}/ticket.pdf` in the new API.
- **Airtel payment** on the web uses a JSON call `POST /airtel/booking-payment` with `{amount, phone_number, booking_code}` (min 100) from the payment page; the web page currently sends an empty `booking_code`, and `POST /airtel/auth` / `/airtel/payment` also exist without auth middleware. Don't rely on these for the app; wrap them behind authenticated API endpoints when implementing the ticketing API.
- **Phone matching** for guest lookup relies on multiple DB formats; always send phones through one normalizer in the app (`+255…` or `0…`) and display the canonical form.
- **Dates/times** are `Africa/Nairobi`; send `YYYY-MM-DD` for dates and `HH:MM` for times.
- `mobile/pos_printer` is unrelated to client apps (POS thermal printer).
