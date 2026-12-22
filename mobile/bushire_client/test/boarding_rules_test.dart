import 'package:bushire_client/data/models/trip_result.dart';
import 'package:bushire_client/features/booking/stop_point_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const boarding = [
    StopPoint(point: 'Dar es salaam', amount: 60000),
    StopPoint(point: 'DAR', amount: 60000),
    StopPoint(point: 'moshi', amount: 60000),
  ];
  const dropping = [
    StopPoint(point: 'DAR', amount: 60000),
    StopPoint(point: 'moshi', amount: 60000),
    StopPoint(point: 'arusha', amount: 60000),
  ];

  group('StopPointRules', () {
    test('combines route order and preserves first occurrence', () {
      expect(
        StopPointRules.routeOrder(boarding, dropping),
        ['Dar es salaam', 'DAR', 'moshi', 'arusha'],
      );
    });

    test('rejects reversed and equal stop pairs', () {
      final order = StopPointRules.routeOrder(boarding, dropping);
      expect(StopPointRules.isValidPair(order, 'Dar es salaam', 'arusha'), isTrue);
      expect(StopPointRules.isValidPair(order, 'DAR', 'moshi'), isTrue);
      expect(StopPointRules.isValidPair(order, 'moshi', 'DAR'), isFalse);
      expect(StopPointRules.isValidPair(order, 'DAR', 'DAR'), isFalse);
      expect(StopPointRules.isValidPair(order, null, 'arusha'), isFalse);
    });

    test('filters dropping options to stops after pickup', () {
      expect(
        StopPointRules.droppingOptions(boarding, dropping, 'DAR')
            .map((p) => p.point)
            .toList(),
        ['moshi', 'arusha'],
      );
      expect(
        StopPointRules.droppingOptions(boarding, dropping, 'moshi')
            .map((p) => p.point)
            .toList(),
        ['arusha'],
      );
      expect(
        StopPointRules.droppingOptions(boarding, dropping, 'arusha'),
        isEmpty,
      );
    });

    test('pickup options only include stops with a later drop-off', () {
      expect(
        StopPointRules.pickupOptions(boarding, dropping)
            .map((p) => p.point)
            .toList(),
        ['Dar es salaam', 'DAR', 'moshi'],
      );
      expect(
        StopPointRules.pickupOptions(
          [...boarding, const StopPoint(point: 'arusha')],
          dropping,
        ).map((p) => p.point),
        isNot(contains('arusha')),
      );
    });

    test('picks a valid default dropping point', () {
      expect(
        StopPointRules.defaultDroppingAfter(
          boarding: boarding,
          dropping: dropping,
          pickup: 'moshi',
          preferred: 'DAR',
        ),
        'arusha',
      );
      expect(
        StopPointRules.defaultDroppingAfter(
          boarding: boarding,
          dropping: dropping,
          pickup: 'DAR',
          preferred: 'arusha',
        ),
        'arusha',
      );
      expect(
        StopPointRules.defaultDroppingAfter(
          boarding: boarding,
          dropping: dropping,
          pickup: 'arusha',
          preferred: 'arusha',
        ),
        isNull,
      );
    });

    test('dedupes and ignores blank stop names', () {
      const raw = [
        StopPoint(point: ' DAR '),
        StopPoint(point: 'DAR', amount: 10),
        StopPoint(point: ''),
        StopPoint(point: 'moshi'),
      ];
      final deduped = StopPointRules.dedupe(raw);
      expect(deduped.map((p) => p.point), ['DAR', 'moshi']);
    });
  });
}
