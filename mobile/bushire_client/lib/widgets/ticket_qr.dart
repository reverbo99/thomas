import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../core/theme/app_colors.dart';

/// Scannable QR code rendered from [data] (same code printed on thermal jobs).
class TicketQr extends StatelessWidget {
  const TicketQr({
    super.key,
    required this.data,
    this.size = 124,
    this.semanticsLabel,
  });

  final String data;
  final double size;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) return const SizedBox.shrink();
    final QrImage? image;
    try {
      image = QrImage(
        QrCode.fromData(
          data: data,
          errorCorrectLevel: QrErrorCorrectLevel.M,
        ),
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
    return Semantics(
      image: true,
      label: semanticsLabel ?? 'QR code $data',
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: CustomPaint(
          painter: _QrPainter(image, data),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.image, this.data);

  final QrImage image;
  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final n = image.moduleCount;
    if (n <= 0) return;
    final module = math.min(size.width, size.height) / n;
    final paint = Paint()
      ..color = const Color(0xFF0F172A)
      ..style = PaintingStyle.fill;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (!image.isDark(r, c)) continue;
        canvas.drawRect(
          Rect.fromLTWH(c * module, r * module, module + 0.2, module + 0.2),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) => oldDelegate.data != data;
}
