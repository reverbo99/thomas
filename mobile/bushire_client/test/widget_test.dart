import 'package:bushire_client/data/models/quote.dart';
import 'package:bushire_client/widgets/quote_breakdown_card.dart';
import 'package:bushire_client/widgets/seat_widget.dart';
import 'package:bushire_client/widgets/status_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SeatWidget', () {
    testWidgets('renders label and reports taps when available',
        (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SeatWidget(
              label: 'A2',
              state: SeatVisualState.available,
              onTap: () => taps++,
            ),
          ),
        ),
      );
      expect(find.text('A2'), findsOneWidget);
      await tester.tap(find.byType(SeatWidget));
      expect(taps, 1);
    });

    testWidgets('taken seat ignores taps', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SeatWidget(
              label: 'A1',
              state: SeatVisualState.taken,
              onTap: () => taps++,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(SeatWidget), warnIfMissed: false);
      expect(taps, 0);
    });

    testWidgets('SeatLegend renders all three states', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Center(child: SeatLegend()))),
      );
      expect(find.text('Available'), findsOneWidget);
      expect(find.text('Selected'), findsOneWidget);
      expect(find.text('Taken'), findsOneWidget);
    });
  });

  group('StatusChip payment mapping', () {
    StatusTone toneFor(String status) {
      final chip = StatusChip.paymentStatus(status);
      return chip.tone;
    }

    test('maps statuses to expected tones', () {
      expect(toneFor('Paid'), StatusTone.success);
      expect(toneFor('Reserved'), StatusTone.success);
      expect(toneFor('Unpaid'), StatusTone.warning);
      expect(toneFor('resaved'), StatusTone.warning);
      expect(toneFor('Fail'), StatusTone.danger);
      expect(toneFor('Cancel'), StatusTone.danger);
      expect(toneFor('Refunded'), StatusTone.danger);
      expect(toneFor('Refund Pending'), StatusTone.confirmed);
    });

    testWidgets('renders pretty label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: StatusChip.paymentStatus('refund pending')),
        ),
      );
      expect(find.text('Refund pending'), findsOneWidget);
    });
  });

  group('QuoteBreakdownCard', () {
    testWidgets('renders server-returned amounts', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: QuoteBreakdownCard(
                title: 'Price breakdown',
                breakdown: QuoteBreakdown(
                  fare: 40000,
                  serviceFee: 2000,
                  discountAmount: 4000,
                  discountCode: 'SAVE10',
                  payableTotal: 38000,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Price breakdown'), findsOneWidget);
      expect(find.text('TZS 40,000'), findsOneWidget);
      expect(find.text('TZS 2,000'), findsOneWidget);
      expect(find.text('- TZS 4,000'), findsOneWidget);
      expect(find.text('TZS 38,000'), findsOneWidget);
    });
  });
}
