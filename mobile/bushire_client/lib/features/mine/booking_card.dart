import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/booking.dart';
import '../../widgets/status_chip.dart';

/// Compact booking summary card used in Trips and lookup result lists.
class BookingCard extends StatelessWidget {
  const BookingCard({
    super.key,
    required this.booking,
    this.onTap,
  });

  final Booking booking;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = booking;
    final seats = b.seats.isNotEmpty ? b.seats.join(', ') : b.seatCsv;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      b.bus.companyName.isEmpty
                          ? 'Bus ticket'
                          : b.bus.companyName,
                      style: theme.textTheme.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  StatusChip.paymentStatus(b.paymentStatus),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${b.route.from.isEmpty ? b.pickupPoint : b.route.from} → '
                '${b.route.to.isEmpty ? b.droppingPoint : b.route.to}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.calendar_month_outlined,
                      size: 15, color: AppColors.muted),
                  const SizedBox(width: 4),
                  Text(
                    '${AppFormat.date(b.travelDate)}'
                    '${b.scheduleStart.isNotEmpty ? ' · ${AppFormat.time(b.scheduleStart)}' : ''}',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (seats.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    const Icon(Icons.event_seat_outlined,
                        size: 15, color: AppColors.muted),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        seats,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      b.bookingCode.isEmpty ? '#${b.id}' : b.bookingCode,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.muted,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  Text(
                    AppFormat.tzs(b.amounts.paidTotal),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
