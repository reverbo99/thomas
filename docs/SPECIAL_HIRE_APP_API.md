# Special Hire — Customer App API Reference (current)

Companion to [CLIENT_APPS_GUIDE.md](CLIENT_APPS_GUIDE.md). This is the **implemented JSON API** for Special Hire customers, used by `mobile/bushire_customer`. It supersedes flow details in [api/SPECIAL_HIRE_CUSTOMER_API.md](api/SPECIAL_HIRE_CUSTOMER_API.md) and `/CUSTOMER_APP_INTEGRATION_GUIDE.md` where they differ (notably the **pay-first** intent flow and the base URL `https://ticket.hisgc.net`).

- Base URL: `https://ticket.hisgc.net`
- Customer prefix: `/api/special-hire/customer`
- Public prefix: `/api/special-hire/public`
- Auth: Laravel Sanctum Bearer token (`Authorization: Bearer <token>`), role must be `customer`
- Response envelope: `{ "success": true|false, "data": ..., "message"?: "..." }`; validation failures: `422 {success:false, errors:{field:[...]}}`; not found `404`; business-rule failure `400`/`422` with `message`
- Phone numbers: TZ format (`07…` / `+255…`)
- Dates `YYYY-MM-DD`, times `HH:MM`

Source files: `app/Http/Controllers/Api/CustomerApiController.php`, `app/Services/SpecialHireCustomerActionsService.php`, `app/Services/SpecialHireOrderPaymentService.php`, `app/Models/{Coaster,SpecialHirePricing,SpecialHireOrder,SpecialHirePaymentIntent}.php`, `routes/api.php`.

---

## 1. Public endpoints (no auth)

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/special-hire/public/coasters` | List coasters with `status = available` and pricing, excluding coasters with an active hire window (`withoutActiveHireSchedule`). Optional `?capacity_min=`. Returns `[{id, name, plate_number, capacity, model, color, features, image, status}]` |
| GET | `/api/special-hire/public/coasters/{id}` | Single available coaster + `pricing` + `driver{id, name, phone, email}` (or legacy `{name, phone}` from `driver_name`/`driver_contact`). 404 if unavailable |
| POST | `/api/special-hire/public/estimate-price` | Price estimate. Body: `coaster_id` (required), `hire_date` (required), `hire_time` (required), `return_date?` (after_or_equal hire_date), `distance_km` (required without coords), `routed_distance_km?`, `distance_mode?` (`straight|route`), `pickup_latitude/longitude?`, `dropoff_latitude/longitude?`. 404 if not available; 422 if hire window conflicts; formula in §4 |

Use public endpoints for the pre-login "browse & estimate" experience; after login the customer endpoints return the same data plus availability flags and live driver info.

---

## 2. Auth & profile (newer group, also has public helpers under the same prefix)

| Method | Path | Body | Notes |
|---|---|---|---|
| POST | `/api/special-hire/customer/register` | `name, email, phone, password, password_confirmation` (password min 6, confirmed) | Creates `users` row with `role=customer`; email & phone unique; returns user (incl. `phone`) + Sanctum token |
| POST | `/api/special-hire/customer/login` | `email, password` | Role must be `customer`; returns user + token |
| GET | `/api/special-hire/customer/profile` | — | Authenticated user |
| PUT | `/api/special-hire/customer/profile` | `name?, phone?, password?` | Updates `phone` and `contact` if those columns exist |
| POST | `/api/special-hire/customer/logout` | — | Revokes current token |

Generic `/api/auth/*` endpoints exist too (see CLIENT_APPS_GUIDE §3.2), but for Special Hire prefer the role-checked endpoints above.

---

## 3. Coasters & availability (authenticated)

| Method | Path | Notes |
|---|---|---|
| GET | `/api/special-hire/customer/coasters` | Lists coasters with `status IN (available, on_hire)`. Query: `date` (optional) and `return_date` (optional). If `date` given, each coaster is checked for a hire-window conflict (`Coaster::hasHireScheduleConflict`) across `date .. return_date ?? date`: `is_available` false / `availability_status = busy` on conflict, else available. Without `date`, a coaster with status `on_hire` is reported busy. |
| GET | `/api/special-hire/customer/coasters/{id}` | Same fields for one coaster; 404 if not found/not in available/on_hire |

Each coaster object includes: `id, name, plate_number, capacity, model, color, features, image_url, latitude, longitude, has_location, is_available, availability_status, status, pricing` (from `special_hire_pricing`: `base_price, price_per_km, min_km, weekend_surcharge_percent, night_surcharge_percent`), and `driver`: `{id, name, phone, email}` when a driver user is assigned, otherwise legacy `{name, phone}` from `driver_name`/`driver_contact`.

**Conflict rule:** `Coaster::hasHireScheduleConflict($windowStart, $windowEnd, $ignoreOrderId = null)` — any order on the same coaster with `order_status IN (pending, confirmed, in_progress)` whose inclusive hire window (`hire_date .. return_date ?? hire_date`) overlaps the requested window. `maintenance` coasters are excluded from listing entirely.

---

## 4. Price calculation

`POST /api/special-hire/customer/calculate-price` (and the public `estimate-price`, same validations minus auth).

Request:

| Field | Rules |
|---|---|
| `coaster_id` | required, exists |
| `pickup_latitude`, `pickup_longitude`, `dropoff_latitude`, `dropoff_longitude` | optional pairs (numeric) |
| `distance_km` | optional numeric ≥ 0 — explicit distance, takes highest priority |
| `routed_distance_km` | optional numeric ≥ 0 ≤ 8000 — road distance from a routing service |
| `distance_mode` | optional `straight` (default) / `route` |
| `hire_date` | required date |
| `hire_time` | required |
| `return_date` | optional date `after_or_equal:hire_date` |
| `return_time` | optional |

Distance resolution priority:
1. Explicit `distance_km` if provided.
2. `routed_distance_km` when `distance_mode = route` (validated to be plausible: between 0.72× and 14× the straight-line Haversine distance, or within +250 km of it; otherwise rejected).
3. Haversine straight-line distance between pickup and dropoff coordinates (`SpecialHirePricing::calculateDistance`, km, 2 decimals).

If none available → 404/400 "Distance is required. Provide either coordinates or distance_km." If pricing not set → 400. If the coaster has a hire-schedule conflict for `hire_date .. return_date ?? hire_date` → 422 "This vehicle is not available for the selected hire dates."

Pricing formula (`SpecialHirePricing::calculatePrice($distanceKm, $hireDate, $hireTime)`):

```
billable_km   = max(distance_km, min_km)
km_amount     = billable_km * price_per_km

surcharge_percent = 0
if dayOfWeek(hire_date) in (Saturday, Sunday): surcharge_percent += weekend_surcharge_percent   // label "Weekend"
if hour(hire_time) >= 18 or hour(hire_time) < 6: surcharge_percent += night_surcharge_percent    // label "Night"
// surcharges are cumulative

surcharge_amount = km_amount * surcharge_percent / 100
total_amount     = km_amount + surcharge_amount
```

> `base_price` is stored on the pricing row (default 100000) but **is not charged** — `calculatePrice` returns `base_price = 0` "for backward compatibility; no base price". Defaults in the schema: `price_per_km = 2500`, `min_km = 10`, `weekend_surcharge_percent = 15`, `night_surcharge_percent = 20`; each coaster can override.

Response `data`:

```json
{
  "distance_km": 42.5,
  "billable_km": 42.5,
  "breakdown": {
    "base_price": 0,
    "price_per_km": 2500,
    "km_amount": 106250,
    "surcharge_percent": 35,
    "surcharge_labels": ["Weekend", "Night"],
    "surcharge_amount": 37187.5
  },
  "base_price": 0,
  "price_per_km": 2500,
  "km_amount": 106250,
  "surcharge_percent": 35,
  "surcharge_labels": ["Weekend", "Night"],
  "surcharge_amount": 37187.5,
  "total_amount": 143437.5,
  "platform_commission_percent": 10,
  "platform_commission_amount": 14343.75
}
```

(Commission keys come from `previewPlatformCommission()` — percent is the owner's `special_hire_platform_percent`; numbers above are illustrative. Commission is informational for the customer — the customer always pays `total_amount`.)

The existing Flutter app computes the straight-line distance locally (geo_math) and/or road distance via OSRM, then calls `calculate-price` with `distance_km` / `routed_distance_km`; keep the server's `total_amount` as authoritative and send it back in `prepare-payment` / `createBooking`.

---

## 5. Booking — two flows

### 5.1 Pay-first flow (current / recommended): payment intent → paid order

Step 1 — `POST /api/special-hire/customer/bookings/prepare-payment`

Request:

| Field | Rules |
|---|---|
| `coaster_id` | required, exists |
| `pickup_location`, `dropoff_location` | required string ≤ 255 |
| `pickup_latitude/longitude`, `dropoff_latitude/longitude` | optional numeric |
| `hire_date` | required date `>= today` |
| `hire_time` | required |
| `return_date` | optional date `after_or_equal:hire_date` |
| `return_time` | optional |
| `passengers_count` | required integer ≥ 1 |
| `purpose` | optional ≤ 255 |
| `notes` | optional |
| `phone` | required string ≤ 20 (mobile-money number) |
| `total_amount` | required numeric ≥ 0 (from `calculate-price`) |
| `distance_km` | required numeric ≥ 0 (from `calculate-price`) |

Validations: coaster exists, has pricing, no hire-schedule conflict for the window (422), required fields (422).

Behaviour:
- Creates `special_hire_payment_intents` row: `customer_user_id`, `coaster_id`, `payload` (all booking fields above + `total_amount` + `customer_phone`), `amount = total_amount`, `phone`, `status = 'pending'`, `expires_at = now + 45 min`.
- If `settings.test_mode` is on: auto-finalises immediately and returns the created order (with `hire_next_step`).
- Otherwise sends a ClickPesa USSD push (`SpecialHireOrderPaymentService::initiateIntentUssd`, reference `SHPAY{intentId}T{rand}`) to `phone`.

Response `data`:

```json
{
  "intent_id": 57,
  "order_reference": "SHPAY57T20261219093012",
  "amount": 143437.5,
  "clickpesa": { "...": "gateway response (USSD push / message)" },
  "expires_at": "2026-12-19T10:15:00+03:00"
}
```

Step 2 — customer approves the USSD prompt, then the app polls
`POST /api/special-hire/customer/bookings/payment-intents/{intentId}/sync` (optional body `reference` to verify a specific ClickPesa reference; defaults to the intent's stored `clickpesa_ref`)

Behaviour (`syncIntentPayment`):
- Intent must belong to the customer (404 "Payment session not found").
- If already `consumed` → returns the linked order (`success: true`, `data` = order with `hire_next_step`).
- If expired (`isExpired`) → `400 "Payment session expired. Start payment again."`
- No ClickPesa reference → `422 "No payment reference to check"`.
- Verifies via `ClickPesaController::verifyTransaction($ref)`.
- Not yet paid → `400` `{success:false, message, data:{intent_id}}` (e.g. "Payment is still processing. Approve on your phone if prompted, then tap Sync again." or "Could not verify with ClickPesa yet. Try again shortly. …").
- Paid → `finalizePaidIntent`: creates `special_hire_orders` row with `payment_status = 'paid'`, `order_status = 'confirmed'`, `deposit_amount = total_amount`, `balance_amount = 0`, `deposit_paid_at = now`, `owner_accepted_at = now`, `payment_method = 'clickpesa'`, commission recorded to the admin wallet, driver notified via SMS + FCM (`type: hire_request`, driver app `bushire_driver`), customer confirmation SMS. Marks intent `consumed` with `paid_at`.
- Success response: `{success:true, message:"Payment confirmed. Hire saved.", data: {<order fields>, hire_next_step}}`.

> The order is **not created** until payment succeeds — the customer never holds an unpaid hire in this flow.

### 5.2 Legacy flow: create pending order → pay deposit / balance

`POST /api/special-hire/customer/bookings` (`createBooking`): same booking fields as prepare-payment, plus `phone` or `contact` optional (falls back to user's profile phone), optional `discount_code` (validated through `DiscountService::applyToSpecialHireTotal`; result stored as `discount_code, discount_amount, total_before_discount`). Creates an order with `payment_status = 'pending'`, `order_status = 'pending'`, `deposit_amount = total_amount`, `balance_amount = 0` (`ensureUpfrontDepositPayment`), notifies driver, returns `201` `{order, hire_next_step}`. There is no unpaid-order step in the current web customer UI; the pay-first flow replaces it.

Post-creation payment endpoints (used by the app's `payments` feature when an order is in a payable step):

| Method | Path | Body | Behaviour |
|---|---|---|---|
| POST | `/api/special-hire/customer/bookings/{id}/pay-deposit` | `phone` | Only when `hire_next_step === 'pay_deposit'` (else 400). Initiates ClickPesa USSD (`SHDEP{id}T{rand}`), stores `clickpesa_deposit_ref`. |
| POST | `/api/special-hire/customer/bookings/{id}/pay-balance` | `phone` | Only when `hire_next_step === 'pay_balance'` (else 400). Initiates USD push (`SHBAL{id}T{rand}`), stores `clickpesa_balance_ref`. |
| POST | `/api/special-hire/customer/bookings/{id}/sync-payment` | `reference?` | Picks deposit or balance reference by `hire_next_step`; verifies with ClickPesa; on paid calls `confirmFromVerifiedReference` (sets `deposit_paid_at`/`balance_paid_at`, `payment_status = 'paid'`, `order_status` accordingly, commission, notifications). |
| POST | `/api/special-hire/customer/bookings/{id}/passengers` | `seat_names` — array of exactly `passengers_count` names | Only when `hire_next_step === 'enter_passengers'`; stores `passenger_seats` JSON. |

### 5.3 `hire_next_step` state machine (`SpecialHireOrder::customerHireNextStep()`)

| Value | Meaning | Client action |
|---|---|---|
| `pay_deposit` | Order exists, deposit unpaid | Call `pay-deposit`, then poll/sync |
| `wait_owner` | Deposit paid, waiting for owner/driver acceptance | Show "waiting for confirmation" |
| `pay_balance` | Owner accepted, balance due | Call `pay-balance`, then sync |
| `enter_passengers` | Ready for passenger manifest | Collect `seat_names` and POST `/passengers` |
| `done` | Completed flow (paid/confirmed or finished) | Show trip details |
| `legacy_pending` | Legacy pending order in an intermediate state | Show status + payable actions |

In the pay-first flow a newly paid order is already `confirmed` / `paid` with `deposit_paid_at` and `owner_accepted_at` set, so `hire_next_step` resolves to the passenger/done side of the machine.

### 5.4 Order fields returned

`id, order_code` (`SH-YYYYMMDD-NNN`), `user_id` (owner), `customer_user_id`, `coaster_id`, `customer_name, customer_phone, customer_email`, `pickup_location, pickup_latitude, pickup_longitude, dropoff_location, dropoff_latitude, dropoff_longitude`, `hire_date, hire_time, return_date, return_time`, `purpose`, `passengers_count`, `distance_km`, `base_price, price_per_km, km_amount, surcharge_percent, surcharge_amount, total_amount`, `discount_code, discount_amount, total_before_discount`, `deposit_amount, balance_amount, deposit_paid_at, balance_paid_at, owner_accepted_at`, `passenger_seats`, `clickpesa_deposit_ref, clickpesa_balance_ref`, `platform_commission_percent, platform_commission_amount`, `payment_method`, `payment_status`, `order_status`, `notes`, timestamps, `hire_next_step`, and (on detail/list with coaster) `coaster` summary.

- `payment_status`: `pending | paid | refunded | refund_pending`
- `order_status`: `pending | confirmed | in_progress | completed | cancelled`

Paid order includes platform commission to admin wallet; owner net = `total_amount − platform_commission_amount` (`operatorNetAmount()`).

---

## 6. Orders list, detail, and actions (all scoped to `customer_user_id`)

| Method | Path | Body / Query | Notes |
|---|---|---|---|
| GET | `/api/special-hire/customer/bookings` | `status?`, `per_page?` (default 15) | Own orders, ordered `hire_date desc, hire_time desc`, with coaster; each includes `hire_next_step`. `status` filters by `order_status`. |
| GET | `/api/special-hire/customer/bookings/{id}` | — | 404 unless own order |
| GET | `/api/special-hire/customer/bookings/{id}/track` | — | `{order_id, order_code, order_status, coaster:{id, name, plate_number, latitude, longitude, last_location_update}}` — live location comes from the driver app (`updateLocation`) |
| POST | `/api/special-hire/customer/bookings/{id}/cancel` | — | 400 if `completed`, already `cancelled`, or `balance_paid_at` is set (cannot cancel after full payment). Sets `order_status = cancelled`; if the coaster was `on_hire` it is returned to `available`. |
| POST | `/api/special-hire/customer/bookings/{id}/reorder` | — | Returns prefill fields for a new booking (`SpecialHireCustomerActionsService::reorderPrefill`) based on this order |
| POST | `/api/special-hire/customer/bookings/{id}/transfer` | `coaster_id` | Target must be an available coaster, different from current; order not completed/cancelled; updates `coaster_id` (+ owner `user_id`) |
| POST | `/api/special-hire/customer/bookings/{id}/refund-request` | `reason`, `phone`, `bank?`, `bank_account?` | Only orders with `payment_status = paid` or deposit/balance paid; not already `refunded`/`refund_pending`. Sets `payment_status = 'refund_pending'` and appends notes with reason/contact. |
| GET | `/api/special-hire/customer/bookings/{id}/receipt.pdf` | — | PDF attachment (`print.special_hire_customer_receipt`, filename `special_hire_receipt_{order_code}.pdf`). Allowed when `payment_status IN (paid, refund_pending)` or deposit/balance paid (`canDownloadReceipt`). |
| GET | `/api/special-hire/customer/bookings/{id}/receipt` | `?disposition=inline|attachment` | Same receipt as HTML/PDF response |

---

## 7. Client flow (as implemented in `mobile/bushire_customer`)

```
Splash → token check (/profile or /api/auth/user)
Auth: login / register (name, email, phone, password)
Home: public or customer coasters (date selection for availability) → coaster detail (map, pricing, driver)
Quote: pick pickup/dropoff on map → distance (Haversine / OSRM) → POST /calculate-price → review breakdown
Book (pay-first):
  POST /bookings/prepare-payment  →  poll POST /bookings/payment-intents/{id}/sync
  (paid) → order created (paid/confirmed) → trip detail → passengers if requested → receipt
Trips: GET /bookings → detail → track / reorder / transfer / refund-request / cancel / receipt.pdf
Profile: GET/PUT /profile → logout
```

Geo helpers in the app: `nominatim` (place search), `osrm` (road distance), `geo_math` (Haversine fallback). Send `distance_km` and `routed_distance_km` with `distance_mode: route` when OSRM succeeds; otherwise `distance_mode: straight`.

---

## 8. Difference from older documentation

- Base URL is `https://ticket.hisgc.net`, not `ticket.hisgc.co.tz`.
- Payment is **not** "handled separately" anymore: `prepare-payment` + `payment-intents/{id}/sync` (pay-first) is current; `createBooking` + `pay-deposit`/`pay-balance`/`sync-payment` remains available as the legacy two-step flow.
- Order creation in the pay-first flow happens **after** ClickPesa confirms; `order_status=confirmed`, `payment_status=paid`, `deposit_paid_at` and `owner_accepted_at` are set immediately.
- `base_price` is returned as `0` and is not part of the formula; pricing = `max(distance, min_km) × price_per_km` + cumulative weekend/night surcharge.
- Coaster listing now includes driver info, availability flags for requested dates, live coordinates, and `image_url`. `status = maintenance` coasters are excluded.
- New actions: `track`, `reorder`, `transfer`, `refund-request`, `receipt.pdf`, `receipt`, `passengers`, `sync-payment`, `logout`.
