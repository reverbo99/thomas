import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/models/seat_layout.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/seat_widget.dart';
import 'booking_flow_controller.dart';
import 'passengers_page.dart';

/// Seat map for the current booking draft.
class SeatMapPage extends StatefulWidget {
  const SeatMapPage({
    super.key,
    required this.flow,
    this.roundTripLeg = false,
  });

  final BookingFlowController flow;
  final bool roundTripLeg;

  @override
  State<SeatMapPage> createState() => _SeatMapPageState();
}

class _SeatMapPageState extends State<SeatMapPage> {
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  SeatLayout? _layout;

  @override
  void initState() {
    super.initState();
    widget.flow.addListener(_onFlowChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    widget.flow.removeListener(_onFlowChanged);
    super.dispose();
  }

  void _onFlowChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await widget.flow.ensureTripDetail();
      await widget.flow.loadSeatMap();
      if (!mounted) return;
      setState(() {
        _layout = detail?.seatLayout ??
            SeatLayout.fallback(detail?.totalSeats ?? 40);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = formatUiError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = formatUiError(e);
      });
    }
  }

  void _toggle(String label) {
    final flow = widget.flow;
    if (flow.isSeatTaken(label)) return;
    final wasSelected = flow.selectedSeats.contains(label);
    final ok = flow.toggleSeat(label);
    if (!ok && !wasSelected) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('You can select at most ${flow.maxSeats} seat(s)'),
          ),
        );
    }
  }

  Future<void> _continue() async {
    final flow = widget.flow;
    if (flow.selectedSeats.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Select at least one seat')));
      return;
    }
    setState(() => _submitting = true);
    try {
      await flow.submitSeats();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PassengersPage(
            flow: flow,
            roundTripLeg: widget.roundTripLeg,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 422) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(e.message.toLowerCase().contains('seat')
                  ? 'Some seats are no longer available. Seat map refreshed.'
                  : formatUiError(e)),
            ),
          );
        await _load();
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(formatUiError(e))));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(formatUiError(e))));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final flow = widget.flow;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.selectSeats)),
      body: AppGradientBackground(
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _layout == null
                  ? EmptyState(
                      icon: Icons.event_seat_outlined,
                      title: 'Could not load seats',
                      message: _error,
                      actionLabel: AppStrings.retry,
                      onAction: _load,
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${flow.context?.pickupPoint ?? ''} → ${flow.context?.droppingPoint ?? ''}',
                                  style: theme.textTheme.titleSmall,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Refresh seats',
                                onPressed: _submitting ? null : _load,
                                icon: const Icon(Icons.refresh),
                              ),
                            ],
                          ),
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              _error!,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: _load,
                            child: ListView(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                              children: [
                                const SizedBox(height: 4),
                                Center(
                                  child: Column(
                                    children: [
                                      const Icon(
                                        Icons.airline_seat_recline_extra_rounded,
                                        color: AppColors.muted,
                                      ),
                                      Text(
                                        'Driver · front of bus',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(color: AppColors.muted),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 12),
                                _SeatGrid(
                                  layout: _layout!,
                                  flow: flow,
                                  onTap: _toggle,
                                ),
                                const SizedBox(height: 16),
                                const Center(child: SeatLegend()),
                                if (flow.selectedSeats.isNotEmpty) ...[
                                  const SizedBox(height: 14),
                                  Center(
                                    child: Text(
                                      'Selected: ${flow.selectedSeats.join(', ')}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
                            border: Border(
                              top: BorderSide(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${flow.selectedSeats.length} / ${flow.maxSeats} '
                                      '${AppStrings.seatsSelected}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                    Text(
                                      AppFormat.tzs(flow.seatSubtotal),
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: 150,
                                child: PrimaryButton(
                                  label: AppStrings.continueLabel,
                                  isLoading: _submitting,
                                  onPressed: (_submitting ||
                                          flow.selectedSeats.isEmpty)
                                      ? null
                                      : _continue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }
}

class _SeatGrid extends StatelessWidget {
  const _SeatGrid({
    required this.layout,
    required this.flow,
    required this.onTap,
  });

  final SeatLayout layout;
  final BookingFlowController flow;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final byKey = <String, SeatCell>{
      for (final c in layout.cells) '${c.row}-${c.col}': c,
    };
    final taken = flow.seatMap?.takenLabels ?? const <String>{};
    final selected = flow.selectedSeats.toSet();

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final cols = layout.cols;
        final cellWidth = ((constraints.maxWidth - gap * (cols - 1)) / cols)
            .clamp(28.0, 54.0);
        final gridWidth = cellWidth * cols + gap * (cols - 1);
        return Center(
          child: SizedBox(
            width: gridWidth,
            child: Column(
              children: [
                for (var r = 1; r <= layout.rows; r++) ...[
                  Row(
                    children: [
                      for (var c = 1; c <= cols; c++) ...[
                        _cell(
                          byKey['$r-$c'],
                          cellWidth,
                          taken,
                          selected,
                        ),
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

  Widget _cell(
    SeatCell? cell,
    double size,
    Set<String> taken,
    Set<String> selected,
  ) {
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
      child: SeatWidget(
        label: label,
        state: state,
        onTap: () => onTap(label),
      ),
    );
  }
}
