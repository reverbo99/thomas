import 'package:flutter/foundation.dart';

import '../data/api/client_api.dart';
import '../data/models/booking.dart';

/// Customer wallet state (balance from `/api/client/wallet`).
class WalletController extends ChangeNotifier {
  WalletController({required ClientApi clientApi}) : _api = clientApi;

  final ClientApi _api;

  Wallet? _wallet;
  bool _loading = false;
  String? _error;

  Wallet? get wallet => _wallet;
  num get balance => _wallet?.balance ?? 0;
  bool get loading => _loading;
  String? get error => _error;

  Future<void> load({bool force = false}) async {
    if (_loading) return;
    if (_wallet != null && !force) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _wallet = await _api.wallet();
    } catch (e) {
      _error = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  void clear() {
    _wallet = null;
    _error = null;
    notifyListeners();
  }
}
