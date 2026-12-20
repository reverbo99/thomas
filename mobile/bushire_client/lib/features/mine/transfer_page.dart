import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/primary_button.dart';

/// Transfer a ticket to another same-company scheduled trip.
class TransferPage extends StatefulWidget {
  const TransferPage({super.key, required this.booking});

  final Booking booking;

  @override
  State<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends State<TransferPage> {
  late DateTime _date;
  TransferOptions? _options;
  bool _loading = false;
  bool _submitting = false;
  String? _error;
  TransferSchedule? _schedule;
  String? _pickup;
  String? _dropping;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);
    final travel = DateTime.tryParse(widget.booking.travelDate);
    _date = travel != null && travel.isAfter(todayOnly)
        ? travel
        : todayOnly.add(const Duration(days: 1));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _schedule = null;
      _pickup = null;
      _dropping = null;
    });
    try {
      final options = await context
          .read<ClientApi>()
          .transferOptions(widget.booking.id, searchDate: _fmt(_date));
      if (!mounted) return;
      setState(() {
        _options = options;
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

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(today) ? today : _date,
      firstDate: today,
      lastDate: today.add(const Duration(days: 90)),
    );
    if (picked != null) {
      setState(() => _date = picked);
      await _load();
    }
  }

  void _selectSchedule(TransferSchedule s) {
    setState(() {
      _schedule = s;
      _pickup = s.points.boarding.isNotEmpty
          ? s.points.boarding.first.point
          : widget.booking.route.from;
      _dropping = s.points.dropping.isNotEmpty
          ? s.points.dropping.last.point
          : widget.booking.route.to;
    });
  }

  Future<void> _confirm() async {
    final s = _schedule;
    if (s == null) {
      setState(() => _error = 'Select a new schedule');
      return;
    }
    final pickup = _pickup ?? '';
    final dropping = _dropping ?? '';
    if (pickup.isEmpty || dropping.isEmpty) {
      setState(() => _error = 'Select pickup and dropping points');
      return;
    }
    if (pickup == dropping) {
      setState(() => _error = 'Dropping point must differ from pickup point');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await context.read<ClientApi>().transfer(widget.booking.id, {
        'new_bus_id': s.busId,
        'new_schedule_id': s.scheduleId,
        'new_travel_date': s.date.isNotEmpty ? s.date : _fmt(_date),
        'new_pickup_point': pickup,
        'new_dropping_point': dropping,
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

  String _busName(int busId) {
    for (final b in _options?.buses ?? const <TransferBus>[]) {
      if (b.id == busId) return b.companyName;
    }
    return 'Bus #$busId';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final options = _options;
    final schedules = options?.schedules ?? const <TransferSchedule>[];

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.transferTitle)),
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
                              'Booking ${widget.booking.bookingCode}',
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${widget.booking.route.from} → ${widget.booking.route.to} · '
                              '${AppFormat.date(widget.booking.travelDate)}',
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
                          labelText: AppStrings.selectDate,
                          prefixIcon: Icon(Icons.calendar_month_outlined),
                        ),
                        child: Text(AppFormat.date(_fmt(_date))),
                      ),
                    ),
                    if (options != null && options.amountDue != 0) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.warningSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline,
                                color: AppColors.warningInk, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Amount due: ${AppFormat.tzs(options.amountDue)}',
                                style: const TextStyle(
                                  color: AppColors.warningInk,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text(
                      'Available trips',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 30),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (schedules.isEmpty)
                      EmptyState(
                        icon: Icons.directions_bus_outlined,
                        title: 'No trips available',
                        message:
                            'There are no same-company trips on this date. Try another date.',
                        actionLabel: AppStrings.retry,
                        onAction: _load,
                      )
                    else
                      for (final s in schedules)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Material(
                            color: theme.colorScheme.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(
                                color: _schedule?.scheduleId == s.scheduleId
                                    ? AppColors.brand
                                    : theme.colorScheme.outlineVariant,
                                width: _schedule?.scheduleId == s.scheduleId
                                    ? 1.8
                                    : 1,
                              ),
                            ),
                            child: InkWell(
                              onTap: () => _selectSchedule(s),
                              borderRadius: BorderRadius.circular(16),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _busName(s.busId),
                                            style: theme.textTheme.titleSmall,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${AppFormat.date(s.date)} · '
                                            '${AppFormat.time(s.start)} → ${AppFormat.time(s.end)}',
                                            style: theme.textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      _schedule?.scheduleId == s.scheduleId
                                          ? Icons.radio_button_checked
                                          : Icons.radio_button_unchecked,
                                      color: _schedule?.scheduleId == s.scheduleId
                                          ? AppColors.brand
                                          : AppColors.muted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    if (_schedule != null) ...[
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: _pickup,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: AppStrings.boardingPoint,
                          prefixIcon: Icon(Icons.location_on_outlined),
                        ),
                        items: _pointItems(
                          _schedule!.points.boarding,
                          widget.booking.route.from,
                        ),
                        onChanged: (v) => setState(() => _pickup = v),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _dropping,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: AppStrings.droppingPoint,
                          prefixIcon: Icon(Icons.flag_outlined),
                        ),
                        items: _pointItems(
                          _schedule!.points.dropping,
                          widget.booking.route.to,
                        ),
                        onChanged: (v) => setState(() => _dropping = v),
                      ),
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
                  label: AppStrings.confirmTransfer,
                  isLoading: _submitting,
                  onPressed: (_submitting || _schedule == null) ? null : _confirm,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<DropdownMenuItem<String>> _pointItems(
    List<dynamic> points,
    String fallback,
  ) {
    final names = <String>[];
    for (final p in points) {
      final name = (p.point as String?)?.trim() ?? '';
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
