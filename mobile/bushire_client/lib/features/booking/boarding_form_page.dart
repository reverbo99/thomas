import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/models/trip_result.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/place_autocomplete_field.dart';
import '../../widgets/primary_button.dart';
import 'booking_flow_controller.dart';
import 'seat_map_page.dart';
import 'stop_point_rules.dart';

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

      final order = StopPointRules.routeOrder(boarding, dropping);
      final pickup = _pickupPoint ?? _defaultPickup(boarding, widget.trip.from);
      String? drop = _droppingPoint ?? _defaultDropping(dropping, widget.trip.to);
      if (!StopPointRules.isValidPair(order, pickup, drop)) {
        drop = StopPointRules.defaultDroppingAfter(
          boarding: boarding,
          dropping: dropping,
          pickup: pickup,
          preferred: widget.trip.to,
        );
      }
      setState(() {
        _boarding = boarding;
        _dropping = dropping;
        _pickupPoint = pickup;
        _droppingPoint = drop;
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

  bool _isValidPair(String? pickup, String? drop) => StopPointRules.isValidPair(
        StopPointRules.routeOrder(_boarding, _dropping),
        pickup,
        drop,
      );

  List<StopPoint> _pickupOptions() =>
      StopPointRules.pickupOptions(_boarding, _dropping);

  List<StopPoint> _droppingOptions() =>
      StopPointRules.droppingOptions(_boarding, _dropping, _pickupPoint);

  num? _pointAmount(List<StopPoint> source, String? point) {
    if (point == null) return null;
    for (final p in source) {
      if (p.point == point) return p.amount;
    }
    return null;
  }

  Future<void> _pickPickup() async {
    final options = _pickupOptions();
    if (options.isEmpty) return;
    final selected = await _showPointPicker(
      context,
      title: 'Select boarding point',
      helper: 'Choose where you will board the bus along the route.',
      points: options,
      selected: _pickupPoint,
    );
    if (selected == null || !mounted) return;
    HapticFeedback.selectionClick();
    var dropping = _droppingPoint;
    if (!_isValidPair(selected, dropping)) {
      dropping = StopPointRules.defaultDroppingAfter(
        boarding: _boarding,
        dropping: _dropping,
        pickup: selected,
        preferred: widget.trip.to,
      );
    }
    setState(() {
      _pickupPoint = selected;
      _droppingPoint = dropping;
      _error = null;
    });
  }

  Future<void> _pickDropping() async {
    final options = _droppingOptions();
    if (options.isEmpty) return;
    final selected = await _showPointPicker(
      context,
      title: 'Select dropping point',
      helper: 'Choose where you will get off after your boarding point.',
      points: options,
      selected: _droppingPoint,
    );
    if (selected == null || !mounted) return;
    HapticFeedback.selectionClick();
    setState(() {
      _droppingPoint = selected;
      _error = null;
    });
  }

  Future<String?> _showPointPicker(
    BuildContext context, {
    required String title,
    required String helper,
    required List<StopPoint> points,
    required String? selected,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.72,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(title, style: theme.textTheme.titleLarge),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    helper,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: points.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, index) {
                        final entry = points[index];
                        final isSelected = entry.point == selected;
                        return Semantics(
                          button: true,
                          selected: isSelected,
                          label:
                              '${entry.point}${entry.amount != null ? ', ${AppFormat.tzs(entry.amount)}' : ''}',
                          child: Material(
                            color: isSelected
                                ? AppColors.brandSofter
                                : AppColors.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(
                                color: isSelected
                                    ? AppColors.brand
                                    : AppColors.border,
                                width: isSelected ? 1.6 : 1,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.of(ctx).pop(entry.point);
                              },
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 62),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: AppColors.brandSoft,
                                          borderRadius:
                                              BorderRadius.circular(11),
                                        ),
                                        child: const Icon(
                                          Icons.location_on_outlined,
                                          size: 20,
                                          color: AppColors.brand,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          entry.point,
                                          style: theme.textTheme.titleSmall,
                                        ),
                                      ),
                                      if (entry.amount != null) ...[
                                        const SizedBox(width: 8),
                                        Text(
                                          AppFormat.tzs(entry.amount),
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                            color: AppColors.accentDark,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                      if (isSelected) ...[
                                        const SizedBox(width: 8),
                                        const Icon(
                                          Icons.check_circle_rounded,
                                          color: AppColors.brand,
                                          size: 22,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _clamp(String raw) {
    final t = raw.trim();
    return t.length > 255 ? t.substring(0, 255) : t;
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
    if (!_isValidPair(pickup, dropping)) {
      setState(() {
        _error = 'Dropping point must come after the boarding point on this route';
      });
      return;
    }
    setState(() => _submitting = true);
    try {
      await widget.flow.createContext(
        pickupPoint: pickup,
        droppingPoint: dropping,
        boardingLocation: _clamp(_boardingLocation.text),
        alightingLocation: _clamp(_alightingLocation.text),
        droppingPointAmount: _pointAmount(_dropping, dropping),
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
    final failedWithNoData =
        !_loadingDetail && _error != null && _boarding.isEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Boarding & dropping')),
      body: AppGradientBackground(
        child: SafeArea(
          child: _loadingDetail
              ? const Center(child: CircularProgressIndicator())
              : failedWithNoData
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ErrorBanner(message: _error!),
                            const SizedBox(height: 14),
                            PrimaryButton(
                              label: AppStrings.retry,
                              icon: Icons.refresh_rounded,
                              onPressed: _loadDetail,
                            ),
                          ],
                        ),
                      ),
                    )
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
                        _PointField(
                          value: _pickupPoint,
                          amount: _pointAmount(_boarding, _pickupPoint),
                          hint: 'Select boarding point',
                          semanticsLabel: 'Boarding point',
                          onTap: _pickPickup,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          AppStrings.droppingPoint,
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 6),
                        _PointField(
                          value: _droppingPoint,
                          amount: _pointAmount(_dropping, _droppingPoint),
                          hint: 'Select dropping point',
                          semanticsLabel: 'Dropping point',
                          onTap: _pickDropping,
                        ),
                        const SizedBox(height: 14),
                        PlaceAutocompleteField(
                          controller: _boardingLocation,
                          label: AppStrings.boardingLocation,
                          icon: Icons.place_outlined,
                          onPlaceSelected: (_) {},
                          showMyLocation: true,
                          maxLength: 255,
                          filled: true,
                        ),
                        const SizedBox(height: 10),
                        PlaceAutocompleteField(
                          controller: _alightingLocation,
                          label: AppStrings.alightingLocation,
                          icon: Icons.flag_outlined,
                          onPlaceSelected: (_) {},
                          showMyLocation: true,
                          maxLength: 255,
                          filled: true,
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

class _PointField extends StatelessWidget {
  const _PointField({
    required this.value,
    required this.amount,
    required this.hint,
    required this.semanticsLabel,
    required this.onTap,
  });

  final String? value;
  final num? amount;
  final String hint;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasValue = value != null && value!.trim().isNotEmpty;
    return Semantics(
      button: true,
      label: '$semanticsLabel: ${hasValue ? value : hint}'
          '${amount != null ? ', ${AppFormat.tzs(amount)}' : ''}',
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.brandSofter,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      hasValue
                          ? Icons.location_on_rounded
                          : Icons.location_on_outlined,
                      color: theme.colorScheme.primary,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      hasValue ? value! : hint,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: hasValue
                          ? theme.textTheme.titleSmall
                          : theme.textTheme.bodyMedium?.copyWith(
                              color: AppColors.muted,
                            ),
                    ),
                  ),
                  if (amount != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      AppFormat.tzs(amount),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.accentDark,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: AppColors.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
