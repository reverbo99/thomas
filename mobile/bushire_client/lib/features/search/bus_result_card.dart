import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/trip_result.dart';

/// One bus search result card.
class BusResultCard extends StatelessWidget {
  const BusResultCard({
    super.key,
    required this.trip,
    this.onTap,
  });

  final TripResult trip;
  final VoidCallback? onTap;

  static String _durationLabel(String start, String end) {
    final s = _minutes(start);
    final e = _minutes(end);
    if (s == null || e == null) return '';
    var diff = e - s;
    if (diff < 0) diff += 24 * 60;
    final h = diff ~/ 60;
    final m = diff % 60;
    if (h == 0) return '${m}m';
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  static int? _minutes(String raw) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(raw.trim());
    if (m == null) return null;
    return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final duration = _durationLabel(trip.start, trip.end);
    final lowSeats = trip.remainSeats <= 5;
    final classLabel = trip.busType.trim().isEmpty
        ? ''
        : (trip.busType.toLowerCase().startsWith('class')
            ? trip.busType
            : 'Class ${trip.busType}');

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
                      trip.companyName.isEmpty ? 'Bus' : trip.companyName,
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (classLabel.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceHigh,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        classLabel,
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                ],
              ),
              if (trip.busFeatures.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  trip.busFeatures,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.muted,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    AppFormat.time(trip.start),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      children: [
                        if (duration.isNotEmpty)
                          Text(
                            duration,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: AppColors.muted,
                            ),
                          ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            const Icon(Icons.circle,
                                size: 6, color: AppColors.brand),
                            const Expanded(child: Divider(height: 1)),
                            const Icon(Icons.circle,
                                size: 6, color: AppColors.brand),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          trip.via.isEmpty
                              ? '${trip.from} → ${trip.to}'
                              : 'via ${trip.via.join(', ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    AppFormat.time(trip.end),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${trip.remainSeats} ${'seats left'}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: lowSeats ? AppColors.danger : AppColors.muted,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (trip.matchedViaIntermediate) ...[
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.warningSoft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'Boards at intermediate stop',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.warningInk,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        AppFormat.tzs(trip.segmentPrice),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'per seat',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                    ],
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
