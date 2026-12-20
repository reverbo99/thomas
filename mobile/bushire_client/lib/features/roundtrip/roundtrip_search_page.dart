import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/auth/session_controller.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../data/api/client_api.dart';
import '../../data/local/draft_store.dart';
import '../../data/models/search_query.dart';
import '../../data/models/trip_result.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/primary_button.dart';
import '../booking/booking_flow_controller.dart';
import '../search/search_results_page.dart';
import 'roundtrip_checkout_page.dart';

/// Pick outbound and return trips, then hand both legs to a checkout page.
class RoundTripSearchPage extends StatefulWidget {
  const RoundTripSearchPage({super.key, required this.initialQuery});

  final SearchQuery initialQuery;

  @override
  State<RoundTripSearchPage> createState() => _RoundTripSearchPageState();
}

class _RoundTripSearchPageState extends State<RoundTripSearchPage> {
  late SearchQuery _outboundQuery;
  late String _returnDate;
  TripResult? _outboundTrip;
  TripResult? _returnTrip;

  @override
  void initState() {
    super.initState();
    _outboundQuery = widget.initialQuery;
    _returnDate = _addOneDay(widget.initialQuery.departureDate);
  }

  static String _addOneDay(String date) {
    final parsed = DateTime.tryParse(date);
    if (parsed == null) return date;
    final next = parsed.add(const Duration(days: 1));
    return '${next.year.toString().padLeft(4, '0')}-'
        '${next.month.toString().padLeft(2, '0')}-'
        '${next.day.toString().padLeft(2, '0')}';
  }

  SearchQuery get _returnQuery => SearchQuery(
        from: widget.initialQuery.to,
        to: widget.initialQuery.from,
        departureDate: _returnDate,
        busClass: widget.initialQuery.busClass,
        passengers: widget.initialQuery.passengers,
      );

  Future<void> _pickReturnDate() async {
    final outDate = DateTime.tryParse(widget.initialQuery.departureDate);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = outDate != null && outDate.isAfter(today) ? outDate : today;
    final current = DateTime.tryParse(_returnDate) ?? first;
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isBefore(first) ? first : current,
      firstDate: first,
      lastDate: first.add(const Duration(days: 120)),
    );
    if (picked != null) {
      setState(() {
        _returnDate = '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}-'
            '${picked.day.toString().padLeft(2, '0')}';
        _returnTrip = null;
      });
    }
  }

  Future<void> _selectOutbound() async {
    final trip = await Navigator.of(context).push<TripResult>(
      MaterialPageRoute<TripResult>(
        builder: (_) => SearchResultsPage(
          query: _outboundQuery,
          selectOnly: true,
        ),
      ),
    );
    if (trip != null && mounted) {
      setState(() => _outboundTrip = trip);
    }
  }

  Future<void> _selectReturn() async {
    final trip = await Navigator.of(context).push<TripResult>(
      MaterialPageRoute<TripResult>(
        builder: (_) => SearchResultsPage(
          query: _returnQuery,
          selectOnly: true,
        ),
      ),
    );
    if (trip != null && mounted) {
      setState(() => _returnTrip = trip);
    }
  }

  Future<void> _continue() async {
    final out = _outboundTrip;
    final ret = _returnTrip;
    if (out == null || ret == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Select both outbound and return trips'),
          ),
        );
      return;
    }
    final api = context.read<ClientApi>();
    final draftStore = context.read<DraftStore>();
    final session = context.read<SessionController>();

    final outboundFlow = BookingFlowController(
      api: api,
      draftStore: draftStore,
      session: session,
    );
    final returnFlow = BookingFlowController(
      api: api,
      draftStore: draftStore,
      session: session,
    );
    outboundFlow.startSearch(_outboundQuery);
    returnFlow.startSearch(_returnQuery);

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'round_trip_checkout'),
        builder: (_) => RoundTripCheckoutPage(
          outboundQuery: _outboundQuery,
          returnQuery: _returnQuery,
          outboundTrip: out,
          returnTrip: ret,
          outboundFlow: outboundFlow,
          returnFlow: returnFlow,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = widget.initialQuery;

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.roundTripTitle)),
      body: AppGradientBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${q.from.name} ⇄ ${q.to.name}',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${q.passengers} passenger(s)',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _LegCard(
                title: AppStrings.outboundLeg,
                route:
                    '${q.from.name} → ${q.to.name}',
                date: AppFormat.date(q.departureDate),
                trip: _outboundTrip,
                actionLabel:
                    _outboundTrip == null ? 'Select outbound trip' : 'Change trip',
                onAction: _selectOutbound,
              ),
              const SizedBox(height: 12),
              _LegCard(
                title: AppStrings.returnLeg,
                route:
                    '${q.to.name} → ${q.from.name}',
                date: AppFormat.date(_returnDate),
                trip: _returnTrip,
                actionLabel:
                    _returnTrip == null ? 'Select return trip' : 'Change trip',
                onAction: _selectReturn,
                onChangeDate: _pickReturnDate,
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: AppStrings.continueLabel,
                onPressed: _continue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegCard extends StatelessWidget {
  const _LegCard({
    required this.title,
    required this.route,
    required this.date,
    required this.trip,
    required this.actionLabel,
    required this.onAction,
    this.onChangeDate,
  });

  final String title;
  final String route;
  final String date;
  final TripResult? trip;
  final String actionLabel;
  final VoidCallback onAction;
  final VoidCallback? onChangeDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.brandSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.brand,
                    ),
                  ),
                ),
                const Spacer(),
                if (onChangeDate != null)
                  TextButton.icon(
                    onPressed: onChangeDate,
                    icon: const Icon(Icons.calendar_month_outlined, size: 18),
                    label: Text(date),
                  )
                else
                  Text(date, style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 6),
            Text(route, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (trip == null)
              Text(
                'No trip selected yet',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.muted,
                ),
              )
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trip!.companyName,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${AppFormat.time(trip!.start)} → ${AppFormat.time(trip!.end)} · '
                            '${AppFormat.tzs(trip!.segmentPrice)}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.success,
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.search_rounded),
              label: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
