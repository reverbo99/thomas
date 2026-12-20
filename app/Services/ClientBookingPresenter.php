<?php

namespace App\Services;

use App\Http\Controllers\ConstData;
use App\Models\Booking;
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
            'route.via',
            'route.points.city',
            'route_name.via',
            'schedule',
            'campany',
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

        $seats = array_values(array_filter(array_map('trim', explode(',', (string) ($booking->seat ?? '')))));

        $amounts = $this->bookingAmounts($booking);

        $can = $this->bookingCapabilities($booking, $status, $paidLike, $resaved);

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
            'travel_date' => (string) ($booking->travel_date ?? ''),
            'schedule_start' => (string) ($booking->schedule->start ?? ''),
            'schedule_end' => (string) ($booking->schedule->end ?? ''),
            'seat' => (string) ($booking->seat ?? ''),
            'seats' => $seats,
            'passenger_name' => (string) ($booking->customer_name ?? ''),
            'contact_phone' => (string) ($booking->customer_phone ?? ''),
            'contact_email' => $booking->customer_email,
            'bus' => [
                'id' => $bus?->id ? (int) $bus->id : (int) $booking->bus_id,
                'company_name' => (string) $companyName,
                'bus_number' => $bus?->bus_number,
                'features' => (string) ($bus?->bus_features ?? ''),
                'bus_type' => (string) ($bus?->bus_type ?? ''),
            ],
            'route' => [
                'from' => (string) $routeFrom,
                'to' => (string) $routeTo,
                'via' => $viaNames,
            ],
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
