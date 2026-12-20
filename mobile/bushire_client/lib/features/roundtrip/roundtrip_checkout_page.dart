import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../data/models/search_query.dart';
import '../../data/models/trip_result.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/quote_breakdown_card.dart';
import '../booking/boarding_form_page.dart';
import '../booking/booking_flow_controller.dart';
import 'roundtrip_payment_page.dart';

/// Combined checkout for outbound + return legs.
class RoundTripCheckoutPage extends StatefulWidget {
  const RoundTripCheckoutPage({
    super.key,
    required this.outboundQuery,
    required this.returnQuery,
    required this.outboundTrip,
    required this.returnTrip,
    required this.outboundFlow,
    required this.returnFlow,
  });

  final SearchQuery outboundQuery;
  final SearchQuery returnQuery;
  final TripResult outboundTrip;
  final TripResult returnTrip;
  final BookingFlowController outboundFlow;
  final BookingFlowController returnFlow;

  @override
  State<RoundTripCheckoutPage> createState() => _RoundTripCheckoutPageState();
}

class _RoundTripCheckoutPageState extends State<RoundTripCheckoutPage> {
  RoundTripQuote? _rtQuote;
  String? _quotedFor;
  bool _loadingQuote = false;
  String? _quoteError;
  bool _fetching = false;

  @override
  void initState() {
    super.initState();
    widget.outboundFlow.addListener(_onFlowsChanged);
    widget.returnFlow.addListener(_onFlowsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onFlowsChanged());
  }

  @override
  void dispose() {
    widget.outboundFlow.removeListener(_onFlowsChanged);
    widget.returnFlow.removeListener(_onFlowsChanged);
    super.dispose();
  }

  void _onFlowsChanged() {
    if (!mounted) return;
    setState(() {});
    _maybeFetchQuote();
  }

  Future<void> _maybeFetchQuote({bool force = false}) async {
    if (_fetching) return;
    final outDraft = widget.outboundFlow.draftId;
    final retDraft = widget.returnFlow.draftId;
    if (outDraft == null || retDraft == null) return;
    if (widget.outboundFlow.quote == null || widget.returnFlow.quote == null) {
      if (_rtQuote != null) setState(() => _rtQuote = null);
      return;
    }
    final key = '$outDraft:$retDraft';
    if (!force && _rtQuote != null && _quotedFor == key) return;
    _fetching = true;
    setState(() {
      _loadingQuote = true;
      _quoteError = null;
    });
    try {
      final quote = await context.read<ClientApi>().roundTripQuote(
            outboundDraftId: outDraft,
            returnDraftId: retDraft,
          );
      if (!mounted) return;
      setState(() {
        _rtQuote = quote;
        _quotedFor = key;
        _loadingQuote = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingQuote = false;
        _quoteError = formatUiError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingQuote = false;
        _quoteError = formatUiError(e);
      });
    } finally {
      _fetching = false;
    }
  }

  Future<void> _configureLeg(
    BookingFlowController flow,
    TripResult trip,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'round_trip_leg'),
        builder: (_) => BoardingFormPage(
          flow: flow,
          trip: trip,
          roundTripLeg: true,
        ),
      ),
    );
    if (mounted) await _maybeFetchQuote(force: true);
  }

  bool _legReady(BookingFlowController flow) =>
      flow.context != null &&
      flow.selectedSeats.isNotEmpty &&
      flow.quote != null;

  String _legState(BookingFlowController flow) {
    if (flow.quote != null) {
      return 'Ready · ${AppFormat.tzs(flow.quote!.breakdown.payableTotal)}';
    }
    if (flow.context != null) return 'Select seats & passengers';
    return 'Choose boarding, seats & passengers';
  }

  Future<void> _continue() async {
    final quote = _rtQuote;
    if (quote == null || quote.roundTripToken.isEmpty) {
      setState(() => _quoteError = 'Combined quote is not ready yet');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoundTripPaymentPage(
          outboundFlow: widget.outboundFlow,
          returnFlow: widget.returnFlow,
          outboundTrip: widget.outboundTrip,
          returnTrip: widget.returnTrip,
          quote: quote,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final out = widget.outboundFlow;
    final ret = widget.returnFlow;
    final outReady = _legReady(out);
    final retReady = _legReady(ret);
    final quote = _rtQuote;

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.checkoutTitle)),
      body: AppGradientBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    _LegSection(
                      title: AppStrings.outboundLeg,
                      trip: widget.outboundTrip,
                      date: widget.outboundQuery.departureDate,
                      flow: out,
                      stateLabel: _legState(out),
                      ready: outReady,
                      payable: out.quote?.breakdown.payableTotal,
                      onConfigure: () => _configureLeg(out, widget.outboundTrip),
                    ),
                    const SizedBox(height: 12),
                    _LegSection(
                      title: AppStrings.returnLeg,
                      trip: widget.returnTrip,
                      date: widget.returnQuery.departureDate,
                      flow: ret,
                      stateLabel: _legState(ret),
                      ready: retReady,
                      payable: ret.quote?.breakdown.payableTotal,
                      onConfigure: () => _configureLeg(ret, widget.returnTrip),
                    ),
                    const SizedBox(height: 16),
                    if (_quoteError != null) ...[
                      ErrorBanner(
                        message: _quoteError!,
                        onDismiss: () => setState(() => _quoteError = null),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (outReady && retReady) ...[
                      if (_loadingQuote)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (quote != null) ...[
                        QuoteBreakdownCard(
                          breakdown: quote.outboundBreakdown,
                          title: '${AppStrings.outboundLeg} total',
                        ),
                        const SizedBox(height: 10),
                        QuoteBreakdownCard(
                          breakdown: quote.returnBreakdown,
                          title: '${AppStrings.returnLeg} total',
                        ),
                        const SizedBox(height: 10),
                        Card(
                          color: AppColors.brandSoft,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    AppStrings.payableTotal,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Text(
                                  AppFormat.tzs(quote.totalPayable),
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else
                        OutlinedButton.icon(
                          onPressed: () => _maybeFetchQuote(force: true),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Calculate combined total'),
                        ),
                    ] else
                      Text(
                        'Complete both legs to see the combined total and pay in one step.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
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
                  label: AppStrings.continueLabel,
                  onPressed: (quote != null &&
                          quote.roundTripToken.isNotEmpty &&
                          outReady &&
                          retReady)
                      ? _continue
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegSection extends StatelessWidget {
  const _LegSection({
    required this.title,
    required this.trip,
    required this.date,
    required this.flow,
    required this.stateLabel,
    required this.ready,
    required this.payable,
    required this.onConfigure,
  });

  final String title;
  final TripResult trip;
  final String date;
  final BookingFlowController flow;
  final String stateLabel;
  final bool ready;
  final num? payable;
  final VoidCallback onConfigure;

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
                Icon(
                  ready ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                  color: ready ? AppColors.success : AppColors.muted,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(trip.companyName, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(
              '${trip.from} → ${trip.to}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 2),
            Text(
              '${AppFormat.date(date)} · ${AppFormat.time(trip.start)} → ${AppFormat.time(trip.end)}',
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted),
            ),
            if (flow.selectedSeats.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Seats: ${flow.selectedSeats.join(', ')}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            Text(
              stateLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: ready ? AppColors.success : AppColors.warningInk,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onConfigure,
              icon: Icon(ready ? Icons.edit_outlined : Icons.tune_rounded),
              label: Text(ready ? 'Edit leg' : 'Configure leg'),
            ),
          ],
        ),
      ),
    );
  }
}
