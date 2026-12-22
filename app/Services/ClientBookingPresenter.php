<?php

namespace App\Services;

use App\Http\Controllers\ConstData;
use App\Models\Booking;
use App\Models\Setting;
use App\Models\User;
use Carbon\Carbon;

/**
 * Shapes bookings/users into the JSON payloads consumed by mobile/bushire_client.
 */
class ClientBookingPresenter
{
    public function presentBooking(Booking $booking): array
    {
        $booking->loadMissing([
            'bus.busname',
            'bus.campany.busOwnerAccount',
            'bus.route',
            'route.via',
            'route.points.city',
            'route_name.via',
            'schedule',
            'campany.busOwnerAccount',
            'user',
            'vender',
            'discounta',
            'excessLuggageEscrow',
        ]);

        $status = (string) $booking->payment_status;
        $paidLike = in_array($status, ['Paid', 'Reserved', 'Completed'], true);
        $resaved = $status === 'resaved';

        $bus = $booking->bus;
        $companyName = $bus?->busname?->name ?? $bus?->campany?->name ?? $booking->campany?->name ?? '';
        $route = $booking->route_name ?? $booking->route;
        $viaNames = [];
        if ($route?->via?->name) {
            $viaNames = app(RouteSearchService::class)->parseViaCities($route->via->name);
        }

        $routeFrom = $booking->search_from ?: ($route?->from ?? '');
        $routeTo = $booking->search_to ?: ($route?->to ?? '');
        $busRoute = $bus?->route;
        $busRouteFrom = $busRoute?->from ?: ($booking->schedule?->from ?: $routeFrom);
        $busRouteTo = $busRoute?->to ?: ($booking->schedule?->to ?: $routeTo);

        $seats = array_values(array_filter(array_map('trim', explode(',', (string) ($booking->seat ?? '')))));

        $amounts = $this->bookingAmounts($booking);

        $can = $this->bookingCapabilities($booking, $status, $paidLike, $resaved);

        $ownerAccount = $bus?->campany?->busOwnerAccount
            ?? $bus?->busname?->busOwnerAccount
            ?? $booking->campany?->busOwnerAccount;

        $setting = Setting::first();
        $contactPhone = trim((string) ($booking->customer_phone ?? ''));
        if ($contactPhone === '') {
            $contactPhone = trim((string) ($booking->payment_number ?? ''));
        }
        if ($contactPhone === '') {
            $contactPhone = trim((string) ($booking->user?->contact ?? ''));
        }
        $travelDate = (string) ($booking->travel_date ?? '');
        $departureTime = (string) ($booking->schedule->start ?? '');
        $arrivalTime = (string) ($booking->schedule->end ?? '');

        $reportingTime = null;
        if ($travelDate !== '' && $departureTime !== '') {
            try {
                $reportingTime = Carbon::parse($travelDate . ' ' . $departureTime)
                    ->subMinutes(30)
                    ->format('H:i');
            } catch (\Throwable $e) {
                $reportingTime = null;
            }
        }

        $arrivalDate = $travelDate !== '' ? $travelDate : null;
        if ($travelDate !== '' && $arrivalTime !== '') {
            try {
                $arrival = Carbon::parse($travelDate . ' ' . $arrivalTime);
                if ($departureTime !== '' && $arrival->format('H:i') < Carbon::parse($departureTime)->format('H:i')) {
                    $arrival->addDay();
                }
                $arrivalDate = $arrival->toDateString();
            } catch (\Throwable $e) {
                $arrivalDate = $travelDate;
            }
        }

        // Per-seat passenger details (same fallbacks as the web ticket PDF).
        $rawPassengers = $booking->passengers;
        if (is_string($rawPassengers)) {
            $rawPassengers = json_decode($rawPassengers, true);
        }
        if (!is_array($rawPassengers)) {
            $rawPassengers = [];
        }
        $rawPassengers = array_values($rawPassengers);
        $passengerRows = [];
        if (!empty($seats)) {
            foreach ($seats as $index => $seat) {
                $row = $rawPassengers[$index] ?? null;
                if (!is_array($row)) {
                    foreach ($rawPassengers as $candidate) {
                        if (is_array($candidate)
                            && strcasecmp(trim((string) ($candidate['seat'] ?? '')), $seat) === 0) {
                            $row = $candidate;
                            break;
                        }
                    }
                }
                if (!is_array($row)) {
                    $row = [];
                }
                $name = trim((string) ($row['name'] ?? ''));
                $phone = trim((string) ($row['phone'] ?? ''));
                $passengerRows[] = [
                    'seat' => (string) $seat,
                    'name' => $name !== '' ? $name : (string) ($booking->customer_name ?? ''),
                    'phone' => $phone !== '' ? $phone : $contactPhone,
                    'age_group' => isset($row['age_group']) ? (string) $row['age_group'] : null,
                    'gender' => isset($row['gender']) ? (string) $row['gender'] : null,
                    'age' => isset($row['age']) && is_numeric($row['age']) ? (int) $row['age'] : null,
                ];
            }
        }

        // Insurance details shown on the web ticket.
        $insuranceAmount = (float) ($booking->bima_amount ?? 0);
        $insuranceEnabled = ((int) ($booking->bima ?? 0) === 1) || $insuranceAmount > 0;
        $insuranceDate = $booking->insuranceDate ? (string) $booking->insuranceDate : null;
        $insuranceDays = 1;
        if ($travelDate !== '' && $insuranceDate) {
            try {
                $insuranceDays = max(
                    1,
                    abs(Carbon::parse($travelDate)->startOfDay()
                        ->diffInDays(Carbon::parse($insuranceDate)->startOfDay())) + 1
                );
            } catch (\Throwable $e) {
                $insuranceDays = 1;
            }
        }
        $insurancePerDay = $insuranceDays > 0 ? $insuranceAmount / $insuranceDays : $insuranceAmount;
        $localRate = (float) ($setting?->local ?? 0);
        $foreignRate = (float) ($setting?->international ?? 0);
        $isForeignInsurance = false;
        if ($foreignRate > 0 || $localRate > 0) {
            $isForeignInsurance = abs($insurancePerDay - $foreignRate) < abs($insurancePerDay - $localRate);
        }
        $insuranceCompany = $setting?->insurance_company ?: 'G.A Insurance';
        $insurancePolicy = $isForeignInsurance
            ? ($setting?->insurance_policy_foreign ?: 'Safiri salama - Foreign')
            : ($setting?->insurance_policy_local ?: 'Safiri salama - Domestic');

        // Excess luggage details shown on the web ticket.
        $luggageFee = (float) booking_luggage_fee($booking);
        $luggageEnabled = ((int) ($booking->has_excess_luggage ?? 0) === 1) || $luggageFee > 0;

        $discountCode = trim((string) ($booking->discount ?? ''));
        $discountPercentage = null;
        if ($discountCode !== '' && $booking->discounta) {
            $discountPercentage = (float) ($booking->discounta->percentage ?? 0);
        }

        $govLevyPercent = (float) government_levy_percent();
        try {
            $govLevyTotal = (float) booking_row_total_government_levy($booking);
        } catch (\Throwable $e) {
            $govLevyTotal = (float) ($booking->government_levy ?? 0);
        }

        $refundId = null;
        try {
            $refundId = $booking->getAttribute('refund_id');
        } catch (\Throwable $e) {
            $refundId = null;
        }

        return [
            'id' => (int) $booking->id,
            'booking_id' => (int) $booking->id,
            'booking_code' => (string) $booking->booking_code,
            'payment_status' => $status,
            'resaved_until' => $booking->resaved_until ? Carbon::parse($booking->resaved_until)->toIso8601String() : null,
            'travel_date' => $travelDate,
            'schedule_start' => $departureTime,
            'schedule_end' => $arrivalTime,
            'reporting_time' => $reportingTime,
            'arrival_date' => $arrivalDate,
            'issued_label' => $booking->created_at
                ? Carbon::parse($booking->created_at)->format('d M Y h:i A')
                : null,
            'seat' => (string) ($booking->seat ?? ''),
            'seats' => $seats,
            'passenger_name' => (string) ($booking->customer_name ?? ''),
            'contact_phone' => $contactPhone,
            'contact_email' => $booking->customer_email,
            'bus' => [
                'id' => $bus?->id ? (int) $bus->id : (int) $booking->bus_id,
                'company_name' => (string) $companyName,
                'bus_number' => $bus?->bus_number,
                'features' => (string) ($bus?->bus_features ?? ''),
                'bus_type' => (string) ($bus?->bus_type ?? ''),
                'conductor' => $bus?->conductor,
                'conductor_name' => $bus?->conductor_name,
                'registration_number' => $ownerAccount?->registration_number,
                'box' => $ownerAccount?->box,
                'city' => $ownerAccount?->city ?? $ownerAccount?->town,
                'route_from' => (string) $busRouteFrom,
                'route_to' => (string) $busRouteTo,
            ],
            'route' => [
                'from' => (string) $routeFrom,
                'to' => (string) $routeTo,
                'bus_from' => (string) $busRouteFrom,
                'bus_to' => (string) $busRouteTo,
                'via' => $viaNames,
            ],
            'passengers' => $passengerRows,
            'vendor' => $booking->vender_id ? [
                'name' => (string) ($booking->vender?->name ?? ''),
                'contact' => (string) ($booking->vender?->contact ?? $booking->vender?->phone ?? ''),
            ] : null,
            'insurance' => [
                'enabled' => $insuranceEnabled,
                'company' => $insuranceCompany,
                'type' => $isForeignInsurance ? 'Foreign' : 'Local',
                'policy' => $insurancePolicy,
                'amount' => round($insuranceAmount, 2),
                'start_date' => $travelDate,
                'expire_date' => $insuranceDate,
                'days' => $insuranceDays,
            ],
            'luggage' => [
                'enabled' => $luggageEnabled,
                'fee' => round($luggageFee, 2),
                'estimated_weight' => $booking->estimated_weight !== null ? (float) $booking->estimated_weight : null,
                'actual_weight' => $booking->actual_weight !== null ? (float) $booking->actual_weight : null,
                'description' => $booking->excess_luggage_description,
                'fee_per_kg' => (float) excess_luggage_fee_per_kg($setting),
            ],
            'tra' => [
                'status' => $booking->tra_status,
                'receipt_no' => $booking->tra_rct_num,
                'vnum' => $booking->tra_vnum,
                'z_number' => $booking->tra_z_num,
                'qr_url' => $booking->tra_qr_url,
                'government_levy' => round($govLevyTotal, 2),
                'government_levy_percent' => $govLevyPercent,
            ],
            'discount_code' => $discountCode !== '' ? $discountCode : null,
            'discount_percentage' => $discountPercentage,
            'pickup_point' => (string) ($booking->pickup_point ?? ''),
            'dropping_point' => (string) ($booking->dropping_point ?? ''),
            'boarding_location' => $booking->boarding_location,
            'alighting_location' => $booking->alighting_location,
            'payment_method' => $booking->payment_method,
            'amounts' => $amounts,
            'bima' => (int) ($booking->bima ?? 0),
            'insurance_date' => $booking->insuranceDate,
            'excess_luggage' => ((int) ($booking->has_excess_luggage ?? 0) === 1)
                || ((float) ($booking->excess_luggage_fee ?? 0) > 0),
            'refund_id' => $refundId,
            'can' => $can,
            'transaction_ref_id' => $booking->transaction_ref_id,
            'created_at' => $booking->created_at ? Carbon::parse($booking->created_at)->toIso8601String() : null,
            'route_distance' => $booking->distance !== null ? (float) $booking->distance : null,
        ];
    }

    public function presentBookingStatus(Booking $booking): array
    {
        $full = $this->presentBooking($booking);
        $status = (string) $booking->payment_status;

        return [
            'id' => (int) $booking->id,
            'booking_id' => (int) $booking->id,
            'booking_code' => (string) $booking->booking_code,
            'payment_status' => $status,
            'resaved_until' => $full['resaved_until'],
            'travel_date' => $full['travel_date'],
            'seat' => (string) ($booking->seat ?? ''),
            'bus' => $full['bus'],
            'route' => $full['route'],
            'payment_method' => $booking->payment_method,
            'amounts' => $full['amounts'],
            'ticket_ready' => in_array($status, ['Paid', 'Reserved', 'Completed'], true),
            'booking' => $full,
        ];
    }

    public function presentUser(User $user): array
    {
        $phone = $user->phone ?? $user->contact ?? null;

        return [
            'id' => (int) $user->id,
            'name' => (string) $user->name,
            'email' => (string) $user->email,
            'phone' => $phone,
            'contact' => $user->contact,
            'role' => $user->role,
            'created_at' => $user->created_at,
        ];
    }

    /**
     * @return array{
     *     fare: float,
     *     service_fee: float,
     *     insurance: float,
     *     luggage: float,
     *     discount: float,
     *     wallet_applied: float,
     *     paid_total: float
     * }
     */
    private function bookingAmounts(Booking $booking): array
    {
        $fare = (float) ($booking->busFee ?? 0);
        $insurance = (float) ($booking->bima_amount ?? 0);
        $luggage = (float) booking_luggage_fee($booking);
        $discount = (float) ($booking->discount_amount ?? 0);
        $walletApplied = (float) ($booking->wallet_applied ?? 0);
        $storedTotal = (float) ($booking->customer_paid_total ?? 0);
        $paidLike = in_array((string) $booking->payment_status, ['Paid', 'Reserved', 'Completed'], true);

        if ($paidLike) {
            if ($storedTotal > 0) {
                $netService = $storedTotal + $walletApplied - $fare - $luggage - $insurance;
                $serviceFee = $netService > 0 ? $netService : $this->formulaServiceFee($booking, $fare);
                $paidTotal = $storedTotal + $walletApplied;
            } elseif ($walletApplied > 0) {
                $netService = $walletApplied - $fare - $luggage - $insurance;
                $serviceFee = $netService > 0 ? $netService : $this->formulaServiceFee($booking, $fare);
                $paidTotal = $walletApplied;
            } else {
                // Legacy paid booking without a gateway total: derive from components.
                $serviceFee = $this->formulaServiceFee($booking, $fare);
                $paidTotal = $fare + $serviceFee + $insurance + $luggage;
            }
        } else {
            // Unpaid/pending booking: `amount` holds the payable total (after wallet credit).
            $payable = (float) ($booking->amount ?? 0);
            $netService = $payable + $walletApplied - $fare - $luggage - $insurance;
            $serviceFee = $netService > 0 ? $netService : $this->formulaServiceFee($booking, $fare);
            $paidTotal = $payable + $walletApplied;
        }

        return [
            'fare' => round($fare, 2),
            'service_fee' => round($serviceFee, 2),
            'insurance' => round($insurance, 2),
            'luggage' => round($luggage, 2),
            'discount' => round($discount, 2),
            'wallet_applied' => round($walletApplied, 2),
            'paid_total' => round($paidTotal, 2),
        ];
    }

    private function formulaServiceFee(Booking $booking, float $fare): float
    {
        $formula = app(FareFormulaService::class);

        return $formula->calculateTravellerServiceFee(
            $fare,
            \App\Models\Setting::first(),
            $formula->seatCountFromSeatString($booking->seat ?? null)
        );
    }

    private function bookingCapabilities(Booking $booking, string $status, bool $paidLike, bool $resaved): array
    {
        $const = new ConstData();
        $travelDate = Carbon::parse((string) $booking->travel_date);
        $today = Carbon::now()->startOfDay();
        $futureTravel = $travelDate->copy()->startOfDay()->gte($today);

        $cancel = $paidLike && $const->isCancelAllowed($booking);
        $refund = $paidLike && $const->isRefundAllowed($booking);
        $rebook = $paidLike && $travelDate->toDateString() > Carbon::now()->toDateString();
        $transfer = in_array($status, ['Paid', 'Reserved', 'resaved'], true) && $futureTravel;

        return [
            'cancel' => $cancel,
            'refund' => $refund,
            'rebook' => $rebook,
            'transfer' => $transfer,
            'pay_resaved' => $resaved,
            'cancel_resaved' => $resaved,
        ];
    }
}
