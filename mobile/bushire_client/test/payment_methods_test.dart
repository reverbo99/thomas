import 'package:bushire_client/core/payment_methods.dart';
import 'package:bushire_client/data/models/client_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const liveSettings = ClientSettings(
    testMode: false,
    guestPaymentMethods: ['clickpesa', 'mixx', 'dpo', 'airtel'],
    customerPaymentMethods: [
      'clickpesa',
      'mixx',
      'dpo',
      'airtel',
      'wallet',
      'cash',
      'resave',
    ],
  );
  const testSettings = ClientSettings(testMode: true);

  group('ClientSettings.testMode', () {
    test('parses test_mode from /api/client/settings', () {
      final settings = ClientSettings.fromJson({
        'test_mode': true,
        'payment_methods': {
          'guest': ['test_mode', 'clickpesa', 'mixx', 'dpo', 'airtel'],
          'customer': [
            'test_mode',
            'clickpesa',
            'mixx',
            'dpo',
            'airtel',
            'wallet',
            'cash',
            'resave',
          ],
        },
      });
      expect(settings.testMode, isTrue);
      expect(settings.guestPaymentMethods.first, 'test_mode');
    });

    test('defaults missing test_mode to false', () {
      final settings = ClientSettings.fromJson({
        'payment_methods': {
          'guest': ['clickpesa'],
        },
      });
      expect(settings.testMode, isFalse);
    });
  });

  group('PaymentMethods.wireMethod', () {
    test('uses explicit test_mode when advertised by the server', () {
      const settings = ClientSettings(
        testMode: true,
        guestPaymentMethods: ['test_mode', 'clickpesa', 'mixx', 'dpo', 'airtel'],
      );
      expect(
        PaymentMethods.wireMethod(
          settings,
          PaymentMethods.testMode,
          isCustomer: false,
        ),
        'test_mode',
      );
    });

    test('falls back to a gateway key for older server deployments', () {
      expect(
        PaymentMethods.wireMethod(
          liveSettings,
          PaymentMethods.testMode,
          isCustomer: false,
        ),
        'clickpesa',
      );
    });

    test('passes live methods through unchanged', () {
      expect(
        PaymentMethods.wireMethod(
          liveSettings,
          'airtel',
          isCustomer: false,
        ),
        'airtel',
      );
    });
  });

  group('PaymentMethods.available', () {
    test('offers only Test Mode when admin test mode is enabled', () {
      expect(
        PaymentMethods.available(
          testSettings,
          isCustomer: false,
          walletBalance: 0,
        ),
        ['test_mode'],
      );
      expect(
        PaymentMethods.available(
          testSettings,
          isCustomer: true,
          walletBalance: 50000,
        ),
        ['test_mode'],
      );
    });

    test('keeps live methods when test mode is off', () {
      expect(
        PaymentMethods.available(
          liveSettings,
          isCustomer: false,
          walletBalance: 0,
        ),
        ['clickpesa', 'mixx', 'dpo', 'airtel'],
      );
      expect(
        PaymentMethods.available(
          liveSettings,
          isCustomer: true,
          walletBalance: 0,
        ),
        ['clickpesa', 'mixx', 'dpo', 'airtel', 'cash', 'resave'],
      );
      expect(
        PaymentMethods.available(
          liveSettings,
          isCustomer: true,
          walletBalance: 5000,
        ),
        contains('wallet'),
      );
    });

    test('does not require a phone number for test mode', () {
      expect(PaymentMethods.needsPhone('test_mode'), isFalse);
      expect(PaymentMethods.needsPhone('clickpesa'), isTrue);
      expect(PaymentMethods.needsPhone('mixx'), isTrue);
      expect(PaymentMethods.needsPhone('airtel'), isTrue);
      expect(PaymentMethods.needsPhone('dpo'), isFalse);
    });

    test('labels test mode clearly', () {
      expect(PaymentMethods.label('test_mode'), 'Test Mode');
    });
  });
}
