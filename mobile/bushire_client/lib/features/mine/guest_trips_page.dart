import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/auth/session_controller.dart';
import '../../core/strings.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/empty_state.dart';
import 'booking_card.dart';
import 'ticket_page.dart';

/// Ticket list returned by guest phone/email lookup (authorised by the lookup
/// token stored in [SessionController]).
class GuestTripsPage extends StatefulWidget {
  const GuestTripsPage({
    super.key,
    this.initialBookings = const [],
    this.showAppBar = true,
  });

  final List<Booking> initialBookings;
  final bool showAppBar;

  @override
  State<GuestTripsPage> createState() => _GuestTripsPageState();
}

class _GuestTripsPageState extends State<GuestTripsPage> {
  late List<Booking> _bookings;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _bookings = List<Booking>.from(widget.initialBookings);
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = _bookings.isEmpty;
      _error = null;
    });
    try {
      final result =
          await context.read<ClientApi>().bookings(period: 'all');
      if (!mounted) return;
      setState(() {
        _bookings = result.items;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401 || e.statusCode == 403 || e.statusCode == 404) {
        await context.read<SessionController>().clearLookupToken();
        if (!mounted) return;
        setState(() {
          _loading = false;
          _bookings = const [];
          _error = 'Your lookup session expired. Please search again.';
        });
      } else {
        setState(() {
          _loading = false;
          _error = formatUiError(e);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = formatUiError(e);
      });
    }
  }

  Future<void> _openTicket(Booking b) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TicketPage(bookingId: b.id, preview: b),
      ),
    );
    if (mounted) await _refresh();
  }

  Widget _body() {
    if (_loading && _bookings.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_bookings.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          children: [
            const SizedBox(height: 60),
            EmptyState(
              icon: Icons.confirmation_number_outlined,
              title: AppStrings.noTripsYet,
              message: _error ?? AppStrings.noBookingsFound,
              actionLabel: AppStrings.retry,
              onAction: _refresh,
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          for (final b in _bookings)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: BookingCard(
                booking: b,
                onTap: () => _openTicket(b),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showAppBar) {
      return AppGradientBackground(child: _body());
    }
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.myTickets)),
      body: AppGradientBackground(child: _body()),
    );
  }
}
