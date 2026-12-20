import 'package:bushire_client/data/models/booking.dart';
import 'package:bushire_client/features/booking/payment_waiting_controller.dart';
import 'package:flutter_test/flutter_test.dart';

BookingStatus _status(String paymentStatus, {int id = 1}) => BookingStatus(
      id: id,
      bookingCode: 'HIS-000$id',
      paymentStatus: paymentStatus,
    );

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('checkNow marks paid and stops polling', () async {
    var calls = 0;
    final controller = PaymentWaitingController(
      fetchStatus: () async {
        calls++;
        return calls == 1 ? _status('Unpaid') : _status('Paid');
      },
      pollInterval: const Duration(milliseconds: 5),
    );

    await controller.checkNow();
    expect(controller.isPaid, isFalse);
    expect(calls, 1);

    await controller.checkNow();
    expect(controller.isPaid, isTrue);
    expect(controller.isTerminal, isTrue);
    expect(controller.status?.bookingCode, 'HIS-0001');
    controller.dispose();
  });

  test('polling stops on terminal Paid status', () async {
    var calls = 0;
    final controller = PaymentWaitingController(
      fetchStatus: () async {
        calls++;
        if (calls >= 2) return _status('Paid');
        return _status('Unpaid');
      },
      pollInterval: const Duration(milliseconds: 10),
    );
    controller.start();
    expect(controller.polling, isTrue);

    await _wait(2500);
    expect(controller.isPaid, isTrue);
    expect(controller.polling, isFalse);
    final callsAtStop = calls;
    await _wait(60);
    expect(calls, callsAtStop, reason: 'no polling after terminal state');
    controller.dispose();
  });

  test('polling stops on Fail and reports failed', () async {
    var calls = 0;
    final controller = PaymentWaitingController(
      fetchStatus: () async {
        calls++;
        return _status('Fail');
      },
      pollInterval: const Duration(milliseconds: 10),
    );
    controller.start();
    await _wait(2300);
    expect(controller.isFailed, isTrue);
    expect(controller.isTerminal, isTrue);
    expect(controller.polling, isFalse);
    expect(calls, 1);
    controller.dispose();
  });

  test('times out after maxDuration', () async {
    var calls = 0;
    final controller = PaymentWaitingController(
      fetchStatus: () async {
        calls++;
        return _status('Unpaid');
      },
      pollInterval: const Duration(milliseconds: 10),
      maxDuration: const Duration(milliseconds: 500),
    );
    controller.start();
    await _wait(2300);
    expect(controller.timedOut, isTrue);
    expect(controller.polling, isFalse);
    expect(controller.isPaid, isFalse);

    // Manual check still works after timeout.
    calls = 0;
    controller.resume();
    await controller.checkNow();
    expect(calls, greaterThan(0));
    controller.dispose();
  });

  test('records API errors and continues', () async {
    var calls = 0;
    final controller = PaymentWaitingController(
      fetchStatus: () async {
        calls++;
        if (calls == 1) throw Exception('boom');
        return _status('Paid');
      },
    );
    await controller.checkNow();
    expect(controller.error, contains('boom'));
    await controller.checkNow();
    expect(controller.error, isNull);
    expect(controller.isPaid, isTrue);
    controller.dispose();
  });
}
