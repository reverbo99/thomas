<?php

namespace Tests\Unit;

use App\Services\RouteSearchService;
use PHPUnit\Framework\TestCase;

class RouteSearchSegmentTest extends TestCase
{
    private function route(string $from, string $to, string $via): object
    {
        return (object) [
            'from' => $from,
            'to' => $to,
            'price' => 40000,
            'points' => collect(),
            'via' => (object) ['name' => $via],
        ];
    }

    private function schedule(string $from, string $to, object $route): object
    {
        return (object) [
            'from' => $from,
            'to' => $to,
            'route' => $route,
        ];
    }

    private function booking(array $attributes): object
    {
        return (object) array_merge([
            'seat' => 'A1',
            'travel_date' => '2026-12-20',
            'payment_status' => 'Paid',
            'pickup_point' => null,
            'dropping_point' => null,
            'search_from' => null,
            'search_to' => null,
            'schedule' => null,
        ], $attributes);
    }

    public function test_via_arrow_separator_is_parsed(): void
    {
        $service = new RouteSearchService();

        $this->assertSame(
            ['Tanga', 'Morogoro'],
            $service->parseViaCities('Tanga → Morogoro')
        );
    }

    public function test_seats_alighting_at_a_wayside_city_free_the_next_segment(): void
    {
        $service = new RouteSearchService();
        $route = $this->route('Arusha', 'Dar es Salaam', 'Tanga, Morogoro');
        $schedule = $this->schedule('Arusha', 'Dar es Salaam', $route);

        $booking = $this->booking([
            'search_from' => 'Arusha',
            'search_to' => 'Tanga',
            'pickup_point' => 'Arusha bus stand',
            'dropping_point' => 'Tanga',
        ]);

        // Occupied for Arusha -> Tanga (its own leg).
        $this->assertSame(
            ['A1'],
            $service->bookedSeatsForSegment(1, '2026-12-20', $schedule, $route, 'Arusha', 'Tanga', ['Paid'], [$booking])
        );

        // Freed for Tanga -> Morogoro and Morogoro -> Dar es Salaam.
        $this->assertSame(
            [],
            $service->bookedSeatsForSegment(1, '2026-12-20', $schedule, $route, 'Tanga', 'Morogoro', ['Paid'], [$booking])
        );
        $this->assertSame(
            [],
            $service->bookedSeatsForSegment(1, '2026-12-20', $schedule, $route, 'Morogoro', 'Dar es Salaam', ['Paid'], [$booking])
        );
    }

    public function test_seats_for_longer_legs_still_block_overlapping_segments(): void
    {
        $service = new RouteSearchService();
        $route = $this->route('Arusha', 'Dar es Salaam', 'Tanga, Morogoro');
        $schedule = $this->schedule('Arusha', 'Dar es Salaam', $route);

        $booking = $this->booking([
            'search_from' => 'Arusha',
            'search_to' => 'Morogoro',
            'pickup_point' => 'Arusha',
            'dropping_point' => 'Morogoro',
        ]);

        $this->assertSame(
            ['A1'],
            $service->bookedSeatsForSegment(1, '2026-12-20', $schedule, $route, 'Tanga', 'Dar es Salaam', ['Paid'], [$booking])
        );
    }

    public function test_legacy_stop_names_resolve_through_the_route_point_list(): void
    {
        $service = new RouteSearchService();
        $route = $this->route('Arusha', 'Dar es Salaam', 'Tanga');
        $route->points = collect([
            (object) ['point' => 'Mbezi Luis', 'point_mode' => 2, 'state' => 'no', 'amount' => 40000],
        ]);
        $schedule = $this->schedule('Arusha', 'Dar es Salaam', $route);

        // Older bookings only have stop names: origin-side stop to a Dar suburb.
        $booking = $this->booking([
            'pickup_point' => 'Arusha bus stand',
            'dropping_point' => 'Mbezi Luis',
        ]);

        // Tanga is inside the journey, so the seat is taken for Tanga -> Dar.
        $this->assertSame(
            ['A1'],
            $service->bookedSeatsForSegment(1, '2026-12-20', $schedule, $route, 'Tanga', 'Dar es Salaam', ['Paid'], [$booking])
        );
    }

    public function test_reverse_direction_bookings_do_not_block_the_outbound_trip(): void
    {
        $service = new RouteSearchService();
        $route = $this->route('Arusha', 'Dar es Salaam', 'Tanga');
        $schedule = $this->schedule('Arusha', 'Dar es Salaam', $route);

        $reverseSchedule = (object) [
            'from' => 'Dar es Salaam',
            'to' => 'Arusha',
        ];

        $booking = $this->booking([
            'pickup_point' => 'Dar es Salaam',
            'dropping_point' => 'Arusha',
            'schedule' => $reverseSchedule,
        ]);

        $this->assertSame(
            [],
            $service->bookedSeatsForSegment(1, '2026-12-20', $schedule, $route, 'Arusha', 'Dar es Salaam', ['Paid'], [$booking])
        );
    }

    public function test_duplicate_schedule_legs_collapse_to_one_departure(): void
    {
        $service = new RouteSearchService();

        $makeBus = function (string $to): object {
            $bus = (object) ['id' => 7];
            $bus->schedule = (object) [
                'schedule_date' => '2026-12-20',
                'start' => '22:00:00',
                'from' => 'Dar es Salaam',
                'to' => $to,
            ];

            return $bus;
        };

        $unique = $service->uniqueDepartures([
            $makeBus('Arusha'),
            $makeBus('Dodoma'),
        ]);

        $this->assertCount(1, $unique);
        $this->assertSame('Arusha', $unique->first()->schedule->to);
    }
}
