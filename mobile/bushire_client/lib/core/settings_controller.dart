import 'package:flutter/foundation.dart';

import '../data/api/client_api.dart';
import '../data/models/city.dart';
import '../data/models/client_settings.dart';

/// Loads and caches reference data: `/api/client/settings`, cities, popular
/// routes.
class SettingsController extends ChangeNotifier {
  SettingsController({required ClientApi clientApi}) : _api = clientApi;

  final ClientApi _api;

  ClientSettings _settings = const ClientSettings();
  bool _loaded = false;
  bool _loading = false;
  String? _error;

  List<City> _cities = const [];
  List<PopularRoute> _popularRoutes = const [];
  bool _citiesLoaded = false;

  ClientSettings get settings => _settings;
  bool get isLoaded => _loaded;
  bool get isLoading => _loading;
  String? get error => _error;
  List<City> get cities => _cities;
  List<PopularRoute> get popularRoutes => _popularRoutes;

  Future<void> load({bool force = false}) async {
    if (_loading) return;
    if (_loaded && !force) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _settings = await _api.settings();
      _loaded = true;
    } catch (e) {
      _error = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<List<City>> loadCities({bool force = false}) async {
    if (_citiesLoaded && !force) return _cities;
    try {
      _cities = await _api.cities();
      _citiesLoaded = true;
      notifyListeners();
    } catch (_) {
      // Keep the previous list and let callers show the error / offer retry.
      rethrow;
    }
    return _cities;
  }

  Future<List<City>> searchCities(String query) async {
    final q = query.trim();
    if (q.isEmpty) return _cities.isNotEmpty ? _cities : loadCities();
    try {
      final remote = await _api.cities(q: q);
      if (remote.isNotEmpty) return remote;
    } catch (_) {
      // Fall back to local filtering.
    }
    return _cities
        .where((c) => c.name.toLowerCase().contains(q.toLowerCase()))
        .toList(growable: false);
  }

  Future<void> loadPopularRoutes({bool force = false}) async {
    if (_popularRoutes.isNotEmpty && !force) return;
    try {
      _popularRoutes = await _api.popularRoutes();
      notifyListeners();
    } catch (_) {
      // Optional content — ignore failures.
    }
  }
}
