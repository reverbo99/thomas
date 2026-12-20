import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/quote_breakdown_card.dart';
import 'booking_flow_controller.dart';
import 'payment_method_page.dart';

/// Shows the server-returned quote and lets the user continue to payment.
class QuoteReviewPage extends StatelessWidget {
  const QuoteReviewPage({
    super.key,
    required this.flow,
    this.roundTripLeg = false,
  });

  final BookingFlowController flow;
  final bool roundTripLeg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quote = flow.quote;
    final trip = flow.selectedTrip;
    final ctx = flow.context;

    if (quote == null) {
      return Scaffold(
        appBar: AppBar(title: const Text(AppStrings.quoteReview)),
        body: const Center(child: Text('No quote available')),
      );
    }

    final breakdown = quote.breakdown;

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.quoteReview)),
      body: AppGradientBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    if (trip != null)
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
                                '${ctx?.searchFrom ?? trip.from} → '
                                '${ctx?.searchTo ?? trip.to}',
                                style: theme.textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${AppFormat.date(ctx?.travelDate ?? flow.query?.departureDate)}'
                                ' · ${AppFormat.time(trip.start)} → ${AppFormat.time(trip.end)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.muted,
                                ),
                              ),
                              if (ctx != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  'Board: ${ctx.pickupPoint} · Drop: ${ctx.droppingPoint}',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    if (quote.warnings.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.warningSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final w in quote.warnings)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.info_outline,
                                      size: 16,
                                      color: AppColors.warningInk,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        w,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.warningInk,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (quote.perSeat.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('Per seat', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Column(
                            children: [
                              for (final seat in quote.perSeat)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 38,
                                        alignment: Alignment.center,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.brandSoft,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          seat.seat ?? '—',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: AppColors.brand,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          'Fare ${AppFormat.tzs(seat.fare)}',
                                          style: theme.textTheme.bodySmall,
                                        ),
                                      ),
                                      Text(
                                        AppFormat.tzs(seat.total),
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    QuoteBreakdownCard(
                      breakdown: breakdown,
                      title: 'Price breakdown',
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'All amounts are calculated by the server.',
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
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppStrings.payableTotal,
                            style: theme.textTheme.bodySmall,
                          ),
                          Text(
                            AppFormat.tzs(breakdown.payableTotal),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 190,
                      child: PrimaryButton(
                        label: roundTripLeg
                            ? 'Save leg'
                            : AppStrings.continueLabel,
                        onPressed: () {
                          if (roundTripLeg) {
                            Navigator.of(context).popUntil(
                              (route) =>
                                  route.settings.name == 'round_trip_checkout' ||
                                  route.isFirst,
                            );
                          } else {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => PaymentMethodPage(flow: flow),
                              ),
                            );
                          }
                        },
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
