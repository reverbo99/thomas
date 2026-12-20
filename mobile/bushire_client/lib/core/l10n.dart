import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lightweight EN/SW localization for the client ticketing screens.
///
/// Special Hire screens use the English [AppStrings] constants directly.
class LocaleController extends ChangeNotifier {
  LocaleController({SharedPreferences? prefs}) : _prefs = prefs;

  static const _key = 'client_locale';

  SharedPreferences? _prefs;
  String _code = 'en';

  String get code => _code;
  bool get isSwahili => _code == 'sw';

  Future<void> load() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final stored = _prefs!.getString(_key);
      if (stored == 'en' || stored == 'sw') {
        _code = stored!;
      }
    } catch (_) {
      // SharedPreferences unavailable (tests) — keep default.
    }
  }

  Future<void> setLocale(String code) async {
    if (code != 'en' && code != 'sw') return;
    if (_code == code) return;
    _code = code;
    notifyListeners();
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setString(_key, code);
    } catch (_) {
      // Persistence is best effort.
    }
  }

  void toggle() {
    setLocale(_code == 'en' ? 'sw' : 'en');
  }

  static LocaleController _current = LocaleController();

  static LocaleController get current => _current;

  static void install(LocaleController controller) {
    _current = controller;
  }
}

/// Translate [en] / [sw] using the installed [LocaleController].
String tr(BuildContext context, String en, String sw) =>
    LocaleController.current.isSwahili ? sw : en;

/// Shorthand: `context.tr('Search', 'Tafuta')`.
extension L10nContext on BuildContext {
  String tr(String en, String sw) =>
      LocaleController.current.isSwahili ? sw : en;
}
