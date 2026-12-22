import '../data/models/client_settings.dart';
import 'format.dart';
import 'strings.dart';

/// Shared payment-method rules for single, round-trip and resaved bookings.
abstract final class PaymentMethods {
  static const String testMode = 'test_mode';

  static const List<String> _gateways = [
    'clickpesa',
    'mixx',
    'dpo',
    'airtel',
  ];

  /// Methods available to the user. While admin test mode is enabled the app
  /// offers the instant test payment so no live gateway or phone prompt is
  /// required.
  static List<String> available(
    ClientSettings settings, {
    required bool isCustomer,
    required num walletBalance,
  }) {
    if (settings.testMode) return const [testMode];
    final raw = settings.paymentMethods(isCustomer: isCustomer);
    final out = <String>[];
    for (final m in raw) {
      final key = m.toLowerCase().trim();
      if (key == testMode) continue;
      if (!isCustomer &&
          (key == 'wallet' || key == 'cash' || key == 'resave')) {
        continue;
      }
      if (key == 'wallet' && walletBalance <= 0) continue;
      if (!out.contains(key)) out.add(key);
    }
    return out;
  }

  /// Method key sent to the booking API. The explicit `test_mode` key is
  /// used once the server advertises it; older deployments only test-settle
  /// existing gateway keys, which their global test-mode branch handles
  /// without contacting the gateway.
  static String wireMethod(
    ClientSettings settings,
    String selected, {
    required bool isCustomer,
  }) {
    if (selected != testMode) return selected;
    final advertised = settings
        .paymentMethods(isCustomer: isCustomer)
        .map((m) => m.toLowerCase().trim())
        .toList(growable: false);
    if (advertised.contains(testMode)) return testMode;
    for (final gateway in _gateways) {
      if (advertised.contains(gateway)) return gateway;
    }
    return _gateways.first;
  }

  static bool needsPhone(String method) =>
      method == 'clickpesa' || method == 'mixx' || method == 'airtel';

  static bool isGateway(String method) => _gateways.contains(method);

  static String label(String method, {num walletBalance = 0}) {
    switch (method) {
      case testMode:
        return 'Test Mode';
      case 'clickpesa':
        return 'ClickPesa';
      case 'mixx':
        return 'Mixx by Yas';
      case 'dpo':
        return 'DPO';
      case 'airtel':
        return 'Airtel Money';
      case 'wallet':
        return 'Wallet (${AppFormat.tzs(walletBalance)})';
      case 'cash':
        return AppStrings.payCash;
      case 'resave':
        return AppStrings.resavePayLater;
      default:
        return method.isEmpty
            ? method
            : method[0].toUpperCase() + method.substring(1);
    }
  }
}
