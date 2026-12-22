import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/auth/session_controller.dart';
import '../../core/format.dart';
import '../../core/l10n.dart';
import '../../core/settings_controller.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/wallet_controller.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../data/models/city.dart';
import '../../data/models/search_query.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/city_picker_sheet.dart';
import '../account/login_page.dart';
import '../mine/guest_lookup_page.dart';
import '../mine/ticket_page.dart';
import '../roundtrip/roundtrip_search_page.dart';
import '../search/search_results_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  City? _from;
  City? _to;
  late DateTime _date;
  int _passengers = 1;
  String _busClass = 'any';
  bool _roundTrip = false;
  bool _searching = false;
  bool _loadingHome = true;

  Booking? _nextTrip;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date = DateTime(now.year, now.month, now.day);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadHome());
  }

  Future<void> _loadHome() async {
    if (!mounted) return;
    setState(() => _loadingHome = true);
    final settings = context.read<SettingsController>();
    final session = context.read<SessionController>();
    final wallet = context.read<WalletController>();
    final api = context.read<ClientApi>();
    try {
      await Future.wait([
        settings.load(),
        settings.loadCities(),
        settings.loadPopularRoutes(),
        if (session.isLoggedIn) wallet.load(force: true),
      ]);
      Booking? next;
      if (session.isLoggedIn || session.hasValidLookupToken) {
        try {
          final list = await api.bookings(period: 'upcoming');
          for (final b in list.items) {
            if (b.isPaid || b.isResaved) {
              next = b;
              break;
            }
          }
        } on ApiException catch (e) {
          if (!session.isLoggedIn &&
              (e.statusCode == 401 || e.statusCode == 403 || e.statusCode == 404)) {
            await session.clearLookupToken();
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _nextTrip = next;
        _loadingHome = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingHome = false);
    }
  }

  String _fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickFrom() async {
    final city = await showCityPicker(context, title: context.tr('From city', 'Kutoka mji'));
    if (city != null) setState(() => _from = city);
  }

  Future<void> _pickTo() async {
    final city = await showCityPicker(context, title: context.tr('To city', 'Hadi mji'));
    if (city != null) setState(() => _to = city);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(today) ? today : _date,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  void _swap() {
    setState(() {
      final tmp = _from;
      _from = _to;
      _to = tmp;
    });
  }

  void _search() {
    HapticFeedback.selectionClick();
    final from = _from;
    final to = _to;
    if (from == null || to == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr(
            'Choose departure and arrival cities',
            'Chagua mji wa kuanzia na wa kufikia',
          )),
        ),
      );
      return;
    }
    if (from.id == to.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr(
            'From and To cities must be different',
            'Mji wa kuanzia na kufikia lazima uwe tofauti',
          )),
        ),
      );
      return;
    }
    final query = SearchQuery(
      from: from,
      to: to,
      departureDate: _fmtDate(_date),
      busClass: _busClass,
      passengers: _passengers,
    );
    if (_roundTrip) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RoundTripSearchPage(initialQuery: query),
        ),
      );
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SearchResultsPage(query: query),
        ),
      );
    }
  }

  Future<void> _runPopular(PopularRoute route) async {
    HapticFeedback.selectionClick();
    setState(() {
      _from = route.fromCity;
      _to = route.toCity;
    });
    _search();
  }

  Future<void> _openLogin() async {
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(builder: (_) => const LoginPage()),
    );
    await _loadHome();
  }

  void _findMyTicket() {
    final session = context.read<SessionController>();
    if (session.isLoggedIn) {
      MainShellBridge.requestTab(1);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const GuestLookupPage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = context.watch<SessionController>();
    final settings = context.watch<SettingsController>();

    return Scaffold(
      body: AppGradientBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _loadHome,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
              children: [
                _header(context, session),
                const SizedBox(height: 16),
                _searchCard(context),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _findMyTicket,
                        icon: const Icon(Icons.search_rounded),
                        label: Text(AppStrings.findMyTicket),
                      ),
                    ),
                  ],
                ),
                if (settings.popularRoutes.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Text(
                    AppStrings.popularRoutes,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  Column(
                    children: [
                      for (var i = 0; i < settings.popularRoutes.length; i++) ...[
                        _PopularRouteCard(
                          route: settings.popularRoutes[i],
                          onTap: () => _runPopular(settings.popularRoutes[i]),
                        ),
                        if (i < settings.popularRoutes.length - 1)
                          const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ],
                const SizedBox(height: 22),
                if (_nextTrip != null) ...[
                  Text(AppStrings.nextTrip, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 10),
                  _NextTripCard(
                    booking: _nextTrip!,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              TicketPage(bookingId: _nextTrip!.id, preview: _nextTrip),
                        ),
                      );
                      _loadHome();
                    },
                  ),
                ] else if (_loadingHome)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (settings.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      context.tr(
                        'Could not load settings. Pull down to retry.',
                        'Imeshindwa kupakia mipangilio. Vuta chini kujaribu tena.',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, SessionController session) {
    final theme = Theme.of(context);
    final user = session.currentUser;
    final wallet = context.watch<WalletController>();
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.appName,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 2),
              if (session.isLoggedIn && user != null)
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        user.name,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.successSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Wallet ${AppFormat.tzs(wallet.balance)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF166534),
                        ),
                      ),
                    ),
                  ],
                )
              else
                Text(
                  AppStrings.brandTagline,
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted),
                ),
            ],
          ),
        ),
        if (session.isLoggedIn)
          CircleAvatar(
            radius: 22,
            backgroundColor: AppColors.brand,
            child: Text(
              (user?.name.trim().isNotEmpty ?? false)
                  ? user!.name.trim()[0].toUpperCase()
                  : 'U',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          )
        else
          TextButton.icon(
            onPressed: _openLogin,
            icon: const Icon(Icons.person_outline),
            label: const Text(AppStrings.loginRegister),
          ),
      ],
    );
  }

  Widget _searchCard(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(context.tr('One way', 'Kwenda tu')),
                  icon: const Icon(Icons.arrow_forward_rounded),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(context.tr('Round trip', 'Kwenda na kurudi')),
                  icon: const Icon(Icons.repeat_rounded),
                ),
              ],
              selected: {_roundTrip},
              onSelectionChanged: (s) => setState(() => _roundTrip = s.first),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _PickerField(
                    label: context.tr('From', 'Kutoka'),
                    value: _from?.name,
                    icon: Icons.trip_origin,
                    onTap: _pickFrom,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: IconButton(
                    tooltip: context.tr('Swap cities', 'Badili miji'),
                    onPressed: _swap,
                    icon: const Icon(Icons.swap_horiz_rounded),
                  ),
                ),
                Expanded(
                  child: _PickerField(
                    label: context.tr('To', 'Hadi'),
                    value: _to?.name,
                    icon: Icons.location_on_outlined,
                    onTap: _pickTo,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _PickerField(
                    label: context.tr('Date', 'Tarehe'),
                    value: AppFormat.date(_fmtDate(_date)),
                    icon: Icons.calendar_month_outlined,
                    onTap: _pickDate,
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('Passengers', 'Abiria'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceLow,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Decrease passengers',
                            onPressed: _passengers > 1
                                ? () => setState(() => _passengers--)
                                : null,
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          Text(
                            '$_passengers',
                            style: theme.textTheme.titleMedium,
                          ),
                          IconButton(
                            tooltip: 'Increase passengers',
                            onPressed: _passengers < 6
                                ? () => setState(() => _passengers++)
                                : null,
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _busClass,
              decoration: InputDecoration(
                labelText: context.tr('Bus class', 'Aina ya basi'),
                prefixIcon: const Icon(Icons.directions_bus_outlined),
              ),
              items: const [
                DropdownMenuItem(value: 'any', child: Text(AppStrings.anyClass)),
                DropdownMenuItem(value: '10', child: Text('Class 10')),
                DropdownMenuItem(value: '20', child: Text('Class 20')),
                DropdownMenuItem(value: '30', child: Text('Class 30')),
                DropdownMenuItem(value: '40', child: Text('Class 40')),
              ],
              onChanged: (v) => setState(() => _busClass = v ?? 'any'),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _searching ? null : _search,
              icon: const Icon(Icons.search_rounded),
              label: Text(context.tr('Search buses', 'Tafuta mabasi')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Allows Home to request a tab switch on the shell without importing it
/// directly (the shell installs the callback).
abstract final class MainShellBridge {
  static void Function(int index)? onRequestTab;

  static void requestTab(int index) => onRequestTab?.call(index);
}

class _PopularRouteCard extends StatelessWidget {
  const _PopularRouteCard({required this.route, required this.onTap});

  final PopularRoute route;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final price = route.priceFrom;
    return Semantics(
      button: true,
      label:
          '${route.fromCity.name} to ${route.toCity.name}${price != null ? ', from ${AppFormat.tzs(price)}' : ''}',
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.brandSofter,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.route_rounded,
                      size: 21,
                      color: AppColors.brand,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${route.fromCity.name} → ${route.toCity.name}',
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        if (price != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            'From ${AppFormat.tzs(price)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.accentDark,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String? value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: AppColors.border),
    );
    return Semantics(
      button: true,
      label: '$label, ${value ?? 'not selected'}',
      child: Material(
        color: AppColors.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Icon(icon, size: 17, color: theme.colorScheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppColors.muted,
                            height: 1.15,
                          ),
                        ),
                        Text(
                          value ?? '—',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NextTripCard extends StatelessWidget {
  const _NextTripCard({required this.booking, required this.onTap});

  final Booking booking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.directions_bus_rounded,
                    color: AppColors.brand),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${booking.route.from} → ${booking.route.to}',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${AppFormat.date(booking.travelDate)}'
                      '${booking.scheduleStart.isNotEmpty ? ' · ${AppFormat.time(booking.scheduleStart)}' : ''}',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (booking.seatCsv.isNotEmpty)
                      Text(
                        'Seat ${booking.seatCsv}',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}
