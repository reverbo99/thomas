import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/settings_controller.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../data/models/city.dart';
import '../../data/models/search_query.dart';
import '../../data/models/seat_layout.dart';
import '../../data/models/seat_map.dart';
import '../../data/models/trip_detail.dart';
import '../../data/models/trip_result.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/seat_widget.dart';
import '../search/search_results_page.dart';

/// Rebook a paid ticket onto a new date/trip with fare validation.
class RebookPage extends StatefulWidget {
  const RebookPage({super.key, required this.booking});

  final Booking booking;

  @override
  State<RebookPage> createState() => _RebookPageState();
}

class _RebookPageState extends State<RebookPage> {
  late DateTime _date;
  TripResult? _trip;
  TripDetail? _detail;
  SeatMap? _seatMap;
  String? _draftId;
  final List<String> _selectedSeats = [];
  String? _pickup;
  String? _dropping;
  bool _loadingTrip = false;
  bool _submitting = false;
  String? _error;

  int get _seatCount {
    final b = widget.booking;
    if (b.seats.isNotEmpty) return b.seats.length;
    final csv = b.seatCsv
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .length;
    return csv > 0 ? csv : 1;
  }

  num get _originalFare => widget.booking.amounts.fare;

  num get _newFare {
    final trip = _trip;
    if (trip == null) return 0;
    return trip.segmentPrice * _selectedSeats.length;
  }

  bool get _fareTooHigh =>
      _selectedSeats.isNotEmpty &&
      _originalFare > 0 &&
      _newFare > _originalFare;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final travel = DateTime.tryParse(widget.booking.travelDate);
    _date = travel != null && travel.isAfter(today)
        ? travel.add(const Duration(days: 1))
        : today.add(const Duration(days: 1));
  }

  String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(today) ? today : _date,
      firstDate: today,
      lastDate: today.add(const Duration(days: 120)),
    );
    if (picked != null) {
      setState(() {
        _date = picked;
        _trip = null;
        _detail = null;
        _seatMap = null;
        _draftId = null;
        _selectedSeats.clear();
        _pickup = null;
        _dropping = null;
        _error = null;
      });
    }
  }

  Future<void> _chooseTrip() async {
    setState(() => _error = null);
    final b = widget.booking;
    final settings = context.read<SettingsController>();
    var cities = settings.cities;
    if (cities.isEmpty) {
      try {
        cities = await settings.loadCities();
      } catch (_) {
        cities = const [];
      }
    }
    if (!mounted) return;

    City resolveCity(String name) {
      final needle = name.trim().toLowerCase();
      for (final c in cities) {
        if (c.name.trim().toLowerCase() == needle) return c;
      }
      return City(id: 0, name: name);
    }

    final fromName = b.route.from.isEmpty ? 'From' : b.route.from;
    final toName = b.route.to.isEmpty ? 'To' : b.route.to;
    final query = SearchQuery(
      from: resolveCity(fromName),
      to: resolveCity(toName),
      departureDate: _fmt(_date),
      passengers: _seatCount,
    );
    final trip = await Navigator.of(context).push<TripResult>(
      MaterialPageRoute<TripResult>(
        builder: (_) => SearchResultsPage(query: query, selectOnly: true),
      ),
    );
    if (trip == null || !mounted) return;
    setState(() {
      _trip = trip;
      _selectedSeats.clear();
      _seatMap = null;
      _draftId = null;
    });
    await _loadTrip(trip);
  }

  Future<void> _loadTrip(TripResult trip) async {
    setState(() {
      _loadingTrip = true;
      _error = null;
    });
    try {
      final api = context.read<ClientApi>();
      final date = _fmt(_date);
      final detail = await api.tripDetail(
        trip.busId,
        scheduleId: trip.scheduleId,
        searchFrom: trip.from,
        searchTo: trip.to,
        travelDate: date,
      );
      final boarding = detail.points.boarding.isNotEmpty
          ? detail.points.boarding
          : trip.boardingPoints;
      final dropping = detail.points.dropping.isNotEmpty
          ? detail.points.dropping
          : trip.droppingPoints;
      final pickup = boarding.isNotEmpty ? boarding.first.point : trip.from;
      final drop = dropping.isNotEmpty ? dropping.last.point : trip.to;
      final ctx = await api.tripContext({
        'bus_id': trip.busId,
        'route_id': trip.routeId,
        'schedule_id': trip.scheduleId,
        'travel_date': date,
        'search_from': trip.from,
        'search_to': trip.to,
        'pickup_point': pickup,
        'dropping_point': drop,
        'boarding_location': '',
        'alighting_location': '',
        'dropping_point_amount': trip.segmentPrice,
      });
      final map = await api.seatMap(ctx.draftId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _draftId = ctx.draftId;
        _seatMap = map;
        _pickup = pickup;
        _dropping = drop;
        _loadingTrip = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingTrip = false;
        _error = formatUiError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingTrip = false;
        _error = formatUiError(e);
      });
    }
  }

  void _toggleSeat(String label) {
    if (_seatMap?.takenLabels.contains(label) ?? false) return;
    setState(() {
      if (_selectedSeats.contains(label)) {
        _selectedSeats.remove(label);
      } else if (_selectedSeats.length < _seatCount) {
        _selectedSeats.add(label);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Select exactly $_seatCount seat(s)'),
            ),
          );
      }
    });
  }

  Future<void> _submit() async {
    final trip = _trip;
    final draftId = _draftId;
    if (trip == null || draftId == null || draftId.isEmpty) {
      setState(() => _error = 'Choose a new trip first');
      return;
    }
    if (_selectedSeats.length != _seatCount) {
      setState(() => _error = 'Select $_seatCount seat(s)');
      return;
    }
    if (_fareTooHigh) {
      setState(() {
        _error = 'New fare (${AppFormat.tzs(_newFare)}) exceeds the original '
            'fare (${AppFormat.tzs(_originalFare)}). Choose a cheaper trip.';
      });
      return;
    }
    final pickup = _pickup ?? '';
    final dropping = _dropping ?? '';
    if (pickup.isEmpty || dropping.isEmpty || pickup == dropping) {
      setState(() => _error = 'Select valid pickup and dropping points');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await context.read<ClientApi>().rebook(widget.booking.id, {
        'bus_id': trip.busId,
        'route_id': trip.routeId,
        'schedule_id': trip.scheduleId,
        'travel_date': _fmt(_date),
        'pickup_point': pickup,
        'dropping_point': dropping,
        'selected_seats': _selectedSeats,
        'total_amount': _newFare,
      });
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      final fieldMsg = e.errors?.values
              .expand((l) => l)
              .where((m) => m.trim().isNotEmpty)
              .join('\n') ??
          '';
      setState(() {
        _error = fieldMsg.isNotEmpty ? fieldMsg : formatUiError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = formatUiError(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = widget.booking;
    final trip = _trip;
    final detail = _detail;
    final layout = detail?.seatLayout ??
        (detail != null ? SeatLayout.fallback(detail.totalSeats) : null);

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.rebookTitle)),
      body: AppGradientBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Current ticket ${b.bookingCode}',
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${b.route.from} → ${b.route.to} · '
                              '${AppFormat.date(b.travelDate)}',
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Original fare: ${AppFormat.tzs(_originalFare)} · '
                              'Seats: $_seatCount',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      ErrorBanner(
                        message: _error!,
                        onDismiss: () => setState(() => _error = null),
                      ),
                    ],
                    const SizedBox(height: 14),
                    InkWell(
                      onTap: _pickDate,
                      borderRadius: BorderRadius.circular(14),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'New travel date',
                          prefixIcon: Icon(Icons.calendar_month_outlined),
                        ),
                        child: Text(AppFormat.date(_fmt(_date))),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _chooseTrip,
                      icon: const Icon(Icons.search_rounded),
                      label: Text(
                        trip == null
                            ? 'Choose a trip'
                            : '${trip.companyName} · ${AppFormat.time(trip.start)}',
                      ),
                    ),
                    if (trip != null) ...[
                      const SizedBox(height: 10),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                trip.companyName,
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${AppFormat.date(_fmt(_date))} · '
                                '${AppFormat.time(trip.start)} → ${AppFormat.time(trip.end)} · '
                                '${AppFormat.tzs(trip.segmentPrice)} / seat',
                                style: theme.textTheme.bodySmall,
                              ),
                              const SizedBox(height: 10),
                              DropdownButtonFormField<String>(
                                initialValue: _pickup,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: AppStrings.boardingPoint,
                                  prefixIcon: Icon(Icons.location_on_outlined),
                                ),
                                items: _pointItems(
                                  detail?.points.boarding ?? const [],
                                  trip.from,
                                ),
                                onChanged: (v) => setState(() => _pickup = v),
                              ),
                              const SizedBox(height: 10),
                              DropdownButtonFormField<String>(
                                initialValue: _dropping,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: AppStrings.droppingPoint,
                                  prefixIcon: Icon(Icons.flag_outlined),
                                ),
                                items: _pointItems(
                                  detail?.points.dropping ?? const [],
                                  trip.to,
                                ),
                                onChanged: (v) => setState(() => _dropping = v),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (_loadingTrip)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (layout != null) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Select ${_seatCount - _selectedSeats.length} more seat(s)',
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            if (_selectedSeats.isNotEmpty)
                              Text(
                                _selectedSeats.join(', '),
                                style: theme.textTheme.bodySmall,
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _SeatGrid(
                          layout: layout,
                          taken: _seatMap?.takenLabels ?? const <String>{},
                          selected: _selectedSeats,
                          onTap: _toggleSeat,
                        ),
                        const SizedBox(height: 12),
                        const Center(child: SeatLegend()),
                        if (_selectedSeats.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Center(
                            child: Text(
                              _fareTooHigh
                                  ? 'New fare ${AppFormat.tzs(_newFare)} exceeds '
                                      'original fare ${AppFormat.tzs(_originalFare)}'
                                  : 'New fare: ${AppFormat.tzs(_newFare)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: _fareTooHigh
                                    ? theme.colorScheme.error
                                    : AppColors.muted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  border: Border(
                    top: BorderSide(color: theme.colorScheme.outlineVariant),
                  ),
                ),
                child: PrimaryButton(
                  label: 'Confirm rebook',
                  isLoading: _submitting,
                  onPressed: (_submitting ||
                          trip == null ||
                          _loadingTrip ||
                          _selectedSeats.length != _seatCount ||
                          _fareTooHigh)
                      ? null
                      : _submit,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<DropdownMenuItem<String>> _pointItems(
    List<StopPoint> points,
    String fallback,
  ) {
    final names = <String>[];
    for (final p in points) {
      final name = p.point.trim();
      if (name.isNotEmpty && !names.contains(name)) names.add(name);
    }
    if (names.isEmpty) names.add(fallback);
    return [
      for (final n in names)
        DropdownMenuItem(
          value: n,
          child: Text(n, overflow: TextOverflow.ellipsis),
        ),
    ];
  }
}

class _SeatGrid extends StatelessWidget {
  const _SeatGrid({
    required this.layout,
    required this.taken,
    required this.selected,
    required this.onTap,
  });

  final SeatLayout layout;
  final Set<String> taken;
  final List<String> selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final byKey = <String, SeatCell>{
      for (final c in layout.cells) '${c.row}-${c.col}': c,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final cols = math.max(1, layout.cols);
        final cell = ((constraints.maxWidth - gap * (cols - 1)) / cols)
            .clamp(26.0, 52.0);
        final width = cell * cols + gap * (cols - 1);
        return Center(
          child: SizedBox(
            width: width,
            child: Column(
              children: [
                for (var r = 1; r <= layout.rows; r++) ...[
                  Row(
                    children: [
                      for (var c = 1; c <= cols; c++) ...[
                        _cell(byKey['$r-$c'], cell),
                        if (c < cols) const SizedBox(width: gap),
                      ],
                    ],
                  ),
                  if (r < layout.rows) const SizedBox(height: gap),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _cell(SeatCell? cell, double size) {
    if (cell == null || !cell.hasSeat) {
      return SizedBox(width: size, height: size);
    }
    final label = cell.label!;
    final state = taken.contains(label)
        ? SeatVisualState.taken
        : selected.contains(label)
            ? SeatVisualState.selected
            : SeatVisualState.available;
    return SizedBox(
      width: size,
      height: size,
      child: SeatWidget(label: label, state: state, onTap: () => onTap(label)),
    );
  }
}
