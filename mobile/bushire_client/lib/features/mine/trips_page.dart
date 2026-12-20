import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/auth/session_controller.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/empty_state.dart';
import 'booking_card.dart';
import 'guest_lookup_page.dart';
import 'guest_trips_page.dart';
import 'ticket_page.dart';

/// Customer My Tickets tab with Upcoming / Past / All filters.
class TripsPage extends StatefulWidget {
  const TripsPage({super.key});

  @override
  State<TripsPage> createState() => _TripsPageState();
}

class _TripsPageState extends State<TripsPage> {
  String _period = 'upcoming';
  List<Booking> _items = const [];
  BookingListMeta _meta = const BookingListMeta();
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    try {
      final result = await context
          .read<ClientApi>()
          .bookings(period: _period, page: 1);
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _meta = result.meta;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = formatUiError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = formatUiError(e);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _meta.currentPage >= _meta.lastPage) return;
    setState(() => _loadingMore = true);
    try {
      final result = await context.read<ClientApi>().bookings(
            period: _period,
            page: _meta.currentPage + 1,
          );
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...result.items];
        _meta = result.meta;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _switchPeriod(String p) async {
    if (_period == p) return;
    setState(() {
      _period = p;
      _items = const [];
      _meta = const BookingListMeta();
    });
    await _load();
  }

  Future<void> _openTicket(Booking b) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TicketPage(bookingId: b.id, preview: b),
      ),
    );
    if (mounted) await _load();
  }

  List<_TripEntry> _entries() {
    final order = <String>[];
    final byRef = <String, List<Booking>>{};
    for (final b in _items) {
      final ref = (b.transactionRefId ?? '').trim();
      if (ref.isEmpty) {
        order.add('single:${b.id}');
        byRef['single:${b.id}'] = [b];
      } else {
        if (!byRef.containsKey('rt:$ref')) {
          order.add('rt:$ref');
          byRef['rt:$ref'] = [];
        }
        byRef['rt:$ref']!.add(b);
      }
    }
    final out = <_TripEntry>[];
    for (final key in order) {
      final list = byRef[key]!;
      if (key.startsWith('rt:') && list.length > 1) {
        out.add(_TripEntry(isRoundTrip: true, bookings: list));
      } else {
        for (final b in list) {
          out.add(_TripEntry(isRoundTrip: false, bookings: [b]));
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = _entries();

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.myTickets),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: AppGradientBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'upcoming',
                      label: Text(AppStrings.upcoming),
                    ),
                    ButtonSegment(
                      value: 'past',
                      label: Text(AppStrings.past),
                    ),
                    ButtonSegment(
                      value: 'all',
                      label: Text(AppStrings.allTrips),
                    ),
                  ],
                  selected: {_period},
                  onSelectionChanged: (s) => _switchPeriod(s.first),
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null && _items.isEmpty
                        ? EmptyState(
                            icon: Icons.cloud_off_rounded,
                            title: 'Could not load trips',
                            message: _error,
                            actionLabel: AppStrings.retry,
                            onAction: _load,
                          )
                        : entries.isEmpty
                            ? RefreshIndicator(
                                onRefresh: _load,
                                child: ListView(
                                  children: const [
                                    SizedBox(height: 60),
                                    EmptyState(
                                      icon: Icons.luggage_outlined,
                                      title: AppStrings.noTripsYet,
                                      message:
                                          'Booked tickets will appear here.',
                                    ),
                                  ],
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: _load,
                                child: ListView(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 28),
                                  children: [
                                    if (_error != null)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 10),
                                        child: Text(
                                          _error!,
                                          style: TextStyle(
                                            color: theme.colorScheme.error,
                                          ),
                                        ),
                                      ),
                                    for (final e in entries) ...[
                                      if (e.isRoundTrip)
                                        Container(
                                          margin:
                                              const EdgeInsets.only(bottom: 10),
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: AppColors.brandSoft
                                                .withValues(alpha: 0.55),
                                            borderRadius:
                                                BorderRadius.circular(22),
                                            border: Border.all(
                                              color: AppColors.brand
                                                  .withValues(alpha: 0.25),
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Padding(
                                                padding: const EdgeInsets
                                                    .fromLTRB(6, 2, 6, 6),
                                                child: Row(
                                                  children: [
                                                    const Icon(
                                                      Icons.repeat_rounded,
                                                      size: 16,
                                                      color: AppColors.brand,
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      'Round trip',
                                                      style: theme
                                                          .textTheme.labelLarge
                                                          ?.copyWith(
                                                        color: AppColors.brand,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              for (final b in e.bookings)
                                                Padding(
                                                  padding: const EdgeInsets.only(
                                                    bottom: 6,
                                                  ),
                                                  child: BookingCard(
                                                    booking: b,
                                                    onTap: () => _openTicket(b),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        )
                                      else
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 10),
                                          child: BookingCard(
                                            booking: e.bookings.first,
                                            onTap: () =>
                                                _openTicket(e.bookings.first),
                                          ),
                                        ),
                                    ],
                                    if (_meta.currentPage < _meta.lastPage)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: OutlinedButton(
                                          onPressed: _loadingMore
                                              ? null
                                              : _loadMore,
                                          child: Text(
                                            _loadingMore
                                                ? 'Loading…'
                                                : 'Load more',
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TripEntry {
  const _TripEntry({required this.isRoundTrip, required this.bookings});

  final bool isRoundTrip;
  final List<Booking> bookings;
}

/// Trips tab wrapper: shows customer tickets when signed in, otherwise the
/// guest lookup entry / stored lookup results.
class TripsTab extends StatelessWidget {
  const TripsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    if (session.isLoggedIn) return const TripsPage();
    return const _GuestTripsTab();
  }
}

class _GuestTripsTab extends StatelessWidget {
  const _GuestTripsTab();

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    if (session.hasValidLookupToken) {
      return const GuestTripsPage(showAppBar: false);
    }
    return const GuestLookupPage();
  }
}
