import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/status_chip.dart';
import '../mine/booking_card.dart';
import '../mine/ticket_page.dart';

/// Combined view of both legs of a round-trip booking.
class RoundTripTicketPage extends StatefulWidget {
  const RoundTripTicketPage({
    super.key,
    required this.booking1Id,
    required this.booking2Id,
    this.previews = const [],
  });

  final int booking1Id;
  final int booking2Id;
  final List<Booking> previews;

  @override
  State<RoundTripTicketPage> createState() => _RoundTripTicketPageState();
}

class _RoundTripTicketPageState extends State<RoundTripTicketPage> {
  Booking? _leg1;
  Booking? _leg2;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.previews.length >= 2) {
      _leg1 = widget.previews[0];
      _leg2 = widget.previews[1];
    } else if (widget.previews.length == 1) {
      _leg1 = widget.previews[0];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = _leg1 == null && _leg2 == null;
      _error = null;
    });
    try {
      final api = context.read<ClientApi>();
      final results = await Future.wait([
        api.booking(widget.booking1Id),
        api.booking(widget.booking2Id),
      ]);
      if (!mounted) return;
      setState(() {
        _leg1 = results[0];
        _leg2 = results[1];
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

  Future<void> _openLeg(Booking b) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TicketPage(bookingId: b.id, preview: b),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l1 = _leg1;
    final l2 = _leg2;
    final paid = (l1?.isPaid ?? false) && (l2?.isPaid ?? false);
    final total = (l1?.amounts.paidTotal ?? 0) + (l2?.amounts.paidTotal ?? 0);
    final status = l1?.paymentStatus ?? l2?.paymentStatus ?? 'Unpaid';

    return Scaffold(
      appBar: AppBar(title: const Text('Round trip tickets')),
      body: AppGradientBackground(
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: paid
                                ? const [Color(0xFF166534), Color(0xFF14532D)]
                                : const [Color(0xFF92400E), Color(0xFF78350F)],
                          ),
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  paid
                                      ? Icons.check_circle_rounded
                                      : Icons.schedule_rounded,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    paid
                                        ? 'Round trip confirmed'
                                        : 'Round trip reserved',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                StatusChip.paymentStatus(status),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (l1 != null)
                              Text(
                                '${l1.route.from} ⇄ ${l1.route.to}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            const SizedBox(height: 6),
                            Text(
                              'Total ${AppFormat.tzs(total)} · 2 legs',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        ErrorBanner(
                          message: _error!,
                          onDismiss: () => setState(() => _error = null),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Text(AppStrings.outboundLeg,
                          style: theme.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      if (l1 != null)
                        BookingCard(
                          booking: l1,
                          onTap: () => _openLeg(l1),
                        )
                      else
                        const _MissingLeg(message: 'Outbound ticket unavailable'),
                      const SizedBox(height: 14),
                      Text(AppStrings.returnLeg,
                          style: theme.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      if (l2 != null)
                        BookingCard(
                          booking: l2,
                          onTap: () => _openLeg(l2),
                        )
                      else
                        const _MissingLeg(message: 'Return ticket unavailable'),
                      const SizedBox(height: 16),
                      Text(
                        'Tap a leg to open its ticket, download the PDF or manage '
                        'cancellation, refund, rebooking and transfer.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _MissingLeg extends StatelessWidget {
  const _MissingLeg({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(message),
      ),
    );
  }
}
