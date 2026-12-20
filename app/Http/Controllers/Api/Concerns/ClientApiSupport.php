<?php

namespace App\Http\Controllers\Api\Concerns;

use App\Models\Booking;
use App\Models\bus;
use App\Models\route;
use App\Models\Schedule;
use App\Models\Setting;
use App\Models\TempWallet;
use App\Models\User;
use App\Services\DiscountService;
use App\Services\ExcessLuggageService;
use App\Services\FareFormulaService;
use App\Services\RouteSearchService;
use Carbon\Carbon;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;
use Laravel\Sanctum\PersonalAccessToken;

trait ClientApiSupport
{
    protected function ok($data = [], ?string $message = null, int $status = 200): JsonResponse
    {
        $payload = ['success' => true, 'data' => $data];
        if ($message !== null && $message !== '') {
            $payload['message'] = $message;
        }

        return response()->json($payload, $status);
    }

    protected function fail(string $message, int $status = 422, array $errors = []): JsonResponse
    {
        $payload = ['success' => false, 'message' => $message];
        if (!empty($errors)) {
            $payload['errors'] = $errors;
        }

        return response()->json($payload, $status);
    }

    protected function validationFail($validator): JsonResponse
    {
        $errors = $validator->errors()->toArray();
        $first = $validator->errors()->first();

        return $this->fail($first ?: 'Validation error', 422, $errors);
    }

    /**
     * Resolve the authenticated customer from the bearer token (API routes do not
     * always run the Sanctum guard on public endpoints).
     */
    protected function resolveUser(Request $request): ?User
    {
        try {
            $bearer = $request->bearerToken();
            if (!$bearer) {
                return null;
            }
            $token = PersonalAccessToken::findToken($bearer);
            if (!$token || !$token->tokenable instanceof User) {
                return null;
            }
            if ($token->expires_at && Carbon::parse($token->expires_at)->isPast()) {
                return null;
            }
            $user = $token->tokenable;
            if (method_exists($user, 'isActive') && !$user->isActive()) {
                return null;
            }

            return $user;
        } catch (\Throwable $e) {
            return null;
        }
    }

    protected function guestToken(Request $request): ?string
    {
        $token = trim((string) $request->header('X-Guest-Token', ''));
        if ($token === '' || strlen($token) > 128) {
            return null;
        }

        return $token;
    }

    protected function lookupTokenHeader(Request $request): ?string
    {
        $token = trim((string) $request->header('X-Guest-Lookup', ''));
        if ($token === '' || strlen($token) > 128) {
            return null;
        }

        return $token;
    }

    protected function lookupAllowedIds(Request $request): array
    {
        $token = $this->lookupTokenHeader($request);
        if (!$token) {
            return [];
        }
        $entry = Cache::get('client:lookup:' . $token);
        if (!is_array($entry)) {
            return [];
        }

        return array_values(array_map('intval', $entry['booking_ids'] ?? []));
    }

    protected function guestAllowedIds(Request $request): array
    {
        $token = $this->guestToken($request);
        if (!$token) {
            return [];
        }
        $entry = Cache::get('client:guest:' . $token);
        if (!is_array($entry)) {
            return [];
        }

        return array_values(array_map('intval', $entry['booking_ids'] ?? []));
    }

    /**
     * @return array{lookup_token: string, expires_at: string}
     */
    protected function issueLookupToken(array $bookingIds): array
    {
        $token = Str::random(64);
        $expiresAt = now()->addDay();
        Cache::put('client:lookup:' . $token, [
            'booking_ids' => array_values(array_unique(array_map('intval', $bookingIds))),
            'expires_at' => $expiresAt->getTimestamp(),
        ], 86400);

        return [
            'lookup_token' => $token,
            'expires_at' => $expiresAt->toIso8601String(),
        ];
    }

    protected function rememberGuestBooking(Request $request, int $bookingId): void
    {
        $token = $this->guestToken($request);
        if (!$token) {
            return;
        }
        $key = 'client:guest:' . $token;
        $entry = Cache::get($key);
        $ids = is_array($entry) ? array_values(array_map('intval', $entry['booking_ids'] ?? [])) : [];
        if (!in_array($bookingId, $ids, true)) {
            $ids[] = $bookingId;
            Cache::put($key, ['booking_ids' => $ids], 7 * 86400);
        }
    }

    protected function authorizeBooking(Request $request, Booking $booking): bool
    {
        $user = $this->resolveUser($request);
        if ($user && $booking->user_id !== null && (int) $booking->user_id === (int) $user->id) {
            return true;
        }
        $id = (int) $booking->id;
        if (in_array($id, $this->lookupAllowedIds($request), true)) {
            return true;
        }
        if (in_array($id, $this->guestAllowedIds($request), true)) {
            return true;
        }

        return false;
    }

    protected function draftKey(string $draftId): string
    {
        return 'client:draft:' . $draftId;
    }

    protected function draftIsOwned(array $draft, Request $request, ?User $user = null): bool
    {
        $user = $user ?? $this->resolveUser($request);
        if (!empty($draft['user_id'])) {
            return $user && (int) $user->id === (int) $draft['user_id'];
        }
        $guestToken = $this->guestToken($request);
        $draftGuest = $draft['guest_token'] ?? null;
        if ($draftGuest) {
            return $guestToken !== null && hash_equals((string) $draftGuest, $guestToken);
        }

        return true;
    }

    protected function findDraft(Request $request, string $draftId, ?User $user = null): ?array
    {
        $draft = Cache::get($this->draftKey($draftId));
        if (!is_array($draft)) {
            return null;
        }
        if (!$this->draftIsOwned($draft, $request, $user)) {
            return null;
        }

        return $draft;
    }

    protected function putDraft(array $draft): void
    {
        Cache::put($this->draftKey((string) $draft['draft_id']), $draft, 86400);
    }

    protected function forgetDraft(string $draftId): void
    {
        Cache::forget($this->draftKey($draftId));
    }

    /**
     * @return array{bus: ?bus, schedule: ?Schedule, route: ?route}
     */
    protected function draftResources(array $draft): array
    {
        $bus = bus::with(['busname', 'campany', 'route.via', 'route.points.city'])->find($draft['bus_id'] ?? 0);
        $schedule = Schedule::with(['route.via', 'route.points.city'])->find($draft['schedule_id'] ?? 0);
        $route = $schedule?->route ?: $bus?->route;
        if (!$route && !empty($draft['route_id'])) {
            $route = route::with(['via', 'points.city'])->find($draft['route_id']);
        }
        if ($route) {
            $route->loadMissing(['via', 'points.city']);
        }

        return ['bus' => $bus, 'schedule' => $schedule, 'route' => $route];
    }

    protected function bookedSeatsForDraft(array $draft, array $statuses = ['Paid', 'Reserved', 'resaved'], array $excludeIds = []): array
    {
        $resources = $this->draftResources($draft);
        $schedule = $resources['schedule'];
        $route = $resources['route'];
        if (!$schedule) {
            return [];
        }
        $preloaded = null;
        if (!empty($excludeIds)) {
            $preloaded = Booking::with('schedule:id,from,to')
                ->where('bus_id', (int) $draft['bus_id'])
                ->where('travel_date', (string) $draft['travel_date'])
                ->whereIn('payment_status', $statuses)
                ->whereNotIn('id', array_map('intval', $excludeIds))
                ->get([
                    'id', 'seat', 'pickup_point', 'dropping_point', 'search_from', 'search_to',
                    'schedule_id', 'travel_date', 'payment_status',
                ]);
        }

        return app(RouteSearchService::class)->bookedSeatsForSegment(
            (int) $draft['bus_id'],
            (string) $draft['travel_date'],
            $schedule,
            $route,
            $draft['search_from'] ?? null,
            $draft['search_to'] ?? null,
            $statuses,
            $preloaded
        );
    }

    protected function seatLabelsFromBus(?string $raw, int $totalSeats = 40): array
    {
        $raw = trim((string) $raw);
        if ($raw === '') {
            return $this->fallbackSeatLabels($totalSeats);
        }
        $decoded = json_decode($raw, true);
        if (!is_array($decoded) || empty($decoded)) {
            return $this->fallbackSeatLabels($totalSeats);
        }
        $labels = $this->extractSeatLabels($decoded, $totalSeats);
        if (empty($labels)) {
            return $this->fallbackSeatLabels($totalSeats);
        }

        return array_values(array_unique($labels));
    }

    protected function isListArray(array $arr): bool
    {
        if ($arr === []) {
            return true;
        }

        return array_keys($arr) === range(0, count($arr) - 1);
    }

    protected function extractSeatLabels(array $decoded, int $totalSeats): array
    {
        if (isset($decoded['layout']) && is_array($decoded['layout'])) {
            return $this->extractSeatLabels($decoded['layout'], $totalSeats);
        }

        $isList = $this->isListArray($decoded);
        if (!$isList) {
            $rows = (int) ($decoded['rows'] ?? 0);
            $cols = (int) ($decoded['cols'] ?? 0);
            if ($rows > 0 && $cols > 0) {
                $aisles = [];
                foreach ((array) ($decoded['aisles'] ?? []) as $a) {
                    if (is_array($a)) {
                        $aisles[((int) ($a['row'] ?? 0)) . '-' . ((int) ($a['col'] ?? 0))] = true;
                    }
                }
                $seatMap = [];
                foreach ((array) ($decoded['seats'] ?? []) as $s) {
                    if (!is_array($s)) {
                        continue;
                    }
                    $r = (int) ($s['row'] ?? 0);
                    $c = (int) ($s['col'] ?? 0);
                    $label = trim((string) ($s['label'] ?? ($s['name'] ?? ($s['seat'] ?? ''))));
                    if ($r > 0 && $c > 0 && $label !== '') {
                        $seatMap[$r . '-' . $c] = $label;
                    }
                }
                if (empty($seatMap) && empty($aisles)) {
                    return $this->fallbackSeatLabels($totalSeats > 0 ? $totalSeats : ($rows * $cols));
                }
                $maxRow = $rows;
                $maxCol = $cols;
                foreach ((array) ($decoded['seats'] ?? []) as $s) {
                    if (is_array($s)) {
                        $maxRow = max($maxRow, (int) ($s['row'] ?? 0));
                        $maxCol = max($maxCol, (int) ($s['col'] ?? 0));
                    }
                }
                $labels = [];
                for ($r = 1; $r <= $maxRow; $r++) {
                    for ($c = 1; $c <= $maxCol; $c++) {
                        $key = $r . '-' . $c;
                        if (!empty($seatMap[$key])) {
                            $labels[] = $seatMap[$key];
                        }
                    }
                }

                return $labels;
            }

            return [];
        }

        // Row-grid list: [[label|null, ...], ...] — mirrors Flutter SeatLayout.parse.
        $labels = [];
        $maxCols = 0;
        foreach ($decoded as $row) {
            if (!is_array($row) || !$this->isListArray($row)) {
                continue;
            }
            $maxCols = max($maxCols, count($row));
            foreach ($row as $cell) {
                if ($cell === null) {
                    continue;
                }
                $label = trim((string) $cell);
                if ($label !== '') {
                    $labels[] = $label;
                }
            }
        }

        return $maxCols > 0 ? $labels : [];
    }

    protected function fallbackSeatLabels(int $totalSeats): array
    {
        $total = $totalSeats > 0 ? $totalSeats : 40;
        $rowCount = (int) max(1, min(100, (int) ceil($total / 4)));
        $labels = [];
        $made = 0;
        for ($r = 1; $r <= $rowCount && $made < $total; $r++) {
            $letter = chr(65 + (($r - 1) % 26));
            $remain = $total - $made;
            $n = 1;
            $left = $remain >= 2 ? 2 : $remain;
            for ($i = 0; $i < $left; $i++) {
                $labels[] = $letter . ($n++);
            }
            $made += $left;
            $right = max(0, min(2, $remain - $left));
            for ($i = 0; $i < $right; $i++) {
                $labels[] = $letter . ($n++);
            }
            $made += $right;
        }

        return $labels;
    }

    /**
     * @return array{boarding: array<int, array{point: string, amount: float}>, dropping: array<int, array{point: string, amount: float}>}
     */
    protected function pointsPayload(?Schedule $schedule, ?route $route): array
    {
        $search = app(RouteSearchService::class);
        $boarding = [];
        $dropping = [];
        if (!$schedule) {
            return ['boarding' => $boarding, 'dropping' => $dropping];
        }

        $from = trim((string) ($schedule->from ?: ($route?->from ?? '')));
        $to = trim((string) ($schedule->to ?: ($route?->to ?? '')));
        $viaCities = $search->parseViaCities($route?->via?->name ?? '');
        if ($search->isReturnDirection($schedule, $route)) {
            $viaCities = array_reverse($viaCities);
        }

        $points = with_route_endpoint_points(
            $search->directionPoints($schedule, $route),
            $from !== '' ? $from : null,
            $to !== '' ? $to : null,
            (float) ($route?->price ?? 0),
            $viaCities
        );

        foreach ($points as $point) {
            $name = $search->pointDisplayName($point);
            if ($name === '') {
                continue;
            }
            $entry = ['point' => $name, 'amount' => (float) ($point->amount ?? 0)];
            $mode = (int) ($point->point_mode ?? 0);
            if ($mode === 1) {
                $boarding[] = $entry;
            } elseif ($mode === 2) {
                $dropping[] = $entry;
            }
        }

        return ['boarding' => $boarding, 'dropping' => $dropping];
    }

    protected function normalizeQuoteInput(array $data, array $seats, ?array $existingPassengers = null): array
    {
        $seatCount = max(1, count($seats));
        $rawPassengers = $data['passengers'] ?? $existingPassengers ?? [];
        if (!is_array($rawPassengers)) {
            $rawPassengers = [];
        }
        $rawPassengers = array_values($rawPassengers);
        $passengers = [];
        for ($i = 0; $i < count($seats); $i++) {
            $p = isset($rawPassengers[$i]) && is_array($rawPassengers[$i]) ? $rawPassengers[$i] : [];
            $age = $p['age'] ?? null;
            $passengers[] = [
                'seat' => (string) $seats[$i],
                'name' => trim((string) ($p['name'] ?? '')),
                'phone' => trim((string) ($p['phone'] ?? '')),
                'age_group' => (string) ($p['age_group'] ?? 'adult'),
                'infant_child' => !empty($p['infant_child']) ? 1 : 0,
                'gender' => isset($p['gender']) && trim((string) $p['gender']) !== '' ? trim((string) $p['gender']) : null,
                'age' => is_numeric($age) ? (int) $age : null,
                'category' => isset($p['category']) && trim((string) $p['category']) !== '' ? trim((string) $p['category']) : null,
            ];
        }
        if (count($passengers) > $seatCount) {
            $passengers = array_slice($passengers, 0, $seatCount);
        }

        $insuranceRaw = $data['Insurance'] ?? $data['insurance'] ?? 0;
        $insurance = filter_var($insuranceRaw, FILTER_VALIDATE_BOOLEAN) || (int) $insuranceRaw === 1;
        $type = strtolower(trim((string) ($data['type'] ?? $data['insurance_type'] ?? 'local')));
        if (!in_array($type, ['local', 'foreign'], true)) {
            $type = 'local';
        }
        $insuranceDate = $data['insuranceDate'] ?? $data['insurance_date'] ?? null;
        $insuranceDate = is_string($insuranceDate) ? trim($insuranceDate) : $insuranceDate;
        if ($insuranceDate === '') {
            $insuranceDate = null;
        }

        $luggageRaw = $data['excess_luggage'] ?? $data['has_excess_luggage'] ?? 0;
        $excessLuggage = filter_var($luggageRaw, FILTER_VALIDATE_BOOLEAN) || (int) $luggageRaw === 1;
        $weight = $data['estimated_weight'] ?? null;
        $estimatedWeight = is_numeric($weight) ? (float) $weight : null;
        $description = $data['excess_luggage_description'] ?? null;
        $description = is_string($description) && trim($description) !== '' ? trim($description) : null;

        $discount = trim((string) ($data['discount'] ?? ($data['discount_code'] ?? '')));
        $walletRaw = $data['wallet_apply'] ?? ($data['apply_wallet'] ?? false);
        $walletApply = filter_var($walletRaw, FILTER_VALIDATE_BOOLEAN) || (int) $walletRaw === 1;

        return [
            'passengers' => $passengers,
            'Insurance' => $insurance,
            'insurance_type' => $type,
            'insuranceDate' => $insuranceDate,
            'excess_luggage' => $excessLuggage,
            'estimated_weight' => $estimatedWeight,
            'excess_luggage_description' => $description,
            'discount' => $discount,
            'wallet_apply' => $walletApply,
        ];
    }

    /**
     * Compute a checkout quote for a draft. Throws InvalidArgumentException with a
     * user-facing message for validation/coupon/insurance/luggage problems.
     */
    protected function computeQuote(array $draft, array $input, ?User $user, ?float $walletBalanceOverride = null): array
    {
        $seats = array_values(array_map('strval', (array) ($draft['seats'] ?? [])));
        $seatCount = count($seats);
        if ($seatCount < 1) {
            throw new \InvalidArgumentException('Select seats first.');
        }

        $setting = Setting::first();
        $segmentPrice = (float) ($draft['segment_price'] ?? 0);
        $fareBase = round($segmentPrice * $seatCount, 2);

        $eligible = booking_insurance_eligible([
            'route_distance' => (float) ($draft['route_distance'] ?? 0),
            'travel_date' => (string) ($draft['travel_date'] ?? ''),
        ]);

        $wantInsurance = !empty($input['Insurance']);
        $insuranceAmount = 0.0;
        $insuranceDate = $input['insuranceDate'] ?? null;
        if ($wantInsurance) {
            if (!$eligible) {
                throw new \InvalidArgumentException('Insurance is not available for this trip.');
            }
            if (empty($insuranceDate)) {
                throw new \InvalidArgumentException('Insurance start date is required.');
            }
            try {
                $travelDay = Carbon::parse((string) $draft['travel_date'])->startOfDay();
                $insDay = Carbon::parse((string) $insuranceDate)->startOfDay();
            } catch (\Throwable $e) {
                throw new \InvalidArgumentException('Invalid insurance date.');
            }
            $days = (int) abs($travelDay->diffInDays($insDay)) + 1;
            $type = strtolower((string) ($input['insurance_type'] ?? 'local'));
            $rate = $type === 'foreign'
                ? (float) ($setting->international ?? 0)
                : (float) ($setting->local ?? 0);
            $insuranceAmount = round($rate * max(1, $days), 2);
        } else {
            $insuranceDate = null;
        }

        $wantLuggage = !empty($input['excess_luggage']);
        $weightRaw = $input['estimated_weight'] ?? null;
        $weight = is_numeric($weightRaw) ? (float) $weightRaw : 0.0;
        if ($wantLuggage && $weight <= 0) {
            throw new \InvalidArgumentException('Estimated luggage weight is required.');
        }
        $luggageFee = $wantLuggage
            ? (float) app(ExcessLuggageService::class)->computeBookingFee(true, $weight, $setting)
            : 0.0;
        $luggageFee = round($luggageFee, 2);

        $discountCode = trim((string) ($input['discount'] ?? ''));
        $applied = app(DiscountService::class)->applyToBookingCheckout(
            $discountCode !== '' ? $discountCode : null,
            $fareBase,
            $insuranceAmount,
            $luggageFee,
            0
        );
        if (empty($applied['ok'])) {
            throw new \InvalidArgumentException((string) ($applied['message'] ?? 'Invalid coupon code.'));
        }
        $fare = round((float) $applied['fare'], 2);
        $luggageFee = round((float) $applied['luggage_fee'], 2);
        $discountAmount = round((float) $applied['discount_amount'], 2);

        $serviceFee = round(
            (float) app(FareFormulaService::class)->calculateTravellerServiceFee($fare, $setting, $seatCount),
            2
        );

        $totalBeforeWallet = round($fare + $serviceFee + $insuranceAmount + $luggageFee, 2);

        $walletBalance = 0.0;
        $walletAvailable = 0.0;
        $isCustomer = $user && strtolower((string) $user->role) === 'customer';
        if ($isCustomer) {
            $walletBalance = round((float) (TempWallet::where('user_id', $user->id)->value('amount') ?? 0), 2);
            $walletAvailable = $walletBalanceOverride !== null
                ? max(0.0, min($walletBalance, $walletBalanceOverride))
                : $walletBalance;
        }

        $walletApplied = 0.0;
        if ($isCustomer && !empty($input['wallet_apply']) && $walletAvailable > 0) {
            $walletApplied = round(min($walletAvailable, $totalBeforeWallet), 2);
        }
        $payableTotal = round(max(0, $totalBeforeWallet - $walletApplied), 2);

        $passengers = is_array($input['passengers'] ?? null) ? array_values($input['passengers']) : [];
        $perSeat = [];
        for ($i = 0; $i < $seatCount; $i++) {
            $p = $passengers[$i] ?? [];
            $perSeat[] = [
                'seat' => (string) $seats[$i],
                'passenger_name' => (string) ($p['name'] ?? ''),
                'fare' => $this->splitShare($fare, $seatCount, $i),
                'service_fee' => $this->splitShare($serviceFee, $seatCount, $i),
                'luggage_fee' => $this->splitShare($luggageFee, $seatCount, $i),
                'insurance' => $this->splitShare($insuranceAmount, $seatCount, $i),
                'discount' => $this->splitShare($discountAmount, $seatCount, $i),
                'total' => $this->splitShare($totalBeforeWallet, $seatCount, $i),
            ];
        }

        return [
            'draft_id' => (string) ($draft['draft_id'] ?? ''),
            'breakdown' => [
                'fare' => $fare,
                'service_fee' => $serviceFee,
                'insurance_amount' => $insuranceAmount,
                'insurance_eligible' => $eligible,
                'luggage_fee' => $luggageFee,
                'discount_code' => $discountCode !== '' ? $discountCode : null,
                'discount_amount' => $discountAmount,
                'wallet_balance' => $walletBalance,
                'wallet_applied' => $walletApplied,
                'payable_total' => $payableTotal,
            ],
            'per_seat' => $perSeat,
            'warnings' => [],
            '_insurance_date' => $insuranceDate,
        ];
    }

    protected function splitShare(float $total, int $count, int $index): float
    {
        $count = max(1, $count);
        if ($count === 1) {
            return round($total, 2);
        }
        $cents = (int) round($total * 100);
        $base = intdiv($cents, $count);
        $remainder = $cents % $count;
        $share = $base + ($index < $remainder ? 1 : 0);

        return round($share / 100, 2);
    }

    protected function generateBookingCode(): string
    {
        for ($attempt = 0; $attempt < 25; $attempt++) {
            $letters = chr(random_int(65, 90)) . chr(random_int(65, 90));
            $digits = '';
            for ($i = 0; $i < 8; $i++) {
                $digits .= (string) random_int(0, 9);
            }
            $code = $letters . $digits;
            if (!Booking::where('booking_code', $code)->exists()) {
                return $code;
            }
        }

        return strtoupper(Str::random(10));
    }

    /**
     * Create a booking row from a draft + computed quote.
     *
     * @param  array{phone: string, email: ?string}  $contact
     */
    protected function createBookingFromDraft(
        array $draft,
        array $quote,
        array $quoteInput,
        array $contact,
        ?User $user,
        ?string $method,
        bool $isResave
    ): Booking {
        $resources = $this->draftResources($draft);
        $bus = $resources['bus'];
        if (!$bus) {
            throw new \RuntimeException('Bus not found.');
        }
        $breakdown = $quote['breakdown'];
        $passengers = is_array($quoteInput['passengers'] ?? null) ? $quoteInput['passengers'] : [];
        $first = $passengers[0] ?? [];
        $seats = array_values(array_map('strval', (array) ($draft['seats'] ?? [])));
        $campanyId = $bus->campany_id ?: ($bus->campany?->id ?? ($bus->busname?->id ?? 0));
        $customerName = trim((string) ($first['name'] ?? ''));
        if ($customerName === '') {
            $customerName = $user?->name ?: 'Customer';
        }
        $ownerUserId = $user ? (int) $user->id : null;

        $bookingData = [
            'booking_code' => $this->generateBookingCode(),
            'campany_id' => (int) $campanyId,
            'bus_id' => (int) $draft['bus_id'],
            'route_id' => (int) $draft['route_id'],
            'schedule_id' => (int) $draft['schedule_id'],
            'search_from' => $draft['search_from'] ?? null,
            'search_to' => $draft['search_to'] ?? null,
            'pickup_point' => $draft['pickup_point'] ?? '',
            'boarding_location' => $draft['boarding_location'] ?? null,
            'dropping_point' => $draft['dropping_point'] ?? '',
            'alighting_location' => $draft['alighting_location'] ?? null,
            'travel_date' => (string) $draft['travel_date'],
            'seat' => implode(',', $seats),
            'amount' => round((float) $breakdown['payable_total'], 2),
            'customer_paid_total' => 0,
            'gender' => $first['gender'] ?? null,
            'age' => $first['age'] ?? null,
            'infant_child' => (int) ($first['infant_child'] ?? 0),
            'age_group' => $first['age_group'] ?? null,
            'payment_status' => $isResave ? 'resaved' : 'Unpaid',
            'resaved_until' => $isResave ? now()->addDay() : null,
            'customer_phone' => $contact['phone'],
            'customer_name' => $customerName,
            'passengers' => !empty($passengers) ? $passengers : null,
            'customer_email' => $contact['email'] ?? null,
            'user_id' => $ownerUserId,
            'bima' => ((float) $breakdown['insurance_amount'] > 0) ? 1 : 0,
            'bima_amount' => (float) $breakdown['insurance_amount'],
            'insuranceDate' => ((float) $breakdown['insurance_amount'] > 0) ? ($quote['_insurance_date'] ?? ($quoteInput['insuranceDate'] ?? null)) : null,
            'vender_id' => '',
            'discount' => $breakdown['discount_code'] ?: '',
            'discount_amount' => (float) $breakdown['discount_amount'],
            'distance' => $draft['route_distance'] ?? null,
            'busFee' => (float) $breakdown['fare'],
            'has_excess_luggage' => !empty($quoteInput['excess_luggage']) ? 1 : 0,
            'excess_luggage_fee' => (float) $breakdown['luggage_fee'],
            'excess_luggage_description' => !empty($quoteInput['excess_luggage_description']) ? $quoteInput['excess_luggage_description'] : null,
            'estimated_weight' => !empty($quoteInput['excess_luggage']) && !empty($quoteInput['estimated_weight']) ? (float) $quoteInput['estimated_weight'] : null,
            'payment_method' => $isResave ? null : $method,
        ];
        if (Schema::hasColumn('bookings', 'wallet_applied')) {
            $bookingData['wallet_applied'] = (float) $breakdown['wallet_applied'];
        }

        return Booking::create($bookingData);
    }

    /**
     * Deduct wallet credit inside an active transaction (caller wraps in DB::transaction).
     */
    protected function deductWalletCredit(int $userId, float $amount): void
    {
        if ($amount <= 0.0001) {
            return;
        }
        $wallet = TempWallet::where('user_id', $userId)->lockForUpdate()->first();
        $balance = (float) ($wallet->amount ?? 0);
        if (!$wallet || $balance + 0.0001 < $amount) {
            throw new \RuntimeException('Insufficient wallet balance.');
        }
        $wallet->update(['amount' => max(0, round($balance - $amount, 2))]);
    }
}
