import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

enum SeatVisualState { available, selected, taken }

/// A single seat tile used on the seat map.
class SeatWidget extends StatelessWidget {
  const SeatWidget({
    super.key,
    required this.label,
    required this.state,
    required this.onTap,
    this.isAisle = false,
  });

  final String label;
  final SeatVisualState state;
  final VoidCallback? onTap;
  final bool isAisle;

  @override
  Widget build(BuildContext context) {
    if (isAisle) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    final Color bg;
    final Color fg;
    final Color border;

    switch (state) {
      case SeatVisualState.selected:
        bg = scheme.primary;
        fg = scheme.onPrimary;
        border = scheme.primary;
        break;
      case SeatVisualState.taken:
        bg = AppColors.surfaceHigh;
        fg = AppColors.faint;
        border = AppColors.border;
        break;
      case SeatVisualState.available:
        bg = AppColors.surface;
        fg = AppColors.ink;
        border = AppColors.borderStrong;
        break;
    }

    final enabled = state != SeatVisualState.taken && onTap != null;
    final stateLabel = switch (state) {
      SeatVisualState.available => 'available',
      SeatVisualState.selected => 'selected',
      SeatVisualState.taken => 'taken',
    };

    return Semantics(
      button: enabled,
      enabled: enabled,
      selected: state == SeatVisualState.selected,
      label: 'Seat $label, $stateLabel',
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: border, width: 1.4),
        ),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    decoration: state == SeatVisualState.taken
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Legend row under the seat grid.
class SeatLegend extends StatelessWidget {
  const SeatLegend({super.key});

  @override
  Widget build(BuildContext context) {
    return const Wrap(
      spacing: 16,
      runSpacing: 8,
      children: [
        _LegendItem(
          color: AppColors.surface,
          border: AppColors.borderStrong,
          label: 'Available',
        ),
        _LegendItem(
          color: AppColors.brand,
          border: AppColors.brand,
          label: 'Selected',
        ),
        _LegendItem(
          color: AppColors.surfaceHigh,
          border: AppColors.border,
          label: 'Taken',
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.border,
    required this.label,
  });

  final Color color;
  final Color border;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: border, width: 1.4),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
