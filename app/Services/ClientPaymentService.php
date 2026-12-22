<?php

namespace App\Services;

use App\Http\Controllers\AirtelPaymentController;
use App\Http\Controllers\ClickPesaController;
use App\Http\Controllers\PDOController;
use App\Http\Controllers\TigosecureController;
use App\Models\Booking;
use App\Models\Setting;
use App\Models\TempWallet;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use RuntimeException;

/**
 * Initiates and settles payments for the mobile client API.
 *
 * Returned shape:
 *   [
 *     'payment_status' => string,
 *     'payment'        => ['method' => string, 'status' => pending|paid|redirect|ussd_sent|resaved, ...],
 *     'resaved_until'  => ?string,
 *   ]
 */
class ClientPaymentService
{
    public const GATEWAY_METHODS = ['clickpesa', 'mixx', 'dpo', 'airtel'];
    public const CUSTOMER_METHODS = ['clickpesa', 'mixx', 'dpo', 'airtel', 'wallet', 'cash', 'resave'];

    /**
     * Payment methods the client API accepts for the current settings.
     * `test_mode` is only exposed while the admin test-mode flag is enabled.
     */
    public static function methodsFor(bool $isCustomer): array
    {
        $methods = $isCustomer ? self::CUSTOMER_METHODS : self::GATEWAY_METHODS;
        if (Setting::isTestMode()) {
            array_unshift($methods, 'test_mode');
        }
        return $methods;
    }

    public function startSingle(Booking $booking, string $method, ?string $phone = null): array
    {
        $method = strtolower(trim($method));
        $phone = $phone ?: $booking->customer_phone;
        $email = $booking->customer_email ?: '';
        $name = $booking->customer_name ?: 'Customer';
        $testMode = Setting::isTestMode();

        $allowed = self::CUSTOMER_METHODS;
        if ($testMode) {
            $allowed[] = 'test_mode';
        }
        if (!in_array($method, $allowed, true)) {
            if ($method === 'test_mode') {
                throw new RuntimeException('Test mode is not enabled.');
            }
            throw new RuntimeException(__('all.invalid_payment_method') ?: 'Invalid payment method.');
        }

        if ($method === 'resave') {
            return $this->markResavedSingle($booking);
        }

        if ($testMode) {
            $ref = 'TEST-' . strtoupper(Str::random(10));
            $settled = $this->settleSingleNow($booking, 'test_mode', $ref);

            return [
                'payment_status' => (string) $settled->payment_status,
                'payment' => [
                    'method' => $method,
                    'status' => 'paid',
                    'message' => 'Payment completed in test mode.',
                ],
                'resaved_until' => null,
            ];
        }

        if ($method === 'wallet') {
            $settled = $this->settleSingleWithWallet($booking, (int) $booking->user_id);

            return [
                'payment_status' => (string) $settled->payment_status,
                'payment' => [
                    'method' => 'wallet',
                    'status' => 'paid',
                    'message' => 'Payment completed from your wallet.',
                ],
                'resaved_until' => null,
            ];
        }

        if ($method === 'cash') {
            $settled = $this->settleSingleNow(
                $booking,
                'cash',
                'CASH-' . strtoupper((string) $booking->booking_code)
            );

            return [
                'payment_status' => (string) $settled->payment_status,
                'payment' => [
                    'method' => 'cash',
                    'status' => 'paid',
                    'message' => 'Cash booking confirmed. Pay the bus company before departure.',
                ],
                'resaved_until' => null,
            ];
        }

        $amount = max(0, round((float) $booking->amount));
        if ($amount <= 0) {
            // Nothing left to charge — wallet already covered the booking.
            $settled = $this->settleSingleNow($booking, $method, strtoupper($booking->booking_code . '-' . time()));

            return [
                'payment_status' => (string) $settled->payment_status,
                'payment' => [
                    'method' => $method,
                    'status' => 'paid',
                    'message' => 'Payment completed.',
                ],
                'resaved_until' => null,
            ];
        }

        if ($method === 'clickpesa') {
            $normalized = ClickPesaController::normalizeTanzaniaMsisdnForClickPesa((string) $phone);
            if (!$normalized['ok']) {
                throw new RuntimeException($normalized['error'] ?? 'Invalid mobile money number.');
            }
            $orderId = preg_replace('/[^a-zA-Z0-9]/', '', $booking->booking_code . time());
            $gateway = new ClickPesaController();
            $response = $gateway->createCheckoutSession([
                'amount' => $amount,
                'order_id' => $orderId,
                'phone' => $normalized['phone'],
                'first_name' => $name,
                'last_name' => '',
                'email' => $email,
            ]);
            if (is_string($response)) {
                throw new RuntimeException($response);
            }
            $booking->update([
                'payment_method' => 'clickpesa',
                'transaction_ref_id' => $response->orderReference ?? $orderId,
                'external_ref_id' => $response->id ?? null,
            ]);

            return [
                'payment_status' => (string) $booking->fresh()->payment_status,
                'payment' => [
                    'method' => 'clickpesa',
                    'status' => 'ussd_sent',
                    'message' => 'Payment request sent to ' . $normalized['phone'] . '. Approve the prompt on your phone.',
                    'instructions' => 'Approve the ClickPesa payment prompt on your phone to complete the booking.',
                ],
                'resaved_until' => null,
            ];
        }

        if ($method === 'mixx') {
            $normalizedPhone = normalize_tanzania_phone_to_canonical((string) $phone) ?: (string) $phone;
            try {
                $tigo = new TigosecureController();
                $result = $tigo->payment([
                    'account' => $normalizedPhone,
                    'countryCode' => '255',
                    'country' => 'TZA',
                    'firstName' => $name,
                    'lastName' => '',
                    'email' => $email,
                    'amount' => $amount,
                    'currency' => 'TZS',
                ]);
            } catch (\Throwable $e) {
                throw new RuntimeException('Mixx payment initiation failed: ' . $e->getMessage());
            }
            $booking->update([
                'payment_method' => 'mixx',
                'transaction_ref_id' => $result['transactionRefId'] ?? null,
            ]);

            return [
                'payment_status' => (string) $booking->fresh()->payment_status,
                'payment' => [
                    'method' => 'mixx',
                    'status' => 'redirect',
                    'redirect_url' => $result['redirectUrl'] ?? null,
                    'message' => 'Complete the payment on the Mixx payment page.',
                ],
                'resaved_until' => null,
            ];
        }

        if ($method === 'dpo') {
            $xcode = $this->generateXcode();
            $booking->update([
                'payment_method' => 'dpo',
                'transaction_ref_id' => $xcode,
            ]);
            try {
                $dpo = new PDOController();
                $link = $dpo->createPaymentLink(
                    $amount,
                    $name,
                    $name,
                    (string) $phone,
                    $email,
                    $xcode
                );
            } catch (\Throwable $e) {
                throw new RuntimeException('DPO payment initiation failed: ' . $e->getMessage());
            }

            return [
                'payment_status' => (string) $booking->fresh()->payment_status,
                'payment' => [
                    'method' => 'dpo',
                    'status' => 'redirect',
                    'redirect_url' => $link,
                    'message' => 'Complete the payment on the DPO payment page.',
                ],
                'resaved_until' => null,
            ];
        }

        if ($method === 'airtel') {
            $booking->update([
                'payment_method' => 'airtel',
                'transaction_ref_id' => $booking->booking_code,
            ]);
            $this->initiateAirtel($amount, (string) $phone, (string) $booking->booking_code);

            return [
                'payment_status' => (string) $booking->fresh()->payment_status,
                'payment' => [
                    'method' => 'airtel',
                    'status' => 'ussd_sent',
                    'message' => 'Payment request sent to your Airtel number. Approve the prompt on your phone.',
                    'instructions' => 'Approve the Airtel Money prompt on your phone to complete the booking.',
                ],
                'resaved_until' => null,
            ];
        }

        throw new RuntimeException('Unsupported payment method.');
    }

    public function startRoundTrip(Booking $b1, Booking $b2, string $method, ?string $phone = null): array
    {
        $method = strtolower(trim($method));
        $phone = $phone ?: $b1->customer_phone;
        $email = $b1->customer_email ?: '';
        $name = $b1->customer_name ?: 'Customer';

        $testMode = Setting::isTestMode();
        $allowed = self::CUSTOMER_METHODS;
        if ($testMode) {
            $allowed[] = 'test_mode';
        }
        if (!in_array($method, $allowed, true)) {
            if ($method === 'test_mode') {
                throw new RuntimeException('Test mode is not enabled.');
            }
            throw new RuntimeException(__('all.invalid_payment_method') ?: 'Invalid payment method.');
        }

        if ($method === 'resave') {
            $groupRef = round_trip_resaved_group_prefix() . strtoupper((string) Str::uuid());
            foreach ([$b1, $b2] as $leg) {
                $leg->update([
                    'payment_status' => 'resaved',
                    'resaved_until' => now()->addDay(),
                    'transaction_ref_id' => $groupRef,
                    'payment_method' => $leg->payment_method ?: null,
                ]);
            }

            return [
                'payment_status' => 'resaved',
                'payment' => [
                    'method' => 'resave',
                    'status' => 'resaved',
                    'message' => __('all.ticket_resaved_success_24h') ?: 'Ticket resaved for 24 hours.',
                ],
                'resaved_until' => now()->addDay()->toIso8601String(),
            ];
        }

        if ($testMode) {
            [$s1, $s2] = $this->settleBothNow($b1, $b2, 'test_mode', 'TEST-' . strtoupper(Str::random(10)));

            return [
                'payment_status' => 'Paid',
                'payment' => ['method' => $method, 'status' => 'paid', 'message' => 'Payment completed in test mode.'],
                'resaved_until' => null,
                'booking1' => $s1,
                'booking2' => $s2,
            ];
        }

        if ($method === 'wallet') {
            [$s1, $s2] = $this->settleBothWithWallet($b1, $b2, (int) $b1->user_id);

            return [
                'payment_status' => 'Paid',
                'payment' => ['method' => 'wallet', 'status' => 'paid', 'message' => 'Payment completed from your wallet.'],
                'resaved_until' => null,
                'booking1' => $s1,
                'booking2' => $s2,
            ];
        }

        if ($method === 'cash') {
            $ref = 'RCASH-' . strtoupper((string) $b1->booking_code . '-' . (string) $b2->booking_code);
            [$s1, $s2] = $this->settleBothNow($b1, $b2, 'cash', $ref);

            return [
                'payment_status' => 'Paid',
                'payment' => [
                    'method' => 'cash',
                    'status' => 'paid',
                    'message' => 'Cash booking confirmed. Pay the bus company before departure.',
                ],
                'resaved_until' => null,
                'booking1' => $s1,
                'booking2' => $s2,
            ];
        }

        $total = max(0, round((float) $b1->amount + (float) $b2->amount));

        if ($total <= 0) {
            [$s1, $s2] = $this->settleBothNow($b1, $b2, $method, strtoupper($b1->booking_code . $b2->booking_code . '-' . time()));

            return [
                'payment_status' => 'Paid',
                'payment' => ['method' => $method, 'status' => 'paid', 'message' => 'Payment completed.'],
                'resaved_until' => null,
                'booking1' => $s1,
                'booking2' => $s2,
            ];
        }

        if ($method === 'airtel') {
            // Airtel prompts are tied to a single booking reference, so prompt each leg.
            $lastPrompt = null;
            foreach ([$b1, $b2] as $leg) {
                $legAmount = max(0, round((float) $leg->amount));
                if ($legAmount <= 0) {
                    continue;
                }
                $leg->update([
                    'payment_method' => 'airtel',
                    'transaction_ref_id' => $leg->booking_code,
                ]);
                $lastPrompt = $this->initiateAirtel($legAmount, (string) $phone, (string) $leg->booking_code);
            }

            return [
                'payment_status' => (string) $b1->fresh()->payment_status,
                'payment' => [
                    'method' => 'airtel',
                    'status' => 'ussd_sent',
                    'message' => 'Payment requests sent to your Airtel number for both trips. Approve the prompts on your phone.',
                    'instructions' => $lastPrompt ?: 'Approve the Airtel Money prompts on your phone.',
                ],
                'resaved_until' => null,
                'booking1' => $b1->fresh(),
                'booking2' => $b2->fresh(),
            ];
        }

        if ($method === 'clickpesa') {
            $normalized = ClickPesaController::normalizeTanzaniaMsisdnForClickPesa((string) $phone);
            if (!$normalized['ok']) {
                throw new RuntimeException($normalized['error'] ?? 'Invalid mobile money number.');
            }
            $orderId = preg_replace('/[^a-zA-Z0-9]/', '', $b1->booking_code . $b2->booking_code . time());
            $gateway = new ClickPesaController();
            $response = $gateway->createCheckoutSession([
                'amount' => $total,
                'order_id' => $orderId,
                'phone' => $normalized['phone'],
                'first_name' => $name,
                'last_name' => '',
                'email' => $email,
            ]);
            if (is_string($response)) {
                throw new RuntimeException($response);
            }
            $ref = $response->orderReference ?? $orderId;
            foreach ([$b1, $b2] as $leg) {
                $leg->update([
                    'payment_method' => 'clickpesa',
                    'transaction_ref_id' => $ref,
                    'external_ref_id' => $response->id ?? null,
                ]);
            }

            return [
                'payment_status' => (string) $b1->fresh()->payment_status,
                'payment' => [
                    'method' => 'clickpesa',
                    'status' => 'ussd_sent',
                    'message' => 'Payment request sent to ' . $normalized['phone'] . '. Approve the prompt on your phone.',
                    'instructions' => 'Approve the ClickPesa payment prompt on your phone to complete the booking.',
                ],
                'resaved_until' => null,
            ];
        }

        if ($method === 'mixx') {
            $normalizedPhone = normalize_tanzania_phone_to_canonical((string) $phone) ?: (string) $phone;
            try {
                $tigo = new TigosecureController();
                $result = $tigo->payment([
                    'account' => $normalizedPhone,
                    'countryCode' => '255',
                    'country' => 'TZA',
                    'firstName' => $name,
                    'lastName' => '',
                    'email' => $email,
                    'amount' => $total,
                    'currency' => 'TZS',
                ]);
            } catch (\Throwable $e) {
                throw new RuntimeException('Mixx payment initiation failed: ' . $e->getMessage());
            }
            foreach ([$b1, $b2] as $leg) {
                $leg->update([
                    'payment_method' => 'mixx',
                    'transaction_ref_id' => $result['transactionRefId'] ?? null,
                ]);
            }

            return [
                'payment_status' => (string) $b1->fresh()->payment_status,
                'payment' => [
                    'method' => 'mixx',
                    'status' => 'redirect',
                    'redirect_url' => $result['redirectUrl'] ?? null,
                    'message' => 'Complete the payment on the Mixx payment page.',
                ],
                'resaved_until' => null,
            ];
        }

        if ($method === 'dpo') {
            $xcode = $this->generateXcode();
            foreach ([$b1, $b2] as $leg) {
                $leg->update([
                    'payment_method' => 'dpo',
                    'transaction_ref_id' => $xcode,
                ]);
            }
            try {
                $dpo = new PDOController();
                $link = $dpo->createPaymentLink(
                    $total,
                    $name,
                    $name,
                    (string) $phone,
                    $email,
                    $xcode
                );
            } catch (\Throwable $e) {
                throw new RuntimeException('DPO payment initiation failed: ' . $e->getMessage());
            }

            return [
                'payment_status' => (string) $b1->fresh()->payment_status,
                'payment' => [
                    'method' => 'dpo',
                    'status' => 'redirect',
                    'redirect_url' => $link,
                    'message' => 'Complete the payment on the DPO payment page.',
                ],
                'resaved_until' => null,
            ];
        }

        throw new RuntimeException('Unsupported payment method.');
    }

    private function markResavedSingle(Booking $booking): array
    {
        $booking->update([
            'payment_status' => 'resaved',
            'resaved_until' => $booking->resaved_until ?: now()->addDay(),
        ]);

        return [
            'payment_status' => 'resaved',
            'payment' => [
                'method' => 'resave',
                'status' => 'resaved',
                'message' => __('all.ticket_resaved_success_24h') ?: 'Ticket resaved for 24 hours.',
            ],
            'resaved_until' => $booking->fresh()->resaved_until ? (string) $booking->fresh()->resaved_until : null,
        ];
    }

    private function initiateAirtel(float $amount, string $phone, string $bookingCode): string
    {
        try {
            $controller = new AirtelPaymentController();
            $request = Request::create('/api/airtel/booking-payment', 'POST', [
                'amount' => $amount,
                'phone_number' => $phone,
                'booking_code' => $bookingCode,
            ]);
            $response = $controller->initiateBookingPayment($request);
            $data = method_exists($response, 'getData') ? $response->getData(true) : json_decode($response->getContent(), true);
        } catch (\Throwable $e) {
            throw new RuntimeException('Airtel payment initiation failed: ' . $e->getMessage());
        }

        if (!is_array($data) || ($data['status'] ?? null) !== 'success') {
            $message = is_array($data)
                ? ($data['message'] ?? (is_array($data['errors'] ?? null) ? implode(' ', \Illuminate\Support\Arr::flatten($data['errors'])) : 'Airtel payment initiation failed.'))
                : 'Airtel payment initiation failed.';
            throw new RuntimeException((string) $message);
        }

        return (string) ($data['message'] ?? 'Approve the payment prompt on your phone.');
    }

    private function generateXcode(): string
    {
        $chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
        $code = '';
        for ($i = 0; $i < 8; $i++) {
            $code .= $chars[random_int(0, strlen($chars) - 1)];
        }

        return $code . '-' . random_int(100, 999);
    }

    private function settleSingleNow(Booking $booking, string $method, string $ref): Booking
    {
        $settled = null;
        DB::transaction(function () use ($booking, $method, $ref, &$settled) {
            $locked = Booking::lockForUpdate()->find($booking->id);
            if (!$locked) {
                throw new RuntimeException('Booking not found.');
            }
            if (!in_array($locked->payment_status, ['Unpaid', 'resaved', 'Fail', 'Failed'], true)) {
                $settled = $locked;
                return;
            }
            $locked->update(['payment_status' => 'Unpaid']);

            $service = app(BookingSettlementService::class);
            $result = $service->settlePaidBooking($locked, [
                'trans_status' => 'success',
                'trans_token' => $ref,
                'payment_method' => $method,
                'cancel_amount' => 0,
                'skip_cancel_wallet_consumption' => true,
            ]);
            Booking::whereKey($locked->id)->update(['transaction_ref_id' => $ref]);
            $settled = $result['booking'];
        });

        $this->fiscalize($settled);

        return $settled->fresh();
    }

    private function settleBothNow(Booking $b1, Booking $b2, string $method, string $ref): array
    {
        $settled1 = null;
        $settled2 = null;
        DB::transaction(function () use ($b1, $b2, $method, $ref, &$settled1, &$settled2) {
            $locked1 = Booking::lockForUpdate()->find($b1->id);
            $locked2 = Booking::lockForUpdate()->find($b2->id);
            if (!$locked1 || !$locked2) {
                throw new RuntimeException('Booking not found.');
            }
            $service = app(BookingSettlementService::class);
            foreach ([$locked1, $locked2] as $idx => $leg) {
                if (!in_array($leg->payment_status, ['Unpaid', 'resaved', 'Fail', 'Failed'], true)) {
                    if ($idx === 0) {
                        $settled1 = $leg;
                    } else {
                        $settled2 = $leg;
                    }
                    continue;
                }
                if (in_array($leg->payment_status, ['Fail', 'Failed'], true)) {
                    $leg->update(['payment_status' => 'Unpaid']);
                }
                $result = $service->settlePaidBooking($leg, [
                    'trans_status' => 'success',
                    'trans_token' => $ref,
                    'payment_method' => $method,
                    'cancel_amount' => 0,
                    'skip_cancel_wallet_consumption' => true,
                ]);
                Booking::whereKey($leg->id)->update(['transaction_ref_id' => $ref]);
                if ($idx === 0) {
                    $settled1 = $result['booking'];
                } else {
                    $settled2 = $result['booking'];
                }
            }
        });

        $this->fiscalize($settled1);
        $this->fiscalize($settled2);

        return [$settled1->fresh(), $settled2->fresh()];
    }

    private function settleSingleWithWallet(Booking $booking, int $userId): Booking
    {
        if ($userId <= 0) {
            throw new RuntimeException('Wallet payment requires a signed-in customer account.');
        }

        $settled = null;
        DB::transaction(function () use ($booking, $userId, &$settled) {
            $locked = Booking::lockForUpdate()->find($booking->id);
            if (!$locked) {
                throw new RuntimeException('Booking not found.');
            }
            if (!in_array($locked->payment_status, ['Unpaid', 'resaved'], true)) {
                $settled = $locked;
                return;
            }
            $remaining = max(0, round((float) $locked->amount, 2));
            $wallet = TempWallet::where('user_id', $userId)->lockForUpdate()->first();
            $balance = (float) ($wallet->amount ?? 0);
            if ($remaining > 0.0001) {
                if (!$wallet || $balance + 0.0001 < $remaining) {
                    throw new RuntimeException('Insufficient wallet balance.');
                }
            }

            $service = app(BookingSettlementService::class);
            $ref = 'WALLET-' . strtoupper((string) $locked->booking_code);
            $result = $service->settlePaidBooking($locked, [
                'trans_status' => 'success',
                'trans_token' => $ref,
                'payment_method' => 'wallet',
                'cancel_amount' => 0,
                'skip_cancel_wallet_consumption' => true,
            ]);
            Booking::whereKey($locked->id)->update(['transaction_ref_id' => $ref]);
            if ($wallet && $remaining > 0) {
                $wallet->update(['amount' => max(0, $balance - $remaining)]);
            }
            $settled = $result['booking'];
        });

        $this->fiscalize($settled);

        return $settled->fresh();
    }

    /**
     * Wallet was already deducted at booking creation (wallet_applied).
     * Any remaining balance on the booking must also be covered by the wallet.
     */
    private function settleBothWithWallet(Booking $b1, Booking $b2, int $userId): array
    {
        if ($userId <= 0) {
            throw new RuntimeException('Wallet payment requires a signed-in customer account.');
        }

        $settled1 = null;
        $settled2 = null;
        DB::transaction(function () use ($b1, $b2, $userId, &$settled1, &$settled2) {
            $locked1 = Booking::lockForUpdate()->find($b1->id);
            $locked2 = Booking::lockForUpdate()->find($b2->id);
            if (!$locked1 || !$locked2) {
                throw new RuntimeException('Booking not found.');
            }
            $remaining = 0.0;
            foreach ([$locked1, $locked2] as $leg) {
                if (in_array($leg->payment_status, ['Unpaid', 'resaved'], true)) {
                    $remaining += max(0, round((float) $leg->amount, 2));
                }
            }
            $wallet = TempWallet::where('user_id', $userId)->lockForUpdate()->first();
            $balance = (float) ($wallet->amount ?? 0);
            if ($remaining > 0.0001) {
                if (!$wallet || $balance + 0.0001 < $remaining) {
                    throw new RuntimeException('Insufficient wallet balance.');
                }
            }

            $service = app(BookingSettlementService::class);
            $ref = 'RWALLET-' . strtoupper((string) $locked1->booking_code . '-' . (string) $locked2->booking_code);
            foreach ([$locked1, $locked2] as $idx => $leg) {
                if (!in_array($leg->payment_status, ['Unpaid', 'resaved'], true)) {
                    if ($idx === 0) {
                        $settled1 = $leg;
                    } else {
                        $settled2 = $leg;
                    }
                    continue;
                }
                $result = $service->settlePaidBooking($leg, [
                    'trans_status' => 'success',
                    'trans_token' => $ref,
                    'payment_method' => 'wallet',
                    'cancel_amount' => 0,
                    'skip_cancel_wallet_consumption' => true,
                ]);
                Booking::whereKey($leg->id)->update(['transaction_ref_id' => $ref]);
                if ($idx === 0) {
                    $settled1 = $result['booking'];
                } else {
                    $settled2 = $result['booking'];
                }
            }
            if ($wallet && $remaining > 0) {
                $wallet->update(['amount' => max(0, $balance - $remaining)]);
            }
        });

        $this->fiscalize($settled1);
        $this->fiscalize($settled2);

        return [$settled1->fresh(), $settled2->fresh()];
    }

    private function fiscalize(?Booking $booking): void
    {
        if (!$booking) {
            return;
        }
        try {
            $tra = new TraVfdService();
            $tra->fiscalize($booking->refresh());
        } catch (\Throwable $e) {
            Log::error('Client API payment TRA fiscalization failed: ' . $e->getMessage(), [
                'booking_id' => $booking->id ?? null,
            ]);
        }
    }
}
