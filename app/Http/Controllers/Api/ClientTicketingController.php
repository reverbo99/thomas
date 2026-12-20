<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Api\Concerns\ClientApiSupport;
use App\Http\Controllers\BookingController;
use App\Http\Controllers\ConstData;
use App\Http\Controllers\Controller;
use App\Models\AdminWallet;
use App\Models\Booking;
use App\Models\bus;
use App\Models\Campany;
use App\Models\CancelledBookings;
use App\Models\City;
use App\Models\Refund;
use App\Models\RefundPercentage;
use App\Models\route;
use App\Models\Schedule;
use App\Models\Setting;
use App\Models\TempWallet;
use App\Services\BookingTransferService;
use App\Services\ClientBookingPresenter;
use App\Services\ClientPaymentService;
use App\Services\ExcessLuggageService;
use App\Services\FareFormulaService;
use App\Services\RouteDistanceService;
use App\Services\RouteSearchService;
use Carbon\Carbon;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Validator;
use Illuminate\Support\Str;

class ClientTicketingController extends Controller
{
    use ClientApiSupport;

    // ── Reference ───────────────────────────────────────────────────────────

    public function cities(Request $request): JsonResponse
    {
        $query = City::query()->orderBy('name');
        $q = trim((string) $request->query('q', ''));
        if ($q !== '') {
            $escaped = addcslashes($q, '\\%_');
            $query->where('name', 'like', "%{$escaped}%");
        }
        $cities = $query->get(['id', 'name'])->map(fn (City $city) => [
            'id' => (int) $city->id,
            'name' => (string) $city->name,
        ])->values();

        return $this->ok($cities);
    }

    public function settings(): JsonResponse
    {
        $setting = Setting::first();
        $rates = app(FareFormulaService::class)->resolveRates($setting);
        $luggagePerKg = app(ExcessLuggageService::class)->feePerKg($setting);

        return $this->ok([
            'currency' => 'TZS',
            'locales' => ['en', 'sw'],
            'service_percentage' => (float) ($rates['service_percent'] ?? 0),
            'service_adding' => (float) ($rates['service_adding'] ?? 0),
            'excess_luggage_fee_per_kg' => (float) $luggagePerKg,
            'insurance' => [
                'eligible_above_km' => 99,
                'not_today' => true,
                'rate' => (float) ($setting->local ?? 0),
                'percentage' => (float) ($setting->local ?? 0),
                'local' => (float) ($setting->local ?? 0),
                'foreign' => (float) ($setting->international ?? 0),
            ],
            'payment_methods' => [
                'guest' => ClientPaymentService::GATEWAY_METHODS,
                'customer' => ClientPaymentService::CUSTOMER_METHODS,
            ],
            'test_mode' => Setting::isTestMode(),
            'clickpesa' => [
                'min' => (float) config('clickpesa.min_amount_tzs', 908),
                'max' => (float) config('clickpesa.max_amount_tzs', 3000000),
            ],
        ]);
    }

    public function popularRoutes(): JsonResponse
    {
        $cities = City::query()->get(['id', 'name'])->keyBy(function (City $c) {
            return strtolower(trim((string) $c->name));
        });

        $routes = route::with('bus')
            ->whereHas('bus.busname', function ($q) {
                $q->where('status', 1);
            })
            ->get();

        $grouped = [];
        foreach ($routes as $r) {
            $from = trim((string) $r->from);
            $to = trim((string) $r->to);
            if ($from === '' || $to === '') {
                continue;
            }
            $fromKey = strtolower($from);
            $toKey = strtolower($to);
            if (!$cities->has($fromKey) || !$cities->has($toKey)) {
                continue;
            }
            $key = $fromKey . '|' . $toKey;
            $price = (float) ($r->price ?? 0);
            if (!isset($grouped[$key])) {
                $grouped[$key] = [
                    'from_city' => $cities->get($fromKey),
                    'to_city' => $cities->get($toKey),
                    'price_from' => $price > 0 ? $price : null,
                    'route_count' => 0,
                    'booking_count' => 0,
                ];
            }
            $grouped[$key]['route_count']++;
            if ($price > 0) {
                $grouped[$key]['price_from'] = $grouped[$key]['price_from'] === null
                    ? $price
                    : min((float) $grouped[$key]['price_from'], $price);
            }
        }

        $bookingCounts = [];
        try {
            $rows = Booking::query()
                ->where('payment_status', 'Paid')
                ->whereNotNull('search_from')
                ->whereNotNull('search_to')
                ->selectRaw('search_from, search_to, COUNT(*) as total')
                ->groupBy('search_from', 'search_to')
                ->get();
            foreach ($rows as $row) {
                $key = strtolower(trim((string) $row->search_from)) . '|' . strtolower(trim((string) $row->search_to));
                $bookingCounts[$key] = ($bookingCounts[$key] ?? 0) + (int) $row->total;
            }
        } catch (\Throwable $e) {
            $bookingCounts = [];
        }

        $result = [];
        foreach ($grouped as $key => $entry) {
            $entry['booking_count'] = $bookingCounts[$key] ?? 0;
            $result[] = $entry;
        }

        usort($result, function ($a, $b) {
            return [$b['booking_count'], $b['route_count'], (float) ($a['price_from'] ?? 0)]
                <=> [$a['booking_count'], $a['route_count'], (float) ($b['price_from'] ?? 0)];
        });

        $out = [];
        foreach (array_slice($result, 0, 8) as $entry) {
            $out[] = [
                'from_city' => [
                    'id' => (int) $entry['from_city']->id,
                    'name' => (string) $entry['from_city']->name,
                ],
                'to_city' => [
                    'id' => (int) $entry['to_city']->id,
                    'name' => (string) $entry['to_city']->name,
                ],
                'price_from' => $entry['price_from'] !== null ? (float) $entry['price_from'] : null,
            ];
        }

        return $this->ok($out);
    }

    // ── Search & trip details ───────────────────────────────────────────────

    public function search(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'departure_city' => 'required',
            'arrival_city' => 'required',
            'departure_city_name' => 'sometimes|nullable|string|max:255',
            'arrival_city_name' => 'sometimes|nullable|string|max:255',
            'departure_date' => 'required|date|after_or_equal:today',
            'bus_class' => 'sometimes|nullable|in:any,10,20,30,40',
            'passengers' => 'sometimes|integer|min:1',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $departure = $this->resolveSearchCity(
            $request->input('departure_city'),
            $request->input('departure_city_name')
        );
        $arrival = $this->resolveSearchCity(
            $request->input('arrival_city'),
            $request->input('arrival_city_name')
        );
        if (!$departure || !$arrival) {
            $message = __('all.city_not_found') ?: 'City not found.';
            $errors = [];
            if (!$departure) {
                $errors['departure_city'] = [$message];
            }
            if (!$arrival) {
                $errors['arrival_city'] = [$message];
            }

            return $this->fail($message, 422, $errors);
        }
        $depCity = (string) $departure->name;
        $arrCity = (string) $arrival->name;
        $search = app(RouteSearchService::class);
        if ($search->cityMatches($depCity, $arrCity)) {
            return $this->fail('Departure and arrival cities must be different.', 422, [
                'arrival_city' => ['Departure and arrival cities must be different.'],
            ]);
        }
        $date = Carbon::parse((string) $request->input('departure_date'))->toDateString();
        $passengers = max(1, (int) $request->input('passengers', 1));
        $busClass = $request->input('bus_class');
        $busClass = ($busClass !== null && $busClass !== '' && $busClass !== 'any') ? (string) $busClass : null;

        $schedules = Schedule::with([
            'bus.busname',
            'bus.campany',
            'bus.route.via',
            'bus.route.points.city',
            'route.via',
            'route.points.city',
        ])
            ->where('schedule_date', $date)
            ->whereHas('bus.busname', function ($q) {
                $q->where('status', 1);
            })
            ->when($busClass, function ($q) use ($busClass) {
                $q->whereHas('bus', function ($bq) use ($busClass) {
                    $bq->where('bus_type', $busClass);
                });
            })
            ->get();

        $rows = [];
        foreach ($schedules as $schedule) {
            $bus = $schedule->bus;
            if (!$bus) {
                continue;
            }
            $route = $schedule->route ?: $bus->route;
            if (!$search->matchesSearch($schedule, $depCity, $arrCity, $route)) {
                continue;
            }
            if ($route) {
                $route->loadMissing(['via', 'points.city']);
            }
            $totalSeats = (int) ($bus->total_seats ?? 0);
            if ($totalSeats <= 0) {
                $totalSeats = (int) ($bus->busname->total_seats ?? 0);
            }
            $booked = $search->bookedSeatsForSegment(
                (int) $bus->id,
                $date,
                $schedule,
                $route,
                $depCity,
                $arrCity,
                ['Paid', 'Reserved', 'resaved']
            );
            $viaText = $route?->via?->name;
            $points = $this->pointsPayload($schedule, $route);

            $row = (object) [
                'id' => (int) $bus->id,
                'schedule' => $schedule,
                'data' => [
                    'schedule_id' => (int) $schedule->id,
                    'bus_id' => (int) $bus->id,
                    'route_id' => (int) ($route?->id ?? ($schedule->route_id ?? 0)),
                    'company_name' => (string) ($bus->busname?->name ?? $bus->campany?->name ?? ''),
                    'bus_features' => (string) ($bus->bus_features ?? ''),
                    'bus_type' => (string) ($bus->bus_type ?? ''),
                    'from' => $depCity,
                    'to' => $arrCity,
                    'via' => $search->parseViaCities($viaText),
                    'schedule_date' => (string) $schedule->schedule_date,
                    'start' => (string) $schedule->start,
                    'end' => (string) $schedule->end,
                    'segment_price' => (float) $search->resolveSegmentPrice($schedule, $route, $depCity, $arrCity),
                    'remain_seats' => max(0, $totalSeats - count($booked)),
                    'total_seats' => $totalSeats,
                    'matched_via_intermediate' => $search->isIntermediateMatch($schedule, $depCity, $arrCity),
                    'boarding_points' => $points['boarding'],
                    'dropping_points' => $points['dropping'],
                ],
            ];
            $rows[] = $row;
        }

        $rows = collect($rows)
            ->sortBy(fn ($row) => sprintf(
                '%s|%d',
                $row->schedule->start ?? '99:99',
                !empty($row->data['matched_via_intermediate']) ? 1 : 0
            ))
            ->values();

        $rows = $search->uniqueDepartures($rows);

        return $this->ok([
            'search' => [
                'departure_city' => ['id' => (int) $departure->id, 'name' => $depCity],
                'arrival_city' => ['id' => (int) $arrival->id, 'name' => $arrCity],
                'departure_date' => $date,
                'passengers' => $passengers,
            ],
            'results' => $rows->map(fn ($row) => $row->data)->values()->all(),
        ]);
    }

    /**
     * Resolve a search city from either a cities.id or a city name.
     * Clients such as rebooking may only know the route endpoint name.
     */
    private function resolveSearchCity($value, $name = null): ?City
    {
        $name = is_string($name) ? trim($name) : '';
        $raw = is_scalar($value) ? trim((string) $value) : '';

        if ($raw !== '' && ctype_digit($raw) && (int) $raw > 0) {
            $city = City::find((int) $raw);
            if ($city) {
                return $city;
            }
        }
        if ($name === '' && $raw !== '' && !is_numeric($raw)) {
            $name = $raw;
        }
        if ($name === '') {
            return null;
        }

        $city = City::whereRaw('LOWER(name) = ?', [mb_strtolower($name)])->first();
        if ($city) {
            return $city;
        }

        // Route endpoints can be spelled as local stops that are not in `cities`.
        $synthetic = new City();
        $synthetic->id = 0;
        $synthetic->name = $name;

        return $synthetic;
    }

    public function tripDetail(Request $request, $busId): JsonResponse
    {
        $validator = Validator::make($request->query(), [
            'schedule_id' => 'required|integer|exists:schedules,id',
            'travel_date' => 'required|date',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $bus = bus::with(['busname', 'campany', 'route.via', 'route.points.city'])->find((int) $busId);
        if (!$bus) {
            return $this->fail(__('all.bus_not_found') ?: 'Bus not found.', 404);
        }
        $schedule = Schedule::with(['route.via', 'route.points.city'])->find((int) $request->query('schedule_id'));
        if (!$schedule || (int) $schedule->bus_id !== (int) $bus->id) {
            return $this->fail(__('all.schedule_not_found') ?: 'Schedule not found.', 404);
        }
        $route = $schedule->route ?: $bus->route;
        if ($route) {
            $route->loadMissing(['via', 'points.city']);
        }

        $searchFrom = trim((string) $request->query('search_from', '')) ?: (string) $schedule->from;
        $searchTo = trim((string) $request->query('search_to', '')) ?: (string) $schedule->to;
        $travelDate = Carbon::parse((string) $request->query('travel_date'))->toDateString();

        $distance = (float) ($route?->distance ?? 0);
        if ($distance <= 0) {
            $resolved = RouteDistanceService::resolveForBooking(null, null, null, $route?->distance, $searchFrom, $searchTo);
            $distance = $resolved !== null ? (float) $resolved : 0.0;
        }
        $points = $this->pointsPayload($schedule, $route);
        $layout = $bus->seate_json;

        return $this->ok([
            'bus_id' => (int) $bus->id,
            'route_id' => (int) ($route?->id ?? ($schedule->route_id ?? 0)),
            'schedule_id' => (int) $schedule->id,
            'company_name' => (string) ($bus->busname?->name ?? $bus->campany?->name ?? ''),
            'bus_features' => (string) ($bus->bus_features ?? ''),
            'bus_type' => (string) ($bus->bus_type ?? ''),
            'total_seats' => (int) ($bus->total_seats ?? 0),
            'seat_layout' => $layout,
            'seate_json' => $layout,
            'from' => $searchFrom,
            'search_from' => $searchFrom,
            'to' => $searchTo,
            'search_to' => $searchTo,
            'travel_date' => $travelDate,
            'schedule_date' => $travelDate,
            'route_distance' => round($distance, 2),
            'points' => $points,
            'schedule' => [
                'start' => (string) $schedule->start,
                'end' => (string) $schedule->end,
            ],
        ]);
    }

    // ── Draft, seats, quote ─────────────────────────────────────────────────

    public function tripContext(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'bus_id' => 'required|integer|exists:buses,id',
            'route_id' => 'nullable|integer',
            'schedule_id' => 'required|integer|exists:schedules,id',
            'travel_date' => 'required|date',
            'search_from' => 'nullable|string|max:255',
            'search_to' => 'nullable|string|max:255',
            'pickup_point' => 'nullable|string|max:255',
            'dropping_point' => 'nullable|string|max:255',
            'boarding_location' => 'nullable|string|max:255',
            'alighting_location' => 'nullable|string|max:255',
            'dropping_point_amount' => 'nullable|numeric|min:0',
            'route_distance' => 'nullable|numeric|min:0',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $bus = bus::with(['busname', 'campany', 'route.via', 'route.points.city'])->find((int) $request->input('bus_id'));
        if (!$bus) {
            return $this->fail(__('all.bus_not_found') ?: 'Bus not found.', 404);
        }
        $schedule = Schedule::with(['route.via', 'route.points.city'])->find((int) $request->input('schedule_id'));
        if (!$schedule || (int) $schedule->bus_id !== (int) $bus->id) {
            return $this->fail(__('all.schedule_not_found') ?: 'Schedule not found.', 404);
        }
        $route = $schedule->route ?: $bus->route;
        if (!$route && $request->filled('route_id')) {
            $route = route::with(['via', 'points.city'])->find((int) $request->input('route_id'));
        }
        if ($route) {
            $route->loadMissing(['via', 'points.city']);
        }

        $searchFrom = trim((string) $request->input('search_from', '')) ?: (string) $schedule->from;
        $searchTo = trim((string) $request->input('search_to', '')) ?: (string) $schedule->to;
        $pickup = trim((string) $request->input('pickup_point', '')) ?: $searchFrom;
        $dropping = trim((string) $request->input('dropping_point', '')) ?: $searchTo;
        $boardingLocation = trim((string) $request->input('boarding_location', '')) ?: null;
        $alightingLocation = trim((string) $request->input('alighting_location', '')) ?: null;
        $travelDate = Carbon::parse((string) $request->input('travel_date'))->toDateString();

        $distance = RouteDistanceService::resolveForBooking(
            $request->input('route_distance'),
            $pickup,
            $dropping,
            $route?->distance !== null ? (float) $route->distance : null,
            $searchFrom,
            $searchTo
        );
        if ($distance === null || $distance < 1) {
            return $this->fail(__('all.unable_to_resolve_route_distance') ?: 'Unable to resolve route distance.', 422);
        }
        $distance = (float) $distance;

        $search = app(RouteSearchService::class);
        $segmentPrice = (float) $search->resolveSegmentPrice($schedule, $route, $searchFrom, $searchTo);
        if ($segmentPrice <= 0 && $request->filled('dropping_point_amount')) {
            $segmentPrice = (float) $request->input('dropping_point_amount');
        }
        if ($segmentPrice <= 0) {
            $segmentPrice = (float) ($route?->price ?? 0);
        }
        if ($segmentPrice <= 0) {
            return $this->fail(__('all.fare_not_available') ?: 'Fare is not available for this trip.', 422);
        }
        $segmentPrice = round($segmentPrice, 2);

        $user = $this->resolveUser($request);
        $draftId = (string) Str::uuid();
        $routeId = (int) ($route?->id ?? ($request->input('route_id') ?? $schedule->route_id ?? 0));
        $draft = [
            'draft_id' => $draftId,
            'user_id' => $user ? (int) $user->id : null,
            'guest_token' => $user ? null : $this->guestToken($request),
            'bus_id' => (int) $bus->id,
            'route_id' => $routeId,
            'schedule_id' => (int) $schedule->id,
            'travel_date' => $travelDate,
            'search_from' => $searchFrom,
            'search_to' => $searchTo,
            'pickup_point' => $pickup,
            'dropping_point' => $dropping,
            'boarding_location' => $boardingLocation,
            'alighting_location' => $alightingLocation,
            'dropping_point_amount' => (float) $request->input('dropping_point_amount', 0),
            'route_distance' => round($distance, 2),
            'segment_price' => $segmentPrice,
            'seats' => [],
            'quote_input' => null,
            'last_quote' => null,
            'created_at' => now()->getTimestamp(),
        ];
        $this->putDraft($draft);

        return $this->ok([
            'draft_id' => $draftId,
            'id' => $draftId,
            'bus_id' => $draft['bus_id'],
            'route_id' => $draft['route_id'],
            'schedule_id' => $draft['schedule_id'],
            'travel_date' => $draft['travel_date'],
            'search_from' => $searchFrom,
            'search_to' => $searchTo,
            'pickup_point' => $pickup,
            'dropping_point' => $dropping,
            'boarding_location' => (string) ($boardingLocation ?? ''),
            'alighting_location' => (string) ($alightingLocation ?? ''),
            'dropping_point_amount' => $draft['dropping_point_amount'],
            'route_distance' => $draft['route_distance'],
            'segment_price' => $segmentPrice,
        ]);
    }

    public function seatMap(Request $request, string $draftId): JsonResponse
    {
        $draft = $this->findDraft($request, $draftId);
        if (!$draft) {
            return $this->fail('Draft not found or expired.', 404);
        }
        $resources = $this->draftResources($draft);
        $busModel = $resources['bus'];
        $labels = $this->seatLabelsFromBus($busModel?->seate_json, (int) ($busModel?->total_seats ?? 40));
        $booked = $this->bookedSeatsForDraft($draft);
        $bookedSet = array_flip($booked);
        $seats = [];
        foreach ($labels as $label) {
            $seats[] = [
                'label' => (string) $label,
                'taken' => isset($bookedSet[$label]),
            ];
        }

        return $this->ok([
            'seats' => $seats,
            'booked' => array_values($booked),
            'segment_price' => (float) ($draft['segment_price'] ?? 0),
            'seat_count_max' => null,
        ]);
    }

    public function selectSeats(Request $request, string $draftId): JsonResponse
    {
        $draft = $this->findDraft($request, $draftId);
        if (!$draft) {
            return $this->fail('Draft not found or expired.', 404);
        }
        $rawSeats = $request->input('selected_seats', $request->input('seats', []));
        if (is_string($rawSeats)) {
            $rawSeats = explode(',', $rawSeats);
        }
        if (!is_array($rawSeats)) {
            $rawSeats = [];
        }
        $selected = [];
        foreach ($rawSeats as $s) {
            $label = trim((string) $s);
            if ($label !== '' && !in_array($label, $selected, true)) {
                $selected[] = $label;
            }
        }
        if (empty($selected)) {
            return $this->fail('Select at least one seat.', 422, ['selected_seats' => ['Select at least one seat.']]);
        }

        $resources = $this->draftResources($draft);
        $busModel = $resources['bus'];
        $labels = $this->seatLabelsFromBus($busModel?->seate_json, (int) ($busModel?->total_seats ?? 40));
        if (!empty($labels)) {
            $labelSet = array_flip($labels);
            foreach ($selected as $seat) {
                if (!isset($labelSet[$seat])) {
                    // Allow seats present in an existing booking layout anyway only if layout is missing.
                    if ($busModel && trim((string) $busModel->seate_json) !== '') {
                        return $this->fail('Selected seat is not valid for this bus.', 422, ['selected_seats' => ['Selected seat is not valid for this bus.']]);
                    }
                }
            }
        }

        $booked = $this->bookedSeatsForDraft($draft);
        $conflict = array_values(array_intersect($selected, $booked));
        if (!empty($conflict)) {
            return $this->fail(
                __('all.seats_no_longer_available') ?: 'Selected seats are no longer available.',
                422,
                ['selected_seats' => [__('all.seats_no_longer_available') ?: 'Selected seats are no longer available.']]
            );
        }

        $segmentPrice = (float) ($draft['segment_price'] ?? 0);
        $totalAmount = round($segmentPrice * count($selected), 2);
        if ($totalAmount <= 0 && $request->filled('total_amount')) {
            $totalAmount = round((float) $request->input('total_amount'), 2);
        }

        $draft['seats'] = $selected;
        $draft['total_amount'] = $totalAmount;
        $draft['quote_input'] = null;
        $draft['last_quote'] = null;
        $this->putDraft($draft);

        return $this->ok([
            'ok' => true,
            'selected_seats' => $selected,
            'seats' => $selected,
            'total_amount' => $totalAmount,
            'segment_price' => $segmentPrice,
        ]);
    }

    public function quote(Request $request, string $draftId): JsonResponse
    {
        $draft = $this->findDraft($request, $draftId);
        if (!$draft) {
            return $this->fail('Draft not found or expired.', 404);
        }
        if (empty($draft['seats'])) {
            return $this->fail('Select seats before requesting a quote.', 422);
        }
        $user = $this->resolveUser($request);
        $input = $this->normalizeQuoteInput($request->all(), $draft['seats']);
        try {
            $quote = $this->computeQuote($draft, $input, $user);
        } catch (\InvalidArgumentException $e) {
            return $this->fail($e->getMessage(), 422);
        } catch (\Throwable $e) {
            Log::error('Client API quote failed: ' . $e->getMessage());
            return $this->fail($e->getMessage() ?: 'Unable to calculate quote.', 422);
        }

        $draft['quote_input'] = $input;
        $draft['last_quote'] = $quote;
        $this->putDraft($draft);

        return $this->ok($quote);
    }

    // ── Bookings ────────────────────────────────────────────────────────────

    public function createBooking(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'draft_id' => 'required|string',
            'contactNumber' => 'required|string|max:30',
            'contactEmail' => 'nullable|email|max:255',
            'payment_method' => 'required|string',
            'payment_contact' => 'nullable|string|max:30',
            'resave_ticket' => 'nullable',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $draft = $this->findDraft($request, (string) $request->input('draft_id'));
        if (!$draft) {
            return $this->fail('Draft not found or expired.', 404);
        }
        if (empty($draft['seats']) || empty($draft['quote_input'])) {
            return $this->fail('Get a quote before paying.', 422);
        }

        $user = $this->resolveUser($request);
        $isCustomer = $user && strtolower((string) $user->role) === 'customer';
        $method = strtolower(trim((string) $request->input('payment_method')));
        $allowedMethods = $isCustomer ? ClientPaymentService::CUSTOMER_METHODS : ClientPaymentService::GATEWAY_METHODS;
        if (!in_array($method, $allowedMethods, true)) {
            if (in_array($method, ['wallet', 'cash', 'resave'], true)) {
                $message = $user && !$isCustomer
                    ? 'Please sign in with a customer account to use this payment method.'
                    : 'Please sign in to use this payment method.';
                return $this->fail($message, 422, ['payment_method' => [$message]]);
            }
            return $this->fail(__('all.invalid_payment_method') ?: 'Invalid payment method.', 422, ['payment_method' => [__('all.invalid_payment_method') ?: 'Invalid payment method.']]);
        }

        $isResave = $method === 'resave' || $request->boolean('resave_ticket');
        if ($isResave && !$isCustomer) {
            return $this->fail('Please sign in with a customer account to resave a ticket.', 422);
        }

        $quoteInput = $draft['quote_input'];
        if ($isResave) {
            $quoteInput['wallet_apply'] = false;
        }
        if ($method === 'wallet') {
            $quoteInput['wallet_apply'] = true;
        }

        try {
            $quote = $this->computeQuote($draft, $quoteInput, $user);
        } catch (\InvalidArgumentException $e) {
            return $this->fail($e->getMessage(), 422);
        } catch (\Throwable $e) {
            Log::error('Client API booking quote failed: ' . $e->getMessage());
            return $this->fail($e->getMessage() ?: 'Unable to calculate quote.', 422);
        }

        if ($method === 'wallet' && (float) $quote['breakdown']['payable_total'] > 0.0001) {
            return $this->fail('Insufficient wallet balance.', 422, ['payment_method' => ['Insufficient wallet balance.']]);
        }

        $rawContact = trim((string) $request->input('contactNumber'));
        $canonical = normalize_tanzania_phone_to_canonical($rawContact) ?: normalize_tanzania_phone_for_booking($rawContact);
        $contactPhone = $canonical !== '' ? $canonical : $rawContact;
        if ($contactPhone === '') {
            return $this->fail('Contact number is required.', 422, ['contactNumber' => ['Contact number is required.']]);
        }
        $contactEmail = trim((string) $request->input('contactEmail', ''));
        if ($contactEmail === '') {
            $contactEmail = $user?->email ? trim((string) $user->email) : null;
        }
        if ($contactEmail === '') {
            $contactEmail = null;
        }
        $paymentPhone = trim((string) $request->input('payment_contact', '')) ?: $contactPhone;

        $booked = $this->bookedSeatsForDraft($draft);
        if (!empty(array_intersect($draft['seats'], $booked))) {
            return $this->fail(
                __('all.seats_no_longer_available') ?: 'Selected seats are no longer available.',
                422,
                ['selected_seats' => [__('all.seats_no_longer_available') ?: 'Selected seats are no longer available.']]
            );
        }

        $booking = null;
        $walletApplied = (float) $quote['breakdown']['wallet_applied'];
        try {
            DB::transaction(function () use (&$booking, $draft, $quote, $quoteInput, $contactPhone, $contactEmail, $user, $method, $isResave, $walletApplied) {
                if ($walletApplied > 0) {
                    if (!$user) {
                        throw new \RuntimeException('Wallet payment requires a signed-in customer account.');
                    }
                    $this->deductWalletCredit((int) $user->id, $walletApplied);
                }
                $booking = $this->createBookingFromDraft(
                    $draft,
                    $quote,
                    $quoteInput,
                    ['phone' => $contactPhone, 'email' => $contactEmail],
                    $user,
                    $method,
                    $isResave
                );
            });
        } catch (\Throwable $e) {
            Log::warning('Client API booking creation failed: ' . $e->getMessage());
            return $this->fail($e->getMessage() ?: 'Unable to create booking.', 422);
        }

        $this->forgetDraft((string) $draft['draft_id']);
        if (!$user && $booking) {
            $this->rememberGuestBooking($request, (int) $booking->id);
        }

        if ($isResave) {
            $fresh = $booking->fresh();
            $paymentResult = [
                'payment_status' => 'resaved',
                'payment' => [
                    'method' => 'resave',
                    'status' => 'resaved',
                    'message' => __('all.ticket_resaved_success_24h') ?: 'Ticket resaved for 24 hours.',
                ],
                'resaved_until' => $fresh->resaved_until ? Carbon::parse($fresh->resaved_until)->toIso8601String() : null,
            ];
        } else {
            try {
                $paymentResult = app(ClientPaymentService::class)->startSingle($booking->fresh(), $method, $paymentPhone);
            } catch (\Throwable $e) {
                Log::warning('Client API payment initiation failed: ' . $e->getMessage(), ['booking_id' => $booking->id]);
                return $this->fail(
                    'Booking ' . $booking->booking_code . ' was saved, but payment could not start: ' . $e->getMessage(),
                    422
                );
            }
        }

        $fresh = $booking->fresh();

        return $this->ok([
            'booking_id' => (int) $fresh->id,
            'booking_code' => (string) $fresh->booking_code,
            'payment_status' => (string) ($paymentResult['payment_status'] ?? $fresh->payment_status),
            'payment' => $paymentResult['payment'] ?? null,
            'resaved_until' => $paymentResult['resaved_until'] ?? null,
            'booking' => app(ClientBookingPresenter::class)->presentBooking($fresh),
        ]);
    }

    public function bookings(Request $request): JsonResponse
    {
        $user = $this->resolveUser($request);
        $allowedIds = array_values(array_unique(array_merge(
            $this->lookupAllowedIds($request),
            $this->guestAllowedIds($request)
        )));
        if (!$user && empty($allowedIds)) {
            return $this->fail('Guest session required.', 401);
        }

        $query = Booking::query()->with([
            'bus.busname', 'bus.campany', 'route.via', 'route.points.city', 'route_name.via',
            'schedule', 'campany', 'excessLuggageEscrow',
        ]);
        if ($user) {
            $userId = (int) $user->id;
            $query->where(function ($q) use ($userId, $allowedIds) {
                $q->where('user_id', $userId);
                if (!empty($allowedIds)) {
                    $q->orWhereIn('id', $allowedIds);
                }
            });
        } else {
            $query->whereIn('id', $allowedIds);
        }

        $status = trim((string) $request->query('status', ''));
        if ($status !== '' && strtolower($status) !== 'all') {
            $query->where('payment_status', $status);
        }
        $period = strtolower(trim((string) $request->query('period', 'all')));
        $today = now()->toDateString();
        if ($period === 'upcoming') {
            $query->whereDate('travel_date', '>=', $today);
        } elseif ($period === 'past') {
            $query->whereDate('travel_date', '<', $today);
        }

        $total = (clone $query)->count();
        $page = max(1, (int) $request->query('page', 1));
        $perPage = 15;
        $items = $query->orderByDesc('travel_date')->orderByDesc('id')
            ->forPage($page, $perPage)
            ->get();

        $presenter = app(ClientBookingPresenter::class);
        $presented = $items->map(fn (Booking $b) => $presenter->presentBooking($b))->values()->all();

        return $this->ok([
            'items' => $presented,
            'meta' => [
                'current_page' => $page,
                'last_page' => max(1, (int) ceil($total / $perPage)),
                'total' => $total,
                'per_page' => $perPage,
            ],
            'grouped_round_trips' => [],
        ]);
    }

    public function showBooking(Request $request, $id): JsonResponse
    {
        $booking = Booking::find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }

        return $this->ok(app(ClientBookingPresenter::class)->presentBooking($booking));
    }

    public function bookingStatus(Request $request, $id): JsonResponse
    {
        $booking = Booking::find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }

        return $this->ok(app(ClientBookingPresenter::class)->presentBookingStatus($booking));
    }

    public function retryPayment(Request $request, $id): JsonResponse
    {
        $booking = Booking::find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }
        if (!in_array((string) $booking->payment_status, ['Unpaid', 'Fail', 'Failed'], true)) {
            return $this->fail('This booking cannot be retried in its current status.', 422);
        }
        $validator = Validator::make($request->all(), [
            'payment_method' => 'required|string',
            'payment_contact' => 'nullable|string|max:30',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $user = $this->resolveUser($request);
        $isOwnerCustomer = $user
            && strtolower((string) $user->role) === 'customer'
            && $booking->user_id !== null
            && (int) $booking->user_id === (int) $user->id;
        $method = strtolower(trim((string) $request->input('payment_method')));
        $allowed = $isOwnerCustomer ? ClientPaymentService::CUSTOMER_METHODS : ClientPaymentService::GATEWAY_METHODS;
        if (!in_array($method, $allowed, true)) {
            return $this->fail('Invalid payment method for this booking.', 422);
        }
        if (in_array((string) $booking->payment_status, ['Fail', 'Failed'], true)) {
            $booking->update(['payment_status' => 'Unpaid']);
            $booking->refresh();
        }
        $phone = trim((string) $request->input('payment_contact', '')) ?: (string) $booking->customer_phone;

        try {
            $result = app(ClientPaymentService::class)->startSingle($booking, $method, $phone);
        } catch (\Throwable $e) {
            return $this->fail($e->getMessage() ?: 'Payment initiation failed.', 422);
        }

        return $this->ok([
            'payment' => $result['payment'],
            'payment_status' => $result['payment_status'],
            'booking' => app(ClientBookingPresenter::class)->presentBooking($booking->fresh()),
        ]);
    }

    public function ticketPdf(Request $request, $id)
    {
        $booking = Booking::find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }
        if (!in_array((string) $booking->payment_status, ['Paid', 'Reserved', 'Completed'], true)) {
            return $this->fail('Ticket is not available for unpaid bookings.', 422);
        }
        try {
            $pdfRequest = new Request(['data' => json_encode(['id' => (int) $booking->id])]);
            return app(BookingController::class)->print_ticket($pdfRequest);
        } catch (\Throwable $e) {
            Log::error('Client API ticket PDF failed: ' . $e->getMessage(), ['booking_id' => $booking->id]);
            return $this->fail('Unable to generate ticket PDF.', 500);
        }
    }

    public function cancelBooking(Request $request, $id): JsonResponse
    {
        $booking = Booking::find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }
        $status = (string) $booking->payment_status;
        if ($status === 'Cancel') {
            return $this->fail(__('all.booking_already_cancelled') ?: 'Booking is already cancelled.', 422);
        }
        if (in_array($status, ['Refund Pending', 'Refunded'], true)) {
            return $this->fail('This booking cannot be cancelled while a refund is in progress.', 422);
        }

        if (in_array($status, ['Unpaid', 'resaved', 'Fail', 'Failed'], true)) {
            DB::transaction(function () use ($booking, $status) {
                $partner = $status === 'resaved' ? round_trip_resaved_partner($booking) : null;
                $booking->update(['payment_status' => 'Cancel']);
                if ($partner && (string) $partner->payment_status === 'resaved') {
                    $partner->update(['payment_status' => 'Cancel']);
                }
            });

            return $this->ok([
                'booking_id' => (int) $booking->id,
                'payment_status' => 'Cancel',
                'refund_amount' => 0.0,
                'refund_percent' => 0.0,
                'refunded_to' => 'wallet',
            ]);
        }

        if (!in_array($status, ['Paid', 'Reserved'], true)) {
            return $this->fail(__('all.booking_not_cancellable') ?: 'Booking is not cancellable.', 422);
        }

        $const = new ConstData();
        if (!$const->isCancelAllowed($booking)) {
            return $this->fail(__('all.cancel_not_allowed') ?: 'Cancellation is not allowed at this time.', 422);
        }

        $amount = (float) $const->cancel_logic($booking->id);
        $cancel = max(0, (float) $booking->amount - $amount);
        $user = $this->resolveUser($request);

        try {
            DB::transaction(function () use ($booking, $amount, $cancel, $user, $request) {
                CancelledBookings::create([
                    'booking_id' => $booking->id,
                    'amount' => $cancel,
                    'campany_id' => $booking->campany_id,
                ]);

                $adminWallet = AdminWallet::first();
                if ($adminWallet) {
                    $adminWallet->balance = (float) $adminWallet->balance + $cancel;
                    $adminWallet->save();
                }

                if ($booking->payment_status === 'Paid') {
                    $this->debitOwnerWalletOnCancel($booking);
                }

                $booking->update(['payment_status' => 'Cancel']);

                if ($amount > 0) {
                    if ($user && $booking->user_id !== null && (int) $booking->user_id === (int) $user->id) {
                        $wallet = TempWallet::firstOrNew(['user_id' => $user->id]);
                        $wallet->amount = (float) ($wallet->amount ?? 0) + $amount;
                        $wallet->user_key = $wallet->user_key ?: Str::random(16);
                        $wallet->status = $wallet->status ?: '0';
                        $wallet->save();
                    } else {
                        TempWallet::create([
                            'amount' => $amount,
                            'user_key' => $this->guestToken($request) ?: Str::random(16),
                            'status' => '0',
                        ]);
                    }
                }
            });
        } catch (\Throwable $e) {
            Log::error('Client API cancel failed: ' . $e->getMessage(), ['booking_id' => $booking->id]);
            return $this->fail('Unable to cancel booking.', 500);
        }

        $busFee = (float) ($booking->busFee ?? 0);

        return $this->ok([
            'booking_id' => (int) $booking->id,
            'payment_status' => 'Cancel',
            'refund_amount' => round($amount, 2),
            'refund_percent' => $busFee > 0 ? round(($amount / $busFee) * 100, 1) : 0.0,
            'refunded_to' => 'wallet',
        ]);
    }

    private function debitOwnerWalletOnCancel(Booking $booking): void
    {
        $campany = Campany::with('balance')->find($booking->campany_id);
        if (!$campany?->balance) {
            return;
        }
        $debit = (float) ($booking->amount ?? 0);
        $luggageService = app(ExcessLuggageService::class);
        $escrow = $luggageService->escrowFor($booking);
        if ($escrow) {
            $debit += (float) ($escrow->owner_share ?? 0);
            if (!in_array($escrow->status, [
                ExcessLuggageService::ESCROW_RELEASED,
                ExcessLuggageService::ESCROW_REFUNDED,
                ExcessLuggageService::ESCROW_CANCELLED,
            ], true)) {
                $escrow->update(['status' => ExcessLuggageService::ESCROW_CANCELLED]);
            }
        }
        if ($debit <= 0) {
            return;
        }
        $current = (float) $campany->balance->amount;
        $campany->balance->decrement('amount', min($debit, $current));
    }

    public function refundRequest(Request $request, $id): JsonResponse
    {
        $booking = Booking::find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }

        $fullname = trim((string) $request->input('fullname', ''));
        if ($fullname === '') {
            return $this->fail('Please enter your full name.', 422, ['fullname' => ['Please enter your full name.']]);
        }
        $payoutMethod = strtolower(trim((string) $request->input(
            'payout_method',
            $request->filled('mobile_number') ? 'mobile_money' : 'bank'
        )));
        if (!in_array($payoutMethod, ['mobile_money', 'bank'], true)) {
            return $this->fail('Invalid payout method.', 422, ['payout_method' => ['Invalid payout method.']]);
        }
        $mobile = trim((string) $request->input('mobile_number', ''));
        $bank = trim((string) $request->input('bank_number', ''));
        if ($payoutMethod === 'mobile_money' && $mobile === '') {
            return $this->fail('Please enter a valid mobile number.', 422, ['mobile_number' => ['Please enter a valid mobile number.']]);
        }
        if ($payoutMethod === 'bank' && $bank === '') {
            return $this->fail('Please enter a valid bank account number.', 422, ['bank_number' => ['Please enter a valid bank account number.']]);
        }
        if ($mobile !== '' && !preg_match('/^[0-9]{9,15}$/', preg_replace('/\D/', '', $mobile))) {
            return $this->fail('Mobile number must be 9–15 digits.', 422, ['mobile_number' => ['Mobile number must be 9–15 digits.']]);
        }
        if ($bank !== '' && !preg_match('/^[0-9]{5,25}$/', preg_replace('/\D/', '', $bank))) {
            return $this->fail('Bank account number must be 5–25 digits.', 422, ['bank_number' => ['Bank account number must be 5–25 digits.']]);
        }

        if (!in_array((string) $booking->payment_status, ['Paid', 'Refund Rejected'], true)) {
            return $this->fail('Booking not available for refund or does not exist.', 422);
        }
        $existingPending = Refund::where('booking_code', $booking->booking_code)
            ->where('status', 'Pending')
            ->exists();
        if ($existingPending) {
            return $this->fail('A refund request is already pending for this booking.', 422);
        }

        $const = new ConstData();
        if (!$const->isRefundAllowed($booking)) {
            return $this->fail('Refund is only available more than 6 hours before departure.', 422);
        }

        if ($mobile !== '') {
            $normalizedInput = $this->normalizeRefundPhone($mobile);
            $normalizedBooking = $this->normalizeRefundPhone((string) $booking->customer_phone);
            if ($normalizedBooking !== '' && $normalizedInput !== $normalizedBooking) {
                return $this->fail(
                    'Mobile number must match the phone number used for this booking (' . $booking->customer_phone . ').',
                    422,
                    ['mobile_number' => ['Mobile number must match the phone number used for this booking.']]
                );
            }
        }

        $amount = (float) $const->refund_logic($booking->id);
        if ($amount <= 0) {
            return $this->fail('Refund is not available for this booking at this time.', 422);
        }
        $percentage = (float) ($booking->busFee ?? 0) - $amount;

        try {
            $refund = DB::transaction(function () use ($booking, $amount, $fullname, $mobile, $bank, $payoutMethod, $percentage) {
                $refund = Refund::create([
                    'booking_code' => $booking->booking_code,
                    'amount' => $amount,
                    'status' => 'Pending',
                    'phone' => $mobile !== '' ? $mobile : $bank,
                    'fullname' => $fullname,
                    'payout_method' => $mobile !== '' ? 'mobile_money' : 'bank',
                ]);

                $updates = ['payment_status' => 'Refund Pending'];
                if (Schema::hasColumn('bookings', 'refund_id')) {
                    $updates['refund_id'] = $refund->id;
                }
                Booking::whereKey($booking->id)->update($updates);

                RefundPercentage::create([
                    'booking_code' => $booking->booking_code,
                    'amount' => $percentage,
                ]);

                return $refund;
            });
        } catch (\Throwable $e) {
            Log::error('Client API refund request failed: ' . $e->getMessage(), ['booking_id' => $booking->id]);
            return $this->fail('Unable to submit refund request.', 500);
        }

        return $this->ok([
            'refund_id' => (int) $refund->id,
            'id' => (int) $refund->id,
            'status' => 'Pending',
            'booking_payment_status' => 'Refund Pending',
            'amount' => round($amount, 2),
        ]);
    }

    private function normalizeRefundPhone(?string $phone): string
    {
        if ($phone === null || $phone === '') {
            return '';
        }
        $digits = preg_replace('/\D/', '', $phone);
        if (strpos($digits, '0') === 0 && strlen($digits) <= 10) {
            $digits = '255' . substr($digits, 1);
        } elseif (strlen($digits) >= 9 && substr($digits, 0, 3) !== '255') {
            $digits = '255' . $digits;
        }

        return $digits;
    }

    public function rebook(Request $request, $id): JsonResponse
    {
        $booking = Booking::find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }
        if (!in_array((string) $booking->payment_status, ['Paid', 'Reserved'], true)) {
            return $this->fail(__('all.booking_not_rebookable') ?: 'Only paid bookings can be rebooked.', 422);
        }
        try {
            if (Carbon::parse((string) $booking->travel_date)->toDateString() <= now()->toDateString()) {
                return $this->fail('Rebooking is only available before the travel date.', 422);
            }
        } catch (\Throwable $e) {
            return $this->fail('Invalid booking travel date.', 422);
        }

        $validator = Validator::make($request->all(), [
            'bus_id' => 'required|integer|exists:buses,id',
            'route_id' => 'nullable|integer',
            'schedule_id' => 'required|integer|exists:schedules,id',
            'travel_date' => 'required|date|after_or_equal:today',
            'pickup_point' => 'required|string|max:255',
            'dropping_point' => 'required|string|max:255',
            'selected_seats' => 'required',
            'total_amount' => 'nullable|numeric|min:0',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $rawSeats = $request->input('selected_seats');
        if (is_string($rawSeats)) {
            $rawSeats = explode(',', $rawSeats);
        }
        $seats = [];
        foreach ((array) $rawSeats as $s) {
            $label = trim((string) $s);
            if ($label !== '' && !in_array($label, $seats, true)) {
                $seats[] = $label;
            }
        }
        if (empty($seats)) {
            return $this->fail('Select at least one seat.', 422, ['selected_seats' => ['Select at least one seat.']]);
        }

        $schedule = Schedule::with(['route.via', 'route.points.city', 'bus'])->find((int) $request->input('schedule_id'));
        if (!$schedule || (int) $schedule->bus_id !== (int) $request->input('bus_id')) {
            return $this->fail(__('all.schedule_not_found') ?: 'Schedule not found.', 422);
        }
        $newBus = bus::with(['route.via', 'route.points.city', 'campany', 'busname'])->find((int) $request->input('bus_id'));
        if (!$newBus) {
            return $this->fail(__('all.bus_not_found') ?: 'Bus not found.', 422);
        }
        $newRoute = $schedule->route ?: $newBus->route;
        if (!$newRoute && $request->filled('route_id')) {
            $newRoute = route::with(['via', 'points.city'])->find((int) $request->input('route_id'));
        }
        if ($newRoute) {
            $newRoute->loadMissing(['via', 'points.city']);
        }

        $searchFrom = trim((string) ($booking->search_from ?? '')) ?: (string) ($newRoute?->from ?? $schedule->from);
        $searchTo = trim((string) ($booking->search_to ?? '')) ?: (string) ($newRoute?->to ?? $schedule->to);
        $travelDate = Carbon::parse((string) $request->input('travel_date'))->toDateString();
        if (Carbon::parse((string) $schedule->schedule_date)->toDateString() !== $travelDate) {
            return $this->fail(
                __('all.invalid_schedule_for_bus_date') ?: 'Selected schedule does not match the travel date.',
                422,
                ['schedule_id' => [__('all.invalid_schedule_for_bus_date') ?: 'Selected schedule does not match the travel date.']]
            );
        }

        $search = app(RouteSearchService::class);
        $perSeat = (float) $search->resolveSegmentPrice($schedule, $newRoute, $searchFrom, $searchTo);
        if ($perSeat <= 0) {
            $perSeat = (float) ($newRoute?->price ?? 0);
        }
        $newFare = round($perSeat * count($seats), 2);
        if ($newFare <= 0 && $request->filled('total_amount')) {
            $newFare = round((float) $request->input('total_amount'), 2);
        }

        $originalFare = (float) ($booking->busFee ?? 0);
        if ($originalFare > 0 && $newFare > $originalFare + 0.01) {
            $message = __('all.rebooking_amount_for_seat', [
                'amount' => number_format($originalFare, 0, '.', ''),
                'currency' => 'TZS',
            ]);
            if (!is_string($message) || str_contains($message, 'all.rebooking_amount_for_seat')) {
                $message = 'New fare cannot exceed the original fare.';
            }
            return $this->fail($message, 422, ['total_amount' => [$message]]);
        }

        $preloaded = Booking::with('schedule:id,from,to')
            ->where('bus_id', (int) $newBus->id)
            ->where('travel_date', $travelDate)
            ->whereIn('payment_status', ['Paid', 'Reserved', 'resaved'])
            ->where('id', '!=', $booking->id)
            ->get([
                'id', 'seat', 'pickup_point', 'dropping_point', 'search_from', 'search_to',
                'schedule_id', 'travel_date', 'payment_status',
            ]);
        $booked = $search->bookedSeatsForSegment(
            (int) $newBus->id,
            $travelDate,
            $schedule,
            $newRoute,
            $searchFrom,
            $searchTo,
            ['Paid', 'Reserved', 'resaved'],
            $preloaded
        );
        if (!empty(array_intersect($seats, $booked))) {
            return $this->fail(
                __('all.seats_no_longer_available') ?: 'Selected seats are no longer available.',
                422,
                ['selected_seats' => [__('all.seats_no_longer_available') ?: 'Selected seats are no longer available.']]
            );
        }

        $newCampanyId = (int) (
            $newBus->campany_id
            ?: ($newBus->campany?->id ?? ($newBus->busname?->id ?? $booking->campany_id))
        );

        try {
            $booking->update([
                'campany_id' => $newCampanyId ?: (int) $booking->campany_id,
                'bus_id' => (int) $newBus->id,
                'schedule_id' => (int) $schedule->id,
                'route_id' => (int) ($newRoute?->id ?? ($request->input('route_id') ?? $schedule->route_id ?? $booking->route_id)),
                'pickup_point' => trim((string) $request->input('pickup_point')),
                'boarding_location' => $request->filled('boarding_location') ? trim((string) $request->input('boarding_location')) : null,
                'dropping_point' => trim((string) $request->input('dropping_point')),
                'alighting_location' => $request->filled('alighting_location') ? trim((string) $request->input('alighting_location')) : null,
                'travel_date' => $travelDate,
                'seat' => implode(',', $seats),
                'payment_status' => 'Paid',
                'distance' => $booking->distance ?: ($newRoute?->distance ?? null),
            ]);
        } catch (\Throwable $e) {
            Log::error('Client API rebook failed: ' . $e->getMessage(), ['booking_id' => $booking->id]);
            return $this->fail('Unable to rebook this ticket.', 500);
        }

        return $this->ok(app(ClientBookingPresenter::class)->presentBooking($booking->fresh()));
    }

    public function transferOptions(Request $request, $id): JsonResponse
    {
        $booking = Booking::with(['bus'])->find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }
        if (!in_array((string) $booking->payment_status, BookingTransferService::TRANSFERABLE_STATUSES, true)) {
            return $this->fail(__('vender/transfer.booking_not_transferable') ?: 'Booking cannot be transferred.', 422);
        }

        $user = $this->resolveUser($request);
        $actor = ($user && $booking->user_id !== null && (int) $booking->user_id === (int) $user->id)
            ? BookingTransferService::ACTOR_CUSTOMER
            : BookingTransferService::ACTOR_GUEST;
        $companyId = (int) ($booking->bus?->campany_id ?? $booking->campany_id);

        $searchDate = trim((string) $request->query('search_date', ''));
        try {
            $date = $searchDate !== '' ? Carbon::parse($searchDate)->toDateString() : Carbon::parse((string) $booking->travel_date)->toDateString();
        } catch (\Throwable $e) {
            $date = Carbon::parse((string) $booking->travel_date)->toDateString();
        }

        $transferService = app(BookingTransferService::class);
        $buses = $transferService->listDestinationBuses($actor, [
            'company_id' => $companyId,
            'source_company_id' => $companyId,
        ]);

        $busOut = [];
        foreach ($buses as $b) {
            $busOut[] = [
                'id' => (int) $b->id,
                'bus_id' => (int) $b->id,
                'company_name' => (string) ($b->campany?->name ?? $b->busname?->name ?? ''),
                'company_id' => (int) $b->campany_id,
                'bus_number' => (string) ($b->bus_number ?? ''),
                'bus_features' => (string) ($b->bus_features ?? ''),
                'bus_type' => (string) ($b->bus_type ?? ''),
                'total_seats' => (int) ($b->total_seats ?? 0),
            ];
        }

        $busIds = $buses->pluck('id')->map(fn ($v) => (int) $v)->all();
        $schedules = Schedule::with(['bus.campany', 'bus.busname', 'route.via', 'route.points.city'])
            ->whereIn('bus_id', $busIds)
            ->where('schedule_date', $date)
            ->orderBy('start')
            ->get()
            ->map(function (Schedule $schedule) use ($transferService) {
                $formatted = $transferService->formatTransferSchedule($schedule);
                $route = $schedule->route ?: ($schedule->bus?->route ?? null);
                if ($route) {
                    $route->loadMissing(['via', 'points.city']);
                }
                $formatted['route_id'] = (int) ($route?->id ?? $schedule->route_id ?? 0);
                $formatted['points'] = $this->pointsPayload($schedule, $route);
                $formatted['schedule_id'] = (int) $schedule->id;
                $formatted['bus_id'] = (int) $schedule->bus_id;
                $formatted['date'] = (string) $schedule->schedule_date;

                return $formatted;
            })
            ->values()
            ->all();

        return $this->ok([
            'buses' => $busOut,
            'schedules' => $schedules,
            'amount_due' => 0.0,
            'date' => $date,
        ]);
    }

    public function transfer(Request $request, $id): JsonResponse
    {
        $booking = Booking::with(['bus'])->find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }
        if (!in_array((string) $booking->payment_status, BookingTransferService::TRANSFERABLE_STATUSES, true)) {
            return $this->fail(__('vender/transfer.booking_not_transferable') ?: 'Booking cannot be transferred.', 422);
        }

        $validator = Validator::make($request->all(), [
            'new_bus_id' => 'required|integer|exists:buses,id',
            'new_schedule_id' => 'nullable|integer|exists:schedules,id',
            'new_travel_date' => 'required|date',
            'new_pickup_point' => 'required|string|max:255',
            'new_dropping_point' => 'required|string|max:255',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $user = $this->resolveUser($request);
        $isOwnerCustomer = $user && $booking->user_id !== null && (int) $booking->user_id === (int) $user->id;
        $actor = $isOwnerCustomer ? BookingTransferService::ACTOR_CUSTOMER : BookingTransferService::ACTOR_GUEST;
        $companyId = (int) ($booking->bus?->campany_id ?? $booking->campany_id);

        try {
            app(BookingTransferService::class)->transfer(
                $booking,
                [
                    'bus_id' => (int) $request->input('new_bus_id'),
                    'schedule_id' => $request->filled('new_schedule_id') ? (int) $request->input('new_schedule_id') : null,
                    'travel_date' => Carbon::parse((string) $request->input('new_travel_date'))->toDateString(),
                    'pickup_point' => trim((string) $request->input('new_pickup_point')),
                    'dropping_point' => trim((string) $request->input('new_dropping_point')),
                    'transfer_mode' => BookingTransferService::MODE_SCHEDULED,
                ],
                [],
                [
                    'actor' => $actor,
                    'company_id' => $companyId,
                    'allow_emergency' => false,
                    'user_id' => $user?->id,
                    'vender_id' => null,
                ]
            );
        } catch (\Throwable $e) {
            return $this->fail($e->getMessage() ?: 'Unable to transfer this ticket.', 422);
        }

        return $this->ok(app(ClientBookingPresenter::class)->presentBooking($booking->fresh()));
    }

    public function payResaved(Request $request, $id): JsonResponse
    {
        $booking = Booking::find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }
        if ((string) $booking->payment_status !== 'resaved') {
            return $this->fail('This booking is not resaved.', 422);
        }
        $validator = Validator::make($request->all(), [
            'payment_method' => 'required|string',
            'payment_contact' => 'nullable|string|max:30',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $user = $this->resolveUser($request);
        $isOwnerCustomer = $user
            && strtolower((string) $user->role) === 'customer'
            && $booking->user_id !== null
            && (int) $booking->user_id === (int) $user->id;
        $method = strtolower(trim((string) $request->input('payment_method')));
        if ($method === 'resave') {
            return $this->fail('This ticket is already resaved.', 422);
        }
        $allowed = $isOwnerCustomer ? ClientPaymentService::CUSTOMER_METHODS : ClientPaymentService::GATEWAY_METHODS;
        if (!in_array($method, $allowed, true)) {
            if (!$isOwnerCustomer && in_array($method, ['wallet', 'cash'], true)) {
                return $this->fail('Please sign in with a customer account to use this payment method.', 422);
            }
            return $this->fail('Invalid payment method.', 422);
        }
        $phone = trim((string) $request->input('payment_contact', '')) ?: (string) $booking->customer_phone;

        try {
            $result = app(ClientPaymentService::class)->startSingle($booking, $method, $phone);
        } catch (\Throwable $e) {
            return $this->fail($e->getMessage() ?: 'Payment initiation failed.', 422);
        }

        return $this->ok([
            'payment' => $result['payment'],
            'payment_status' => $result['payment_status'],
            'booking' => app(ClientBookingPresenter::class)->presentBooking($booking->fresh()),
        ]);
    }

    public function cancelResaved(Request $request, $id): JsonResponse
    {
        $booking = Booking::find((int) $id);
        if (!$booking || !$this->authorizeBooking($request, $booking)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }
        if ((string) $booking->payment_status !== 'resaved') {
            return $this->fail('This booking is not resaved.', 422);
        }

        DB::transaction(function () use ($booking) {
            $partner = round_trip_resaved_partner($booking);
            $booking->update(['payment_status' => 'Cancel']);
            if ($partner && (string) $partner->payment_status === 'resaved') {
                $partner->update(['payment_status' => 'Cancel']);
            }
        });

        return $this->ok([
            'booking_id' => (int) $booking->id,
            'payment_status' => 'Cancel',
        ]);
    }
}
