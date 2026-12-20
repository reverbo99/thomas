import 'package:flutter/material.dart';

import 'package:bushire_client/core/di/app_scope.dart';
import 'package:bushire_client/core/format.dart';
import 'package:bushire_client/core/strings.dart';
import 'package:bushire_client/data/api/api_exception.dart';
import 'package:bushire_client/data/models/coaster_model.dart';
import 'package:bushire_client/widgets/primary_button.dart';
import 'package:bushire_client/widgets/status_chip.dart';
import 'package:bushire_client/features/account/login_page.dart';
import 'booking_form_page.dart';

class CoasterDetailPage extends StatefulWidget {
  const CoasterDetailPage({
    super.key,
    required this.coasterId,
    this.preview,
    this.initialHireDate,
    this.initialHireTime,
  });

  final int coasterId;
  final CoasterModel? preview;

  /// Optional hire window from Book tab filters (pre-fills the booking form).
  final DateTime? initialHireDate;
  final TimeOfDay? initialHireTime;

  @override
  State<CoasterDetailPage> createState() => _CoasterDetailPageState();
}

class _CoasterDetailPageState extends State<CoasterDetailPage> {
  CoasterModel? _coaster;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _coaster = widget.preview;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = _coaster == null;
      _error = null;
    });
    try {
      final c = await AppScope.of(context)
          .coasterRepository
          .getCoaster(widget.coasterId);
      if (!mounted) return;
      setState(() {
        // Detail API omits is_available / availability_status / lat-lng;
        // keep list preview fields so Book CTA stays correct.
        _coaster = c.mergedWithPreview(widget.preview);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_coaster == null) {
          _error = e is ApiException ? e.message : e.toString();
        }
      });
    }
  }

  Future<void> _book() async {
    final c = _coaster;
    if (c == null || !c.canBook) return;
    if (AppScope.of(context).authRepository.currentUser == null) {
      final ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(builder: (_) => const LoginPage()),
      );
      if (ok != true || !mounted) return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BookingFormPage(
          coaster: c,
          initialHireDate: widget.initialHireDate,
          initialHireTime: widget.initialHireTime,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _coaster;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(c?.name ?? AppStrings.coasterDetail)),
      body: _loading && c == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && c == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      TextButton(onPressed: _load, child: const Text(AppStrings.retry)),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c!.name,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        StatusChip.availability(
                          c.availabilityStatus ??
                              (c.canBook ? 'available' : 'busy'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (c.plateNumber != null)
                              Text('Plate: ${c.plateNumber}'),
                            if (c.model != null) Text('Model: ${c.model}'),
                            if (c.color != null) Text('Color: ${c.color}'),
                            if (c.capacity != null)
                              Text('Capacity: ${c.capacity}'),
                            if (c.features != null &&
                                c.features!.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text('Features', style: theme.textTheme.titleSmall),
                              Text(c.features!),
                            ],
                            if (c.pricing != null) ...[
                              const SizedBox(height: 16),
                              Text('Pricing', style: theme.textTheme.titleSmall),
                              Text(
                                  '${AppFormat.tzs(c.pricing!.pricePerKm)} per km'),
                              Text('Minimum: ${AppFormat.km(c.pricing!.minKm)}'),
                              Text(
                                'Weekend +${c.pricing!.weekendSurchargePercent}% · '
                                'Night +${c.pricing!.nightSurchargePercent}%',
                              ),
                            ],
                            if (c.driver?.hasInfo == true) ...[
                              const SizedBox(height: 16),
                              Text('Driver', style: theme.textTheme.titleSmall),
                              Text(c.driver!.name),
                              if (c.driver!.phone != null) Text(c.driver!.phone!),
                            ],
                            if (c.latitude != null) ...[
                              const SizedBox(height: 16),
                              Text(
                                AppStrings.mapPlaceholder,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                '${c.latitude!.toStringAsFixed(5)}, '
                                '${c.longitude!.toStringAsFixed(5)}',
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (!c.canBook) ...[
                      const SizedBox(height: 12),
                      Text(
                        AppStrings.unavailableBookHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),
                    PrimaryButton(
                      label: c.canBook ? AppStrings.bookNow : AppStrings.unavailable,
                      onPressed: c.canBook ? _book : null,
                    ),
                  ],
                ),
    );
  }
}
