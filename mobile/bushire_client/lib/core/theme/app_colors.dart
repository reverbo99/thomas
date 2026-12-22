import 'package:flutter/material.dart';

/// HISGC Tickets color tokens.
///
/// Warm terracotta brand with a fresh green accent on soft cream surfaces —
/// an inclusive, high-contrast transport palette. Prefer these tokens over
/// ad-hoc hex values so every screen stays consistent.
abstract final class AppColors {
  // ── Brand ────────────────────────────────────────────────────────────────
  /// Terracotta seed.
  static const Color seed = Color(0xFF9A3412);
  static const Color brand = Color(0xFF9A3412);
  static const Color brandDark = Color(0xFF7C2D12);
  static const Color brandDeep = Color(0xFF431407);

  /// Warm peach tint used for containers / icon chips.
  static const Color brandSoft = Color(0xFFFFEDD5);
  static const Color brandSofter = Color(0xFFFFF7ED);

  /// Secondary orange used for supporting accents.
  static const Color secondary = Color(0xFFC2410C);
  static const Color secondarySoft = Color(0xFFFFE7D6);

  /// Fresh green accent / CTA confirmation.
  static const Color accent = Color(0xFF059669);
  static const Color accentDark = Color(0xFF047857);
  static const Color accentSoft = Color(0xFFD1FAE5);

  // ── Neutral ramp (text, surfaces, borders) ───────────────────────────────
  static const Color ink = Color(0xFF0F172A); // primary text
  static const Color inkSoft = Color(0xFF334155); // strong body
  static const Color muted = Color(0xFF64748B); // secondary text
  static const Color faint = Color(0xFF94A3B8); // hints/disabled

  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceLow = Color(0xFFFFFBF5); // warm background
  static const Color surfaceHigh = Color(0xFFF8F2F0); // muted panel

  static const Color border = Color(0xFFF2E6E2); // warm hairline
  static const Color borderStrong = Color(0xFFE5D3CD);

  // ── Semantic ─────────────────────────────────────────────────────────────
  /// Success / available / paid.
  static const Color success = Color(0xFF059669);
  static const Color successSoft = Color(0xFFD1FAE5);
  static const Color successInk = Color(0xFF065F46);

  /// Danger / busy / failed.
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerSoft = Color(0xFFFEE2E2);
  static const Color dangerInk = Color(0xFF7F1D1D);

  /// Pending payment / night surcharge callouts.
  static const Color warning = Color(0xFFD97706);
  static const Color warningSoft = Color(0xFFFEF3C7);
  static const Color warningInk = Color(0xFF92400E);

  /// Confirmed trip / informational.
  static const Color confirmed = Color(0xFF0E7490);
  static const Color confirmedSoft = Color(0xFFCFFAFE);

  // ── Page-background gradient (warm cream) ────────────────────────────────
  static const Color gradientStart = Color(0xFFFFF7ED);
  static const Color gradientEnd = Color(0xFFFFFBEB);

  /// Hand-tuned [ColorScheme] aligned with the skill design system.
  static ColorScheme lightScheme() {
    final base = ColorScheme.fromSeed(
      seedColor: brand,
      brightness: Brightness.light,
    );
    return base.copyWith(
      primary: brand,
      onPrimary: Colors.white,
      primaryContainer: brandSoft,
      onPrimaryContainer: brandDeep,
      secondary: secondary,
      onSecondary: Colors.white,
      secondaryContainer: secondarySoft,
      onSecondaryContainer: brandDark,
      tertiary: accent,
      onTertiary: Colors.white,
      tertiaryContainer: accentSoft,
      onTertiaryContainer: successInk,
      surface: surface,
      onSurface: ink,
      surfaceContainerLowest: surface,
      surfaceContainerLow: surfaceLow,
      surfaceContainer: surfaceLow,
      surfaceContainerHigh: surfaceHigh,
      surfaceContainerHighest: surfaceHigh,
      onSurfaceVariant: muted,
      outline: borderStrong,
      outlineVariant: border,
      error: danger,
      onError: Colors.white,
      errorContainer: dangerSoft,
      onErrorContainer: dangerInk,
    );
  }
}
