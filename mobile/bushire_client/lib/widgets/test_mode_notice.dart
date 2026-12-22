import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Clearly explains that payments are simulated while admin test mode is on.
class TestModeNotice extends StatelessWidget {
  const TestModeNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label:
          'Test mode is enabled. No real money will be charged. Your booking will be confirmed instantly.',
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.warningSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppColors.warning.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.science_outlined,
                size: 21,
                color: AppColors.warningInk,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Test mode is enabled',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: AppColors.warningInk,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'No real money will be charged. Your booking will be '
                    'confirmed as Paid instantly.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.warningInk,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
