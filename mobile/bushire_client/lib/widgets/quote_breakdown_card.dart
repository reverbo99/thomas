import 'package:flutter/material.dart';

import '../core/format.dart';
import '../data/models/quote.dart';

/// Read-only breakdown card for a ticketing [QuoteBreakdown].
class QuoteBreakdownCard extends StatelessWidget {
  const QuoteBreakdownCard({
    super.key,
    required this.breakdown,
    this.title,
  });

  final QuoteBreakdown breakdown;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(title!, style: theme.textTheme.titleSmall),
              const SizedBox(height: 10),
            ],
            _Row('Bus fare', AppFormat.tzs(breakdown.fare)),
            if (breakdown.serviceFee != 0)
              _Row('Service fee', AppFormat.tzs(breakdown.serviceFee)),
            if (breakdown.insuranceAmount != 0)
              _Row('Insurance', AppFormat.tzs(breakdown.insuranceAmount)),
            if (breakdown.luggageFee != 0)
              _Row('Excess luggage', AppFormat.tzs(breakdown.luggageFee)),
            if (breakdown.discountAmount != 0)
              _Row(
                breakdown.discountCode != null &&
                        breakdown.discountCode!.isNotEmpty
                    ? 'Discount (${breakdown.discountCode})'
                    : 'Discount',
                '- ${AppFormat.tzs(breakdown.discountAmount)}',
              ),
            if (breakdown.walletApplied != 0)
              _Row(
                'Wallet applied',
                '- ${AppFormat.tzs(breakdown.walletApplied)}',
              ),
            const Divider(height: 22),
            Row(
              children: [
                Text(
                  'Payable total',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  AppFormat.tzs(breakdown.payableTotal),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
