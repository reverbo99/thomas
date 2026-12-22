import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/auth/session_controller.dart';
import 'core/di/app_scope.dart';
import 'core/l10n.dart';
import 'core/navigation/main_shell.dart';
import 'core/printing/printer_service.dart';
import 'core/settings_controller.dart';
import 'core/strings.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/wallet_controller.dart';
import 'data/api/api_client.dart';
import 'data/api/client_api.dart';
import 'data/local/draft_store.dart';
import 'data/local/token_store.dart';
import 'data/repositories/booking_repository.dart';
import 'data/repositories/coaster_repository.dart';

/// Root widget: wires API client, session, providers and navigation shell.
class BushireClientApp extends StatefulWidget {
  const BushireClientApp({super.key});

  @override
  State<BushireClientApp> createState() => _BushireClientAppState();
}

class _BushireClientAppState extends State<BushireClientApp> {
  late final TokenStore _tokenStore;
  late final DraftStore _draftStore;
  late final ApiClient _apiClient;
  late final ClientApi _clientApi;
  late final SessionController _session;
  late final SettingsController _settings;
  late final WalletController _wallet;
  late final LocaleController _locale;
  late final PrinterService _printerService;
  late final AppServices _services;

  bool _booting = true;

  @override
  void initState() {
    super.initState();
    _tokenStore = TokenStore();
    _draftStore = DraftStore();

    _apiClient = ApiClient(
      tokenReader: _tokenStore.readToken,
      guestTokenReader: _tokenStore.readGuestToken,
      lookupTokenReader: _tokenStore.readLookupToken,
    );
    _clientApi = ClientApi(_apiClient);
    _session = SessionController(
      tokenStore: _tokenStore,
      clientApi: _clientApi,
    );
    _apiClient.onUnauthorized = _session.handleUnauthorized;
    _settings = SettingsController(clientApi: _clientApi);
    _wallet = WalletController(clientApi: _clientApi);
    _locale = LocaleController();
    LocaleController.install(_locale);
    _printerService = PrinterService();

    _services = AppServices(
      authRepository: _session,
      apiClient: _apiClient,
      coasterRepository: CoasterRepository(
        apiClient: _apiClient,
        isLoggedIn: () => _session.isLoggedIn,
      ),
      bookingRepository: BookingRepository(apiClient: _apiClient),
    );

    _boot();
  }

  Future<void> _boot() async {
    try {
      await Future.wait([
        _locale.load(),
        _session.restore(),
      ]);
    } catch (_) {
      // Startup must never block on the network or storage.
    }
    if (mounted) setState(() => _booting = false);
  }

  @override
  void dispose() {
    _apiClient.close();
    _session.dispose();
    _settings.dispose();
    _wallet.dispose();
    _locale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: _apiClient),
        Provider<ClientApi>.value(value: _clientApi),
        Provider<DraftStore>.value(value: _draftStore),
        Provider<PrinterService>.value(value: _printerService),
        ChangeNotifierProvider<SessionController>.value(value: _session),
        ChangeNotifierProvider<SettingsController>.value(value: _settings),
        ChangeNotifierProvider<WalletController>.value(value: _wallet),
        ChangeNotifierProvider<LocaleController>.value(value: _locale),
      ],
      child: MaterialApp(
        title: AppStrings.appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        builder: (context, child) => AppScope(
          services: _services,
          child: child ?? const SizedBox.shrink(),
        ),
        home: _booting ? const _SplashGate() : const MainShell(),
      ),
    );
  }
}

class _SplashGate extends StatelessWidget {
  const _SplashGate();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.directions_bus_rounded, size: 56, color: AppColors.brand),
            SizedBox(height: 14),
            Text(
              AppStrings.appName,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            SizedBox(height: 18),
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.6),
            ),
          ],
        ),
      ),
    );
  }
}
