import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/models/trip_result.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import 'booking_flow_controller.dart';
import 'seat_map_page.dart';

/// Pickup / dropping point and optional location details for the trip.
class BoardingFormPage extends StatefulWidget {
  const BoardingFormPage({
    super.key,
    required this.flow,
    required this.trip,
    this.roundTripLeg = false,
  });

  final BookingFlowController flow;
  final TripResult trip;
  final bool roundTripLeg;

  @override
  State<BoardingFormPage> createState() => _BoardingFormPageState();
}

class _BoardingFormPageState extends State<BoardingFormPage> {
  final _boardingLocation = TextEditingController();
  final _alightingLocation = TextEditingController();

  bool _loadingDetail = true;
  bool _submitting = false;
  String? _error;

  List<StopPoint> _boarding = const [];
  List<StopPoint> _dropping = const [];
  String? _pickupPoint;
  String? _droppingPoint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDetail());
  }

  @override
  void dispose() {
    _boardingLocation.dispose();
    _alightingLocation.dispose();
    super.dispose();
  }

  Future<void> _loadDetail() async {
    setState(() {
      _loadingDetail = true;
      _error = null;
    });
    try {
      final detail = await widget.flow.ensureTripDetail() ??
          await widget.flow.selectTrip(widget.trip);
      if (!mounted) return;
      final boarding = detail.points.boarding.isNotEmpty
          ? detail.points.boarding
          : widget.trip.boardingPoints.isNotEmpty
              ? widget.trip.boardingPoints
              : [StopPoint(point: widget.trip.from)];
      final dropping = detail.points.dropping.isNotEmpty
          ? detail.points.dropping
          : widget.trip.droppingPoints.isNotEmpty
              ? widget.trip.droppingPoints
              : [StopPoint(point: widget.trip.to)];
      setState(() {
        _boarding = boarding;
        _dropping = dropping;
        _pickupPoint ??= _defaultPickup(boarding, widget.trip.from);
        _droppingPoint ??= _defaultDropping(dropping, widget.trip.to);
        _loadingDetail = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingDetail = false;
        _error = formatUiError(e);
      });
    }
  }

  String _defaultPickup(List<StopPoint> points, String fallback) {
    if (points.isEmpty) return fallback;
    for (final p in points) {
      if (p.point.toLowerCase() == fallback.toLowerCase()) return p.point;
    }
    return points.first.point;
  }

  String _defaultDropping(List<StopPoint> points, String fallback) {
    if (points.isEmpty) return fallback;
    for (final p in points) {
      if (p.point.toLowerCase() == fallback.toLowerCase()) return p.point;
    }
    return points.last.point;
  }

  num? _droppingAmount() {
    for (final p in _dropping) {
      if (p.point == _droppingPoint) return p.amount;
    }
    return null;
  }

  Future<void> _continue() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    final pickup = _pickupPoint;
    final dropping = _droppingPoint;
    if (pickup == null || pickup.isEmpty || dropping == null || dropping.isEmpty) {
      setState(() => _error = 'Select boarding and dropping points');
      return;
    }
    if (pickup == dropping) {
      setState(() => _error = 'Dropping point must differ from boarding point');
      return;
    }
    setState(() => _submitting = true);
    try {
      await widget.flow.createContext(
        pickupPoint: pickup,
        droppingPoint: dropping,
        boardingLocation: _boardingLocation.text,
        alightingLocation: _alightingLocation.text,
        droppingPointAmount: _droppingAmount(),
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SeatMapPage(
            flow: widget.flow,
            roundTripLeg: widget.roundTripLeg,
          ),
        ),
      );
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
    final trip = widget.trip;

    return Scaffold(
      appBar: AppBar(title: const Text('Boarding & dropping')),
      body: AppGradientBackground(
        child: SafeArea(
          child: _loadingDetail
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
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
                              '${trip.from} → ${trip.to}',
                              style: theme.textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${AppFormat.date(widget.flow.query?.departureDate ?? trip.scheduleDate)}'
                              ' · ${AppFormat.time(trip.start)} → ${AppFormat.time(trip.end)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.muted,
                              ),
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
                    const SizedBox(height: 16),
                    Text(
                      AppStrings.boardingPoint,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    _PointDropdown(
                      value: _pickupPoint,
                      points: _boarding,
                      hint: 'Select boarding point',
                      onChanged: (v) => setState(() => _pickupPoint = v),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      AppStrings.droppingPoint,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    _PointDropdown(
                      value: _droppingPoint,
                      points: _dropping,
                      hint: 'Select dropping point',
                      onChanged: (v) => setState(() => _droppingPoint = v),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _boardingLocation,
                      maxLength: 255,
                      decoration: const InputDecoration(
                        labelText: AppStrings.boardingLocation,
                        prefixIcon: Icon(Icons.place_outlined),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _alightingLocation,
                      maxLength: 255,
                      decoration: const InputDecoration(
                        labelText: AppStrings.alightingLocation,
                        prefixIcon: Icon(Icons.flag_outlined),
                      ),
                    ),
                    const SizedBox(height: 18),
                    PrimaryButton(
                      label: AppStrings.continueLabel,
                      isLoading: _submitting,
                      onPressed: _submitting ? null : _continue,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _PointDropdown extends StatelessWidget {
  const _PointDropdown({
    required this.value,
    required this.points,
    required this.hint,
    required this.onChanged,
  });

  final String? value;
  final List<StopPoint> points;
  final String hint;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final unique = <String, StopPoint>{};
    for (final p in points) {
      if (p.point.trim().isNotEmpty) unique.putIfAbsent(p.point, () => p);
    }
    final current =
        value != null && unique.containsKey(value) ? value : null;
    return DropdownButtonFormField<String>(
      initialValue: current,
      isExpanded: true,
      hint: Text(hint),
      decoration: const InputDecoration(
        prefixIcon: Icon(Icons.location_on_outlined),
      ),
      items: [
        for (final entry in unique.values)
          DropdownMenuItem(
            value: entry.point,
            child: Row(
              children: [
                Expanded(
                  child: Text(entry.point, overflow: TextOverflow.ellipsis),
                ),
                if (entry.amount != null)
                  Text(
                    AppFormat.tzs(entry.amount),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
              ],
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
