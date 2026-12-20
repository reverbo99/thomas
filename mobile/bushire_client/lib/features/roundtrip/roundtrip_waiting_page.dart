import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import '../booking/payment_waiting_controller.dart';
import 'roundtrip_ticket_page.dart';

/// Polls the combined round-trip status until both legs settle.
class RoundTripWaitingPage extends StatefulWidget {
  const RoundTripWaitingPage({
    super.key,
    required this.booking1Id,
    required this.booking2Id,
    required this.method,
    this.previews = const [],
    this.paymentMessage,
    this.instructions,
  });

  final int booking1Id;
  final int booking2Id;
  final String method;
  final List<Booking> previews;
  final String? paymentMessage;
  final String? instructions;

  @override
  State<RoundTripWaitingPage> createState() => _RoundTripWaitingPageState();
}

class _RoundTripWaitingPageState extends State<RoundTripWaitingPage>
    with WidgetsBindingObserver {
  late final PaymentWaitingController _controller;
  bool _navigated = false;
  bool _cancelling = false;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final api = context.read<ClientApi>();
    _controller = PaymentWaitingController(
      fetchStatus: () async {
        final rt = await api.roundTripStatus(
          widget.booking1Id,
          widget.booking2Id,
        );
        final l1 = rt.leg1;
        final l2 = rt.leg2;
        final bothPaid = (l1?.isPaid ?? false) && (l2?.isPaid ?? false);
        var status = rt.paymentStatus;
        if (bothPaid && !PaymentStatus.isPaidLike(status)) {
          status = PaymentStatus.paid;
        }
        final preview = widget.previews.isNotEmpty
            ? widget.previews.first
            : l1?.booking ?? l2?.booking;
        return BookingStatus(
          id: widget.booking1Id,
          bookingCode: l1?.bookingCode ??
              l2?.bookingCode ??
              preview?.bookingCode ??
              '',
          paymentStatus: status,
          resavedUntil: l1?.resavedUntil ?? l2?.resavedUntil,
          travelDate: l1?.travelDate ?? preview?.travelDate ?? '',
          seat: l1?.seat ?? preview?.seatCsv ?? '',
          paymentMethod: l1?.paymentMethod ?? widget.method,
          amounts: l1?.amounts ?? preview?.amounts ?? const BookingAmounts(),
          ticketReady: bothPaid,
          booking: preview,
        );
      },
    );
    _controller.addListener(_onChange);
    _controller.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onChange);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_controller.isTerminal) {
      _controller.resume();
      _controller.checkNow();
    }
  }

  void _onChange() {
    if (!mounted) return;
    if ((_controller.isPaid || _controller.isResaved) && !_navigated) {
      _navigated = true;
      _goToTicket();
      return;
    }
    setState(() {});
  }

  Future<void> _goToTicket() async {
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => RoundTripTicketPage(
          booking1Id: widget.booking1Id,
          booking2Id: widget.booking2Id,
          previews: widget.previews,
        ),
      ),
      (route) => route.isFirst,
    );
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.cancelBooking),
        content: const Text(
          'Cancel this unpaid round-trip booking? Both legs will be released.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(AppStrings.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _cancelling = true;
      _actionError = null;
    });
    final api = context.read<ClientApi>();
    _controller.stop();
    try {
      await api.cancelBooking(widget.booking1Id);
      try {
        await api.cancelBooking(widget.booking2Id);
      } catch (_) {}
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Booking cancelled')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _actionError = formatUiError(e));
      _controller.resume();
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failed = _controller.isFailed;
    final timedOut = _controller.timedOut;
    final amount = widget.previews.isNotEmpty
        ? widget.previews
            .fold<num>(0, (sum, b) => sum + b.amounts.paidTotal)
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          failed ? AppStrings.paymentFailed : AppStrings.waitingForPaymentTitle,
        ),
      ),
      body: AppGradientBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      if (failed)
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.danger,
                          size: 56,
                        )
                      else
                        const SizedBox(
                          width: 56,
                          height: 56,
                          child: CircularProgressIndicator(strokeWidth: 4),
                        ),
                      const SizedBox(height: 14),
                      Text(
                        failed
                            ? 'Payment was not completed'
                            : timedOut
                                ? 'Still waiting for confirmation'
                                : 'Processing round-trip payment',
                        style: theme.textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        failed
                            ? (_controller.status?.paymentStatus ??
                                'The payment was declined or cancelled.')
                            : 'Both legs are confirmed together once payment completes.',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: AppColors.muted),
                        textAlign: TextAlign.center,
                      ),
                      if (amount != null && amount > 0) ...[
                        const SizedBox(height: 12),
                        Text(
                          AppFormat.tzs(amount),
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                      if ((widget.paymentMessage ?? '').isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          widget.paymentMessage!,
                          style: theme.textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                      if ((widget.instructions ?? '').isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLow,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            widget.instructions!,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_controller.error != null) ...[
                const SizedBox(height: 12),
                ErrorBanner(message: sanitizeUiError(_controller.error!)),
              ],
              if (_actionError != null) ...[
                const SizedBox(height: 12),
                ErrorBanner(
                  message: _actionError!,
                  onDismiss: () => setState(() => _actionError = null),
                ),
              ],
              const SizedBox(height: 18),
              if (!failed) ...[
                PrimaryButton(
                  label: AppStrings.checkPaymentNow,
                  isLoading: _controller.checking,
                  onPressed: _controller.checking
                      ? null
                      : () => _controller.checkNow(),
                ),
                const SizedBox(height: 10),
              ],
              if (failed || timedOut) ...[
                OutlinedButton.icon(
                  onPressed: _controller.checking
                      ? null
                      : () {
                          _controller.resume();
                          _controller.checkNow();
                        },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text(AppStrings.retry),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: const Text(AppStrings.tryAnotherMethod),
                ),
                const SizedBox(height: 10),
              ],
              TextButton.icon(
                onPressed: _cancelling ? null : _cancel,
                icon: _cancelling
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.close_rounded),
                label: const Text(AppStrings.cancelBooking),
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
