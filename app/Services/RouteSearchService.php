<?php

namespace App\Services;

use App\Models\Booking;
use App\Models\Point;
use App\Models\Route;
use App\Models\Schedule;
use Illuminate\Support\Collection;

class RouteSearchService
{
    /**
     * Normalize a city or stop name for case-insensitive comparison.
     */
    public function normalizeCityName(?string $name): string
    {
        return preg_replace('/\s+/', ' ', strtoupper(trim((string) $name))) ?? '';
    }

    /**
     * Split a route's "via" string into ordered intermediate city names.
     *
     * @return array<int, string>
     */
    public function parseViaCities(?string $viaText): array
    {
        $viaText = trim((string) $viaText);
        if ($viaText === '') {
            return [];
        }

        $parts = preg_split('/\s*(?:,|;|->|→|\||\/)\s*/u', $viaText) ?: [];
        $seen = [];
        $cities = [];

        foreach ($parts as $part) {
            $clean = trim($part);
            $norm = $this->normalizeCityName($clean);
            if ($clean === '' || $norm === '' || isset($seen[$norm])) {
                continue;
            }
            $seen[$norm] = true;
            $cities[] = $clean;
        }

        return $cities;
    }

    /**
     * Determine whether a schedule runs in the reverse direction of its parent route.
     */
    public function isReturnDirection(?object $schedule, ?object $route = null): bool
    {
        $route = $route ?? ($schedule->route ?? null);
        if (!$schedule || !$route) {
            return false;
        }

        $sFrom = $this->normalizeCityName($schedule->from ?? '');
        $sTo = $this->normalizeCityName($schedule->to ?? '');
        $rFrom = $this->normalizeCityName($route->from ?? '');
        $rTo = $this->normalizeCityName($route->to ?? '');

        return $sFrom !== '' && $sTo !== '' && $sFrom === $rTo && $sTo === $rFrom;
    }

    /**
     * Resolve display name for a Point model or point stdClass.
     */
    public function pointDisplayName(object $point): string
    {
        $raw = (string) ($point->point ?? '');
        if ($raw !== '' && ctype_digit(trim($raw)) && isset($point->city) && !empty($point->city->name)) {
            return trim((string) $point->city->name);
        }

        return trim($raw);
    }

    /**
     * Return points belonging to the schedule's travel direction (outbound = 'no', return = 'yes').
     */
    public function directionPoints(?object $schedule, ?object $route = null): Collection
    {
        $route = $route ?? ($schedule->route ?? null);
        if (!$route || empty($route->points)) {
            return collect();
        }

        $state = $this->isReturnDirection($schedule, $route) ? 'yes' : 'no';

        return collect($route->points)->filter(function ($point) use ($state) {
            return ($point->state ?? 'no') === $state;
        })->values();
    }

    /**
     * Build the ordered city sequence for a schedule: [from, ...via, to].
     * Reverses the route's via list when the schedule is the return leg.
     *
     * @return array<int, string>
     */
    public function orderedCitiesForSchedule(?object $schedule, ?object $route = null): array
    {
        $route = $route ?? ($schedule->route ?? null);
        $from = trim((string) ($schedule->from ?? $route->from ?? ''));
        $to = trim((string) ($schedule->to ?? $route->to ?? ''));

        $via = $this->parseViaCities($route?->via?->name ?? '');
        if ($this->isReturnDirection($schedule, $route)) {
            $via = array_reverse($via);
        }

        $ordered = [];
        $seen = [];

        foreach (array_merge([$from], $via, [$to]) as $city) {
            $clean = trim((string) $city);
            $norm = $this->normalizeCityName($clean);
            if ($clean === '' || $norm === '' || isset($seen[$norm])) {
                continue;
            }
            $seen[$norm] = true;
            $ordered[] = $clean;
        }

        return $ordered;
    }

    /**
     * Exact normalized city name equality.
     */
    public function cityMatches(?string $a, ?string $b): bool
    {
        $na = $this->normalizeCityName($a);
        $nb = $this->normalizeCityName($b);

        return $na !== '' && $na === $nb;
    }

    /**
     * Match a city name against a route point / stop label (exact or word-prefix match).
     */
    public function cityMatchesPoint(?string $cityName, ?string $pointName): bool
    {
        $nc = $this->normalizeCityName($cityName);
        $np = $this->normalizeCityName($pointName);
        if ($nc === '' || $np === '') {
            return false;
        }
        if ($nc === $np) {
            return true;
        }

        return preg_match('/^' . preg_quote($nc, '/') . '(?:\b|$)/', $np) === 1;
    }

    /**
     * Find the index of a city/stop name within an ordered stop list.
     *
     * @param  array<int, string>  $orderedStops
     */
    public function indexInOrderedStops(?string $placeName, array $orderedStops, bool $allowPrefix = true): ?int
    {
        $needle = $this->normalizeCityName($placeName);
        if ($needle === '') {
            return null;
        }

        foreach ($orderedStops as $idx => $stop) {
            if ($this->cityMatches($stop, $needle)) {
                return (int) $idx;
            }
        }

        if ($allowPrefix) {
            // Stop name starts with the searched city ("Arusha bus stand" ~ Arusha).
            foreach ($orderedStops as $idx => $stop) {
                if ($this->cityMatchesPoint($stop, $placeName)) {
                    return (int) $idx;
                }
            }

            // Searched city is a shortened stop name ("Tanga" ~ "Tanga Mjini").
            foreach ($orderedStops as $idx => $stop) {
                if ($this->cityMatchesPoint($placeName, $stop)) {
                    return (int) $idx;
                }
            }
        }

        return null;
    }

    /**
     * Map normalized stop names (board/alight points) to an index on the schedule's
     * ordered city list, so bookings that stored a stop name (e.g. "Mbezi Luis")
     * can still be placed on the journey.
     *
     * Points whose name matches a route city are placed at that city. Other points
     * fall back to their mode: boarding points belong to the origin side, alighting
     * points to the destination side.
     *
     * @param  array<int, string>  $orderedStops
     * @return array<string, int>
     */
    public function pointStopIndexes(?object $schedule, ?object $route, array $orderedStops): array
    {
        if (!$schedule || count($orderedStops) < 2) {
            return [];
        }

        $routePoints = collect($route?->points ?? []);
        $points = $this->directionPoints($schedule, $route)->concat($routePoints);
        $lastIndex = count($orderedStops) - 1;
        $map = [];

        foreach ($points as $point) {
            $displayName = $this->pointDisplayName($point);
            $key = $this->normalizeCityName($displayName);
            if ($key === '' || isset($map[$key])) {
                continue;
            }

            $idx = $this->indexInOrderedStops($displayName, $orderedStops);
            $map[$key] = $idx ?? ((int) ($point->point_mode ?? 0) === 2 ? $lastIndex : 0);
        }

        return $map;
    }

    /**
     * Resolve a city or stop name to its position on the schedule's ordered stops.
     *
     * @param  array<int, string>  $orderedStops
     * @param  array<string, int>  $pointIndexes
     */
    public function resolvePlaceIndex(?string $place, array $orderedStops, array $pointIndexes = []): ?int
    {
        $place = trim((string) $place);
        if ($place === '' || count($orderedStops) < 2) {
            return null;
        }

        $idx = $this->indexInOrderedStops($place, $orderedStops);
        if ($idx !== null) {
            return $idx;
        }

        $exact = $pointIndexes[$this->normalizeCityName($place)] ?? null;
        if ($exact !== null) {
            return $exact;
        }

        // City searched as "Tanga" while the route point is "Tanga stand".
        foreach ($pointIndexes as $pointName => $pointIdx) {
            if ($this->cityMatchesPoint($place, $pointName)) {
                return $pointIdx;
            }
        }

        return null;
    }

    /**
     * True when a booking belongs to the opposite travel direction (e.g. a return
     * trip on the same bus/date) and must not occupy seats on this departure.
     */
    public function isOppositeDirectionBooking(object $booking, object $schedule): bool
    {
        $bookingSchedule = $booking->schedule ?? null;
        if (!$bookingSchedule) {
            return false;
        }

        return $this->cityMatches($bookingSchedule->from ?? '', $schedule->to ?? '')
            && $this->cityMatches($bookingSchedule->to ?? '', $schedule->from ?? '');
    }

    /**
     * Keep one row per physical departure (bus + date + departure time) so a bus
     * listed under several schedule legs is not shown twice.
     */
    public function uniqueDepartures(iterable $buses): Collection
    {
        return collect($buses)->unique(function ($bus) {
            $schedule = $bus->schedule ?? null;

            return implode('|', [
                (string) ($bus->id ?? ''),
                (string) ($schedule?->schedule_date ?? ''),
                substr((string) ($schedule?->start ?? ''), 0, 5),
            ]);
        })->values();
    }

    /**
     * Check whether a schedule serves a passenger searching from $departureCity to $arrivalCity
     * (either directly or via intermediate cities/stopping cities in travel order).
     */
    public function matchesSearch(?object $schedule, string $departureCity, string $arrivalCity, ?object $route = null): bool
    {
        if (!$schedule || $this->cityMatches($departureCity, $arrivalCity)) {
            return false;
        }

        $route = $route ?? ($schedule->route ?? null);
        $from = (string) ($schedule->from ?? '');
        $to = (string) ($schedule->to ?? '');

        if ($this->cityMatches($from, $departureCity) && $this->cityMatches($to, $arrivalCity)) {
            return true;
        }

        // Never allow boarding at the final destination or alighting at the origin.
        if ($this->cityMatches($departureCity, $to) || $this->cityMatches($arrivalCity, $from)) {
            return false;
        }

        $orderedStops = $this->orderedCitiesForSchedule($schedule, $route);
        $depIdx = $this->indexInOrderedStops($departureCity, $orderedStops, false);
        $arrIdx = $this->indexInOrderedStops($arrivalCity, $orderedStops, false);

        if ($depIdx !== null && $arrIdx !== null) {
            return $depIdx < $arrIdx;
        }

        $dirPoints = $this->directionPoints($schedule, $route);
        $inVia = fn (string $city) => $this->indexInOrderedStops($city, $orderedStops, false) !== null;
        $inMode = function (string $city, int $mode) use ($dirPoints): bool {
            return $dirPoints->contains(function ($point) use ($city, $mode) {
                if ((int) ($point->point_mode ?? 0) !== $mode) {
                    return false;
                }

                return $this->cityMatchesPoint($city, $this->pointDisplayName($point));
            });
        };

        $canBoard = $this->cityMatches($from, $departureCity)
            || $inVia($departureCity)
            || $inMode($departureCity, 1);

        $canAlight = $this->cityMatches($to, $arrivalCity)
            || $inVia($arrivalCity)
            || $inMode($arrivalCity, 2);

        return $canBoard && $canAlight;
    }

    /**
     * True when a matched schedule is an intermediate segment rather than exact origin-to-destination.
     */
    public function isIntermediateMatch(?object $schedule, string $departureCity, string $arrivalCity): bool
    {
        if (!$schedule) {
            return false;
        }

        return !($this->cityMatches($schedule->from ?? '', $departureCity)
            && $this->cityMatches($schedule->to ?? '', $arrivalCity));
    }

    /**
     * Resolve the best per-seat fare for a segment (falling back to route->price).
     */
    public function resolveSegmentPrice(?object $schedule, ?object $route, string $fromCity, string $toCity): float
    {
        $basePrice = (float) ($route->price ?? 0);
        if (!$schedule || !$route) {
            return $basePrice;
        }

        if ($this->cityMatches($fromCity, $schedule->from ?? '') && $this->cityMatches($toCity, $schedule->to ?? '')) {
            return $basePrice;
        }

        $dirPoints = $this->directionPoints($schedule, $route);

        if ($this->cityMatches($fromCity, $schedule->from ?? '')) {
            $dropPoint = $dirPoints->first(function ($point) use ($toCity) {
                return (int) ($point->point_mode ?? 0) === 2
                    && (float) ($point->amount ?? 0) > 0
                    && $this->cityMatchesPoint($toCity, $this->pointDisplayName($point));
            });
            if ($dropPoint) {
                return (float) $dropPoint->amount;
            }
        }

        if ($this->cityMatches($toCity, $schedule->to ?? '')) {
            $pickupPoint = $dirPoints->first(function ($point) use ($fromCity) {
                return (int) ($point->point_mode ?? 0) === 1
                    && (float) ($point->amount ?? 0) > 0
                    && $this->cityMatchesPoint($fromCity, $this->pointDisplayName($point));
            });
            if ($pickupPoint) {
                return (float) $pickupPoint->amount;
            }
        }

        return $basePrice;
    }

    /**
     * Return unique seat labels that are occupied on the requested segment [segmentFrom -> segmentTo].
     * Bookings that end before the segment starts (e.g. a passenger alighting at a
     * wayside city) free their seat for the rest of the journey. Bookings whose
     * endpoints cannot be mapped onto ordered stops safely block the full route.
     *
     * @param  iterable<int, object>|null  $preloadedBookings
     * @param  array<int, string>  $statuses
     * @return array<int, string>
     */
    public function bookedSeatsForSegment(
        int $busId,
        string $travelDate,
        ?object $schedule = null,
        ?object $route = null,
        ?string $segmentFrom = null,
        ?string $segmentTo = null,
        array $statuses = ['Paid', 'Reserved', 'resaved'],
        ?iterable $preloadedBookings = null
    ): array {
        $bookings = $preloadedBookings !== null
            ? collect($preloadedBookings)->filter(function ($booking) use ($travelDate, $statuses) {
                return (string) ($booking->travel_date ?? '') === $travelDate
                    && in_array((string) ($booking->payment_status ?? ''), $statuses, true);
            })
            : Booking::with('schedule:id,from,to')
                ->where('bus_id', $busId)
                ->where('travel_date', $travelDate)
                ->whereIn('payment_status', $statuses)
                ->get([
                    'seat',
                    'pickup_point',
                    'dropping_point',
                    'search_from',
                    'search_to',
                    'schedule_id',
                    'travel_date',
                    'payment_status',
                ]);

        $orderedStops = $schedule ? $this->orderedCitiesForSchedule($schedule, $route) : [];
        $pointIndexes = $schedule ? $this->pointStopIndexes($schedule, $route, $orderedStops) : [];
        $useSegments = count($orderedStops) >= 2 && !empty($segmentFrom) && !empty($segmentTo);

        $reqFromIdx = null;
        $reqToIdx = null;
        if ($useSegments) {
            $reqFromIdx = $this->resolvePlaceIndex($segmentFrom, $orderedStops, $pointIndexes);
            $reqToIdx = $this->resolvePlaceIndex($segmentTo, $orderedStops, $pointIndexes);
            if ($reqFromIdx === null || $reqToIdx === null || $reqFromIdx >= $reqToIdx) {
                $useSegments = false;
            }
        }

        $seats = [];

        foreach ($bookings as $booking) {
            if ($schedule && $this->isOppositeDirectionBooking($booking, $schedule)) {
                continue;
            }

            if ($useSegments) {
                // Prefer the city pair the passenger searched/bought: pickup and
                // dropping values may be stop names that do not match route cities.
                $bFromIdx = $this->resolvePlaceIndex($booking->search_from ?? null, $orderedStops, $pointIndexes);
                if ($bFromIdx === null) {
                    $bFromIdx = $this->resolvePlaceIndex($booking->pickup_point ?? '', $orderedStops, $pointIndexes);
                }
                $bToIdx = $this->resolvePlaceIndex($booking->search_to ?? null, $orderedStops, $pointIndexes);
                if ($bToIdx === null) {
                    $bToIdx = $this->resolvePlaceIndex($booking->dropping_point ?? '', $orderedStops, $pointIndexes);
                }

                if ($bFromIdx !== null && $bToIdx !== null && $bFromIdx < $bToIdx) {
                    // Half-open intervals [start, end) overlap iff max(start1, start2) < min(end1, end2).
                    if (max($reqFromIdx, $bFromIdx) >= min($reqToIdx, $bToIdx)) {
                        continue;
                    }
                }
            }

            foreach (explode(',', (string) ($booking->seat ?? '')) as $seat) {
                $trimmed = trim($seat);
                if ($trimmed !== '') {
                    $seats[$trimmed] = true;
                }
            }
        }

        return array_keys($seats);
    }

    /**
     * Resolve a matching point value from filtered_points for preselecting dropdowns.
     */
    public function findMatchingPointValue(Collection $points, int $mode, ?string $cityName): ?string
    {
        if (empty($cityName)) {
            return null;
        }

        $exact = $points->first(function ($point) use ($mode, $cityName) {
            return (int) ($point->point_mode ?? 0) === $mode
                && $this->cityMatches($this->pointDisplayName($point), $cityName);
        });
        if ($exact) {
            return (string) $exact->point;
        }

        $prefix = $points->first(function ($point) use ($mode, $cityName) {
            return (int) ($point->point_mode ?? 0) === $mode
                && $this->cityMatchesPoint($cityName, $this->pointDisplayName($point));
        });

        return $prefix ? (string) $prefix->point : null;
    }
}
