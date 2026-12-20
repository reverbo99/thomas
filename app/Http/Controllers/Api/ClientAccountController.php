<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Api\Concerns\ClientApiSupport;
use App\Http\Controllers\Controller;
use App\Models\Booking;
use App\Models\TempWallet;
use App\Models\User;
use App\Services\ClientBookingPresenter;
use App\Services\ClientPaymentService;
use Carbon\Carbon;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Validator;
use Illuminate\Support\Str;

class ClientAccountController extends Controller
{
    use ClientApiSupport;

    // ── Guest session & booking lookup ──────────────────────────────────────

    public function guestSession(Request $request): JsonResponse
    {
        $token = (string) Str::uuid();
        Cache::put('client:guest:' . $token, ['booking_ids' => []], 7 * 86400);

        return $this->ok([
            'guest_token' => $token,
            'token' => $token,
        ]);
    }

    public function lookupRequest(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'data' => 'required|string|min:3',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $data = trim((string) $request->input('data'));
        $notFound = __('all.no_bookings_found_for_contact') ?: 'No bookings found for this contact.';

        if (filter_var($data, FILTER_VALIDATE_EMAIL)) {
            $email = strtolower($data);
            $exists = Booking::whereRaw('LOWER(customer_email) = ?', [$email])->exists();
            if (!$exists) {
                return $this->fail($notFound, 404, ['data' => [$notFound]]);
            }
            $this->sendLookupCode($email);

            return $this->ok([
                'method' => 'email',
                'verification_required' => true,
            ]);
        }

        $bookings = $this->findGuestBookingsByPhone($data);
        if ($bookings->isEmpty()) {
            return $this->fail($notFound, 404, ['data' => [$notFound]]);
        }

        $tokenInfo = $this->issueLookupToken($bookings->pluck('id')->all());
        $presenter = app(ClientBookingPresenter::class);

        return $this->ok([
            'method' => 'phone',
            'verification_required' => false,
            'lookup_token' => $tokenInfo['lookup_token'],
            'expires_at' => $tokenInfo['expires_at'],
            'bookings' => $bookings->map(fn (Booking $b) => $presenter->presentBooking($b))->values()->all(),
        ]);
    }

    public function lookupVerify(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'email' => 'required|email',
            'code' => 'required|string|size:6',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $email = strtolower(trim((string) $request->input('email')));
        $code = trim((string) $request->input('code'));
        $key = 'client:lookup-otp:' . sha1($email);
        $entry = Cache::get($key);

        $expiredMessage = __('all.verification_code_expired') ?: 'Verification code expired. Please request a new one.';
        $invalidMessage = __('all.invalid_verification_code') ?: 'Invalid verification code.';

        if (!is_array($entry)) {
            return $this->fail($expiredMessage, 422, ['code' => [$expiredMessage]]);
        }
        if (($entry['expires_at'] ?? 0) < now()->getTimestamp()) {
            Cache::forget($key);
            return $this->fail($expiredMessage, 422, ['code' => [$expiredMessage]]);
        }
        if (!hash_equals((string) ($entry['code'] ?? ''), $code)) {
            return $this->fail($invalidMessage, 422, ['code' => [$invalidMessage]]);
        }
        Cache::forget($key);

        $bookings = $this->findGuestBookingsByEmail($email);
        if ($bookings->isEmpty()) {
            $notFound = __('all.no_bookings_found_for_contact') ?: 'No bookings found for this contact.';
            return $this->fail($notFound, 404);
        }

        $tokenInfo = $this->issueLookupToken($bookings->pluck('id')->all());
        $presenter = app(ClientBookingPresenter::class);

        return $this->ok([
            'method' => 'email',
            'verification_required' => false,
            'lookup_token' => $tokenInfo['lookup_token'],
            'expires_at' => $tokenInfo['expires_at'],
            'bookings' => $bookings->map(fn (Booking $b) => $presenter->presentBooking($b))->values()->all(),
        ]);
    }

    public function lookupResend(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'email' => 'required|email',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $email = strtolower(trim((string) $request->input('email')));
        $exists = Booking::whereRaw('LOWER(customer_email) = ?', [$email])->exists();
        if (!$exists) {
            $notFound = __('all.no_bookings_found_for_contact') ?: 'No bookings found for this contact.';
            return $this->fail($notFound, 404, ['email' => [$notFound]]);
        }

        $this->sendLookupCode($email);

        return $this->ok([], __('all.booking_verification_sent') ?: 'Verification code sent.');
    }

    private function sendLookupCode(string $email): void
    {
        $code = str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);
        $expiresAt = now()->addMinutes(15);
        Cache::put('client:lookup-otp:' . sha1($email), [
            'email' => $email,
            'code' => $code,
            'expires_at' => $expiresAt->getTimestamp(),
        ], 900);

        $tempUser = (object) ['email' => $email, 'name' => 'Customer'];
        $verificationCodeForEmail = $code;
        dispatch(function () use ($email, $tempUser, $verificationCodeForEmail) {
            try {
                Mail::to($email)->send(new \App\Mail\EmailVerification($tempUser, $verificationCodeForEmail));
            } catch (\Throwable $e) {
                Log::error('Failed to send client lookup verification email: ' . $e->getMessage());
            }
        })->afterResponse();
    }

    private function findGuestBookingsByPhone(string $input)
    {
        $variants = [];
        $digits = preg_replace('/\D/', '', $input);

        $canonical = normalize_tanzania_phone_to_canonical($input);
        if ($canonical !== null) {
            $variants = array_merge($variants, tanzania_phone_booking_lookup_variants($canonical));
        }

        $legacy = normalize_tanzania_phone_for_booking($input);
        if ($legacy !== '') {
            $variants[] = $legacy;
            $legacyCanonical = normalize_tanzania_phone_to_canonical($legacy);
            if ($legacyCanonical !== null) {
                $variants = array_merge($variants, tanzania_phone_booking_lookup_variants($legacyCanonical));
            }
        }

        if ($digits !== '') {
            $variants[] = $digits;
            $variants[] = ltrim($input, '+');
        }

        $variants = array_values(array_unique(array_filter($variants)));
        $relations = ['bus.busname', 'bus.campany', 'route.via', 'schedule', 'campany', 'user', 'vender'];

        $bookings = Booking::with($relations)
            ->whereIn('customer_phone', $variants)
            ->orderByDesc('travel_date')
            ->orderByDesc('id')
            ->get();

        if ($bookings->isNotEmpty()) {
            return $bookings;
        }

        if ($canonical !== null && strlen($canonical) >= 12) {
            $subscriber = substr($canonical, -9);

            return Booking::with($relations)
                ->where('customer_phone', 'like', '%' . $subscriber)
                ->orderByDesc('travel_date')
                ->orderByDesc('id')
                ->get();
        }

        return collect();
    }

    private function findGuestBookingsByEmail(string $email)
    {
        return Booking::with(['bus.busname', 'bus.campany', 'route.via', 'schedule', 'campany', 'user', 'vender'])
            ->whereRaw('LOWER(customer_email) = ?', [strtolower($email)])
            ->orderByDesc('travel_date')
            ->orderByDesc('id')
            ->get();
    }

    // ── Account ─────────────────────────────────────────────────────────────

    public function profile(Request $request): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->fail('Unauthenticated.', 401);
        }

        return $this->ok(app(ClientBookingPresenter::class)->presentUser($user));
    }

    public function updateProfile(Request $request): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->fail('Unauthenticated.', 401);
        }

        $validator = Validator::make($request->all(), [
            'name' => 'sometimes|string|max:255',
            'email' => 'sometimes|email|max:255|unique:users,email,' . $user->id,
            'phone' => 'sometimes|nullable|string|max:30',
            'contact' => 'sometimes|nullable|string|max:30',
            'password' => 'sometimes|nullable|string|min:8|confirmed',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $updates = [];
        if ($request->filled('name')) {
            $name = trim((string) $request->input('name'));
            if ($name !== '') {
                $updates['name'] = $name;
            }
        }
        if ($request->filled('email')) {
            $updates['email'] = strtolower(trim((string) $request->input('email')));
        }
        if ($request->has('phone')) {
            $phone = trim((string) $request->input('phone', ''));
            if (Schema::hasColumn('users', 'phone')) {
                $updates['phone'] = $phone !== '' ? $phone : null;
            }
            if (!$request->has('contact')) {
                $updates['contact'] = $phone !== '' ? $phone : null;
            }
        }
        if ($request->has('contact')) {
            $contact = trim((string) $request->input('contact', ''));
            $updates['contact'] = $contact !== '' ? $contact : null;
        }
        if ($request->filled('password')) {
            $updates['password'] = Hash::make((string) $request->input('password'));
        }

        if (!empty($updates)) {
            $user->fill($updates);
            $user->save();
        }

        return $this->ok([
            'user' => app(ClientBookingPresenter::class)->presentUser($user->fresh()),
        ], 'Profile updated.');
    }

    public function changePassword(Request $request): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->fail('Unauthenticated.', 401);
        }

        $validator = Validator::make($request->all(), [
            'current_password' => 'required|string',
            'password' => 'required|string|min:8|confirmed',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        if (!Hash::check((string) $request->input('current_password'), (string) $user->password)) {
            $message = 'Current password is incorrect.';
            return $this->fail($message, 422, ['current_password' => [$message]]);
        }

        $user->password = Hash::make((string) $request->input('password'));
        $user->save();

        return $this->ok([], 'Password updated successfully.');
    }

    public function wallet(Request $request): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->fail('Unauthenticated.', 401);
        }

        $balance = (float) (TempWallet::where('user_id', $user->id)->value('amount') ?? 0);

        return $this->ok([
            'balance' => round($balance, 2),
            'currency' => 'TZS',
        ]);
    }

    // ── Round trips ─────────────────────────────────────────────────────────

    public function roundTripQuote(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'outbound_draft_id' => 'required|string',
            'return_draft_id' => 'required|string',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $user = $this->resolveUser($request);
        $outDraft = $this->findDraft($request, (string) $request->input('outbound_draft_id'), $user);
        $retDraft = $this->findDraft($request, (string) $request->input('return_draft_id'), $user);
        if (!$outDraft || !$retDraft) {
            return $this->fail('Draft not found or expired.', 404);
        }
        if (empty($outDraft['seats']) || empty($outDraft['quote_input'])
            || empty($retDraft['seats']) || empty($retDraft['quote_input'])) {
            return $this->fail('Complete both legs before requesting a round-trip quote.', 422);
        }

        try {
            [$outQuote, $retQuote, $walletBalance] = $this->computeRoundTripLegQuotes($outDraft, $retDraft, $user, null);
        } catch (\InvalidArgumentException $e) {
            return $this->fail($e->getMessage(), 422);
        } catch (\Throwable $e) {
            Log::error('Client API round-trip quote failed: ' . $e->getMessage());
            return $this->fail($e->getMessage() ?: 'Unable to calculate quote.', 422);
        }

        $outB = $outQuote['breakdown'];
        $retB = $retQuote['breakdown'];
        $combined = [
            'fare' => round($outB['fare'] + $retB['fare'], 2),
            'service_fee' => round($outB['service_fee'] + $retB['service_fee'], 2),
            'insurance_amount' => round($outB['insurance_amount'] + $retB['insurance_amount'], 2),
            'insurance_eligible' => (bool) ($outB['insurance_eligible'] || $retB['insurance_eligible']),
            'luggage_fee' => round($outB['luggage_fee'] + $retB['luggage_fee'], 2),
            'discount_code' => null,
            'discount_amount' => round($outB['discount_amount'] + $retB['discount_amount'], 2),
            'wallet_balance' => round($walletBalance, 2),
            'wallet_applied' => round($outB['wallet_applied'] + $retB['wallet_applied'], 2),
            'payable_total' => round($outB['payable_total'] + $retB['payable_total'], 2),
        ];

        $token = Str::random(48);
        Cache::put('client:rt:' . $token, [
            'outbound_draft_id' => (string) $outDraft['draft_id'],
            'return_draft_id' => (string) $retDraft['draft_id'],
            'user_id' => $user ? (int) $user->id : null,
            'guest_token' => $user ? null : $this->guestToken($request),
            'expires_at' => now()->addMinutes(45)->getTimestamp(),
        ], 2700);

        return $this->ok([
            'round_trip_token' => $token,
            'outbound' => [
                'draft_id' => (string) $outDraft['draft_id'],
                'breakdown' => $outB,
                'per_seat' => $outQuote['per_seat'],
                'warnings' => [],
            ],
            'return' => [
                'draft_id' => (string) $retDraft['draft_id'],
                'breakdown' => $retB,
                'per_seat' => $retQuote['per_seat'],
                'warnings' => [],
            ],
            'breakdown' => $combined,
            'total_payable' => $combined['payable_total'],
        ]);
    }

    public function roundTripBookings(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'round_trip_token' => 'required|string',
            'contactNumber' => 'required|string|max:30',
            'contactEmail' => 'nullable|email|max:255',
            'payment_method' => 'required|string',
            'payment_contact' => 'nullable|string|max:30',
            'resave_ticket' => 'nullable',
        ]);
        if ($validator->fails()) {
            return $this->validationFail($validator);
        }

        $user = $this->resolveUser($request);
        $token = (string) $request->input('round_trip_token');
        $entry = Cache::get('client:rt:' . $token);
        $expiredMessage = 'Round-trip quote expired. Please get a new quote.';
        if (!is_array($entry) || (($entry['expires_at'] ?? 0) < now()->getTimestamp())) {
            Cache::forget('client:rt:' . $token);
            return $this->fail($expiredMessage, 422);
        }
        if (!empty($entry['user_id'])) {
            if (!$user || (int) $user->id !== (int) $entry['user_id']) {
                return $this->fail('Round-trip quote not found or expired.', 404);
            }
        } else {
            $guestToken = $this->guestToken($request);
            if (empty($entry['guest_token']) || !$guestToken || !hash_equals((string) $entry['guest_token'], $guestToken)) {
                return $this->fail('Round-trip quote not found or expired.', 404);
            }
        }

        $outDraft = $this->findDraft($request, (string) $entry['outbound_draft_id'], $user);
        $retDraft = $this->findDraft($request, (string) $entry['return_draft_id'], $user);
        if (!$outDraft || !$retDraft) {
            return $this->fail('Round-trip quote expired. Please get a new quote.', 422);
        }
        if (empty($outDraft['seats']) || empty($outDraft['quote_input'])
            || empty($retDraft['seats']) || empty($retDraft['quote_input'])) {
            return $this->fail('Complete both legs before booking.', 422);
        }

        $method = strtolower(trim((string) $request->input('payment_method')));
        $isCustomer = $user && strtolower((string) $user->role) === 'customer';
        $allowedMethods = $isCustomer ? ClientPaymentService::CUSTOMER_METHODS : ClientPaymentService::GATEWAY_METHODS;
        if (!in_array($method, $allowedMethods, true)) {
            if (in_array($method, ['wallet', 'cash', 'resave'], true)) {
                $message = $user && !$isCustomer
                    ? 'Please sign in with a customer account to use this payment method.'
                    : 'Please sign in to use this payment method.';
                return $this->fail($message, 422);
            }
            return $this->fail(__('all.invalid_payment_method') ?: 'Invalid payment method.', 422);
        }
        $isResave = $method === 'resave' || $request->boolean('resave_ticket');
        if ($isResave && !$isCustomer) {
            return $this->fail('Please sign in with a customer account to resave a ticket.', 422);
        }

        $walletMode = $method === 'wallet' ? 'wallet' : ($isResave ? 'resave' : null);
        try {
            [$outQuote, $retQuote, $walletBalance] = $this->computeRoundTripLegQuotes($outDraft, $retDraft, $user, $walletMode);
        } catch (\InvalidArgumentException $e) {
            return $this->fail($e->getMessage(), 422);
        } catch (\Throwable $e) {
            Log::error('Client API round-trip booking quote failed: ' . $e->getMessage());
            return $this->fail($e->getMessage() ?: 'Unable to calculate quote.', 422);
        }

        $combinedPayable = round(
            (float) $outQuote['breakdown']['payable_total'] + (float) $retQuote['breakdown']['payable_total'],
            2
        );
        if ($method === 'wallet' && $combinedPayable > 0.0001) {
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

        // Seat availability for both legs.
        foreach ([[$outDraft, $outQuote], [$retDraft, $retQuote]] as [$legDraft, $legQuote]) {
            $booked = $this->bookedSeatsForDraft($legDraft);
            if (!empty(array_intersect($legDraft['seats'], $booked))) {
                return $this->fail(
                    __('all.seats_no_longer_available') ?: 'Selected seats are no longer available.',
                    422,
                    ['selected_seats' => [__('all.seats_no_longer_available') ?: 'Selected seats are no longer available.']]
                );
            }
        }
        if ((int) $outDraft['bus_id'] === (int) $retDraft['bus_id']
            && (string) $outDraft['travel_date'] === (string) $retDraft['travel_date']
            && !empty(array_intersect($outDraft['seats'], $retDraft['seats']))) {
            return $this->fail(
                __('all.seats_no_longer_available') ?: 'Selected seats are no longer available.',
                422
            );
        }

        $outInput = $outDraft['quote_input'];
        $retInput = $retDraft['quote_input'];
        $outInput['wallet_apply'] = (float) $outQuote['breakdown']['wallet_applied'] > 0;
        $retInput['wallet_apply'] = (float) $retQuote['breakdown']['wallet_applied'] > 0;
        if ($walletMode === 'resave') {
            $outInput['wallet_apply'] = false;
            $retInput['wallet_apply'] = false;
        }
        if ($walletMode === 'wallet') {
            $outInput['wallet_apply'] = true;
            $retInput['wallet_apply'] = true;
        }

        $b1 = null;
        $b2 = null;
        $totalWallet = round(
            (float) $outQuote['breakdown']['wallet_applied'] + (float) $retQuote['breakdown']['wallet_applied'],
            2
        );
        $resavedUntil = now()->addDay();
        try {
            DB::transaction(function () use (
                &$b1, &$b2, $outDraft, $retDraft, $outQuote, $retQuote, $outInput, $retInput,
                $contactPhone, $contactEmail, $user, $method, $isResave, $totalWallet, $resavedUntil
            ) {
                if ($totalWallet > 0) {
                    if (!$user) {
                        throw new \RuntimeException('Wallet payment requires a signed-in customer account.');
                    }
                    $this->deductWalletCredit((int) $user->id, $totalWallet);
                }
                $contact = ['phone' => $contactPhone, 'email' => $contactEmail];
                $b1 = $this->createBookingFromDraft($outDraft, $outQuote, $outInput, $contact, $user, $method, $isResave);
                $b2 = $this->createBookingFromDraft($retDraft, $retQuote, $retInput, $contact, $user, $method, $isResave);
                if ($isResave) {
                    $groupRef = round_trip_resaved_group_prefix() . strtoupper((string) Str::uuid());
                    foreach ([$b1, $b2] as $leg) {
                        $leg->update([
                            'transaction_ref_id' => $groupRef,
                            'resaved_until' => $resavedUntil,
                        ]);
                    }
                }
            });
        } catch (\Throwable $e) {
            Log::warning('Client API round-trip booking creation failed: ' . $e->getMessage());
            return $this->fail($e->getMessage() ?: 'Unable to create booking.', 422);
        }

        $this->forgetDraft((string) $outDraft['draft_id']);
        $this->forgetDraft((string) $retDraft['draft_id']);
        Cache::forget('client:rt:' . $token);
        if (!$user) {
            $this->rememberGuestBooking($request, (int) $b1->id);
            $this->rememberGuestBooking($request, (int) $b2->id);
        }

        if ($isResave) {
            $paymentResult = [
                'payment_status' => 'resaved',
                'payment' => [
                    'method' => 'resave',
                    'status' => 'resaved',
                    'message' => __('all.ticket_resaved_success_24h') ?: 'Ticket resaved for 24 hours.',
                ],
                'resaved_until' => $resavedUntil->toIso8601String(),
            ];
        } else {
            try {
                $paymentResult = app(ClientPaymentService::class)->startRoundTrip(
                    $b1->fresh(),
                    $b2->fresh(),
                    $method,
                    $paymentPhone
                );
            } catch (\Throwable $e) {
                Log::warning('Client API round-trip payment initiation failed: ' . $e->getMessage(), [
                    'booking1_id' => $b1->id,
                    'booking2_id' => $b2->id,
                ]);
                return $this->fail(
                    'Bookings ' . $b1->booking_code . ' and ' . $b2->booking_code
                    . ' were saved, but payment could not start: ' . $e->getMessage(),
                    422
                );
            }
        }

        $presenter = app(ClientBookingPresenter::class);
        $fresh1 = $b1->fresh();
        $fresh2 = $b2->fresh();

        return $this->ok([
            'booking1_id' => (int) $fresh1->id,
            'booking2_id' => (int) $fresh2->id,
            'booking_1_id' => (int) $fresh1->id,
            'booking_2_id' => (int) $fresh2->id,
            'payment_status' => (string) ($paymentResult['payment_status'] ?? $fresh1->payment_status),
            'payment' => $paymentResult['payment'] ?? null,
            'resaved_until' => $paymentResult['resaved_until'] ?? null,
            'legs' => [
                $presenter->presentBooking($fresh1),
                $presenter->presentBooking($fresh2),
            ],
        ]);
    }

    public function roundTripStatus(Request $request, $b1, $b2): JsonResponse
    {
        $booking1 = Booking::find((int) $b1);
        $booking2 = Booking::find((int) $b2);
        if (!$booking1 || !$booking2
            || !$this->authorizeBooking($request, $booking1)
            || !$this->authorizeBooking($request, $booking2)) {
            return $this->fail(__('all.booking_not_found') ?: 'Booking not found.', 404);
        }

        $s1 = (string) $booking1->payment_status;
        $s2 = (string) $booking2->payment_status;
        $paidLike = fn (string $s) => in_array($s, ['Paid', 'Reserved', 'Completed'], true);

        if ($paidLike($s1) && $paidLike($s2)) {
            $combined = 'Paid';
        } elseif ($s1 === 'resaved' && $s2 === 'resaved') {
            $combined = 'resaved';
        } elseif (in_array($s1, ['Cancel', 'Cancelled'], true) || in_array($s2, ['Cancel', 'Cancelled'], true)) {
            $combined = 'Cancel';
        } elseif ($s1 === 'Fail' && $s2 === 'Fail') {
            $combined = 'Fail';
        } elseif (in_array($s1, ['Unpaid', 'Fail', 'resaved'], true) || in_array($s2, ['Unpaid', 'Fail', 'resaved'], true)) {
            $combined = 'Unpaid';
        } elseif ($paidLike($s1)) {
            $combined = $s1;
        } elseif ($paidLike($s2)) {
            $combined = $s2;
        } else {
            $combined = $s1;
        }

        $presenter = app(ClientBookingPresenter::class);

        return $this->ok([
            'payment_status' => $combined,
            'legs' => [
                $presenter->presentBookingStatus($booking1),
                $presenter->presentBookingStatus($booking2),
            ],
        ]);
    }

    /**
     * Compute both leg quotes with sequential wallet allocation.
     *
     * @param  string|null  $walletMode  null|'wallet'|'resave'
     * @return array{0: array, 1: array, 2: float}
     */
    private function computeRoundTripLegQuotes(array $outDraft, array $retDraft, ?User $user, ?string $walletMode): array
    {
        $walletBalance = 0.0;
        $isCustomer = $user && strtolower((string) $user->role) === 'customer';
        if ($isCustomer) {
            $walletBalance = round((float) (TempWallet::where('user_id', $user->id)->value('amount') ?? 0), 2);
        }

        $outInput = $outDraft['quote_input'];
        $retInput = $retDraft['quote_input'];
        if ($walletMode === 'resave') {
            $outInput['wallet_apply'] = false;
            $retInput['wallet_apply'] = false;
        } elseif ($walletMode === 'wallet') {
            $outInput['wallet_apply'] = true;
            $retInput['wallet_apply'] = true;
        }

        $outQuote = $this->computeQuote($outDraft, $outInput, $user, $walletBalance);
        $outWallet = (float) ($outQuote['breakdown']['wallet_applied'] ?? 0);
        $retQuote = $this->computeQuote($retDraft, $retInput, $user, max(0.0, $walletBalance - $outWallet));

        // Keep the customers-facing wallet_balance consistent on the return leg.
        $retQuote['breakdown']['wallet_balance'] = $walletBalance;

        return [$outQuote, $retQuote, $walletBalance];
    }
}
