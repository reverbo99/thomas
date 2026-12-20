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
import '../../widgets/primary_button.dart';
import '../mine/ticket_page.dart';
import 'payment_waiting_controller.dart';

/// Polls booking status after initiating a push/redirect/ussd payment.
class PaymentWaitingPage extends StatefulWidget {
  const PaymentWaitingPage({
    super.key,
    required this.bookingId,
    required this.method,
    this.bookingCode = '',
    this.preview,
    this.paymentMessage,
    this.instructions,
    this.treatResavedAsPending = false,
  });

  final int bookingId;
  final String method;
  final String bookingCode;
  final Booking? preview;
  final String? paymentMessage;
  final String? instructions;

  /// When paying an already-resaved ticket by gateway, the server keeps
  /// `payment_status = resaved` until the callback settles it. Treat that
  /// status as pending instead of a completed reservation.
  final bool treatResavedAsPending;

  @override
  State<PaymentWaitingPage> createState() => _PaymentWaitingPageState();
}

class _PaymentWaitingPageState extends State<PaymentWaitingPage>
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
        final status = await api.bookingStatus(widget.bookingId);
        if (widget.treatResavedAsPending && status.isResaved) {
          return BookingStatus(
            id: status.id,
            bookingCode: status.bookingCode,
            paymentStatus: 'Unpaid',
            resavedUntil: null,
            travelDate: status.travelDate,
            seat: status.seat,
            bus: status.bus,
            route: status.route,
            paymentMethod: status.paymentMethod,
            amounts: status.amounts,
            ticketReady: false,
            booking: status.booking,
          );
        }
        return status;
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
    final status = _controller.status;
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => TicketPage(
          bookingId: widget.bookingId,
          preview: status?.booking ?? widget.preview,
          justBooked: true,
        ),
      ),
      (route) => route.isFirst,
    );
  }

  Future<void> _cancelBooking() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.cancelBooking),
        content: const Text(
          'Cancel this unpaid booking? The seats will be released.',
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
    try {
      _controller.stop();
      await context.read<ClientApi>().cancelBooking(widget.bookingId);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Booking cancelled')),
        );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _actionError = formatUiError(e));
      _controller.resume();
    } catch (e) {
      if (!mounted) return;
      setState(() => _actionError = formatUiError(e));
      _controller.resume();
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  String _methodLabel(String m) {
    switch (m.toLowerCase()) {
      case 'clickpesa':
        return 'ClickPesa';
      case 'mixx':
        return 'Mixx by Yas';
      case 'dpo':
        return 'DPO';
      case 'airtel':
        return 'Airtel Money';
      case 'wallet':
        return 'Wallet';
      case 'cash':
        return 'Cash';
      default:
        return m;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = _controller.status;
    final failed = _controller.isFailed;
    final timedOut = _controller.timedOut;
    final bookingCode = status?.bookingCode.isNotEmpty == true
        ? status!.bookingCode
        : widget.bookingCode;
    final amount = status?.amounts.paidTotal ?? widget.preview?.amounts.paidTotal;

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
                                : 'Processing ${_methodLabel(widget.method)} payment',
                        style: theme.textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        failed
                            ? (status?.paymentStatus ??
                                'The payment was declined or cancelled.')
                            : timedOut
                                ? 'We have not received confirmation yet. If you have paid, check again below.'
                                : 'This screen updates automatically once payment is confirmed.',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: AppColors.muted),
                        textAlign: TextAlign.center,
                      ),
                      if (bookingCode.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          bookingCode,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                      if (amount != null && amount > 0) ...[
                        const SizedBox(height: 4),
                        Text(
                          AppFormat.tzs(amount),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                      if ((widget.paymentMessage ?? '').isNotEmpty) ...[
                        const SizedBox(height: 12),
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
                onPressed: _cancelling ? null : _cancelBooking,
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
              if (_controller.attempts > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Checked ${_controller.attempts} time(s)'
                    '${_controller.polling ? ' · auto-refreshing' : ''}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppColors.muted,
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
