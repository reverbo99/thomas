import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/session_controller.dart';
import '../../core/format.dart';
import '../../core/payment_methods.dart';
import '../../core/phone.dart';
import '../../core/printing/ticket_print_data.dart';
import '../../core/settings_controller.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../core/wallet_controller.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/test_mode_notice.dart';
import '../../widgets/ticket_qr.dart';
import '../booking/payment_waiting_page.dart';
import 'print_ticket_sheet.dart';
import 'rebook_page.dart';
import 'refund_form_page.dart';
import 'transfer_page.dart';

/// Ticket detail with post-booking actions driven by `booking.can`.
class TicketPage extends StatefulWidget {
  const TicketPage({
    super.key,
    required this.bookingId,
    this.preview,
    this.justBooked = false,
  });

  final int bookingId;
  final Booking? preview;
  final bool justBooked;

  @override
  State<TicketPage> createState() => _TicketPageState();
}

class _TicketPageState extends State<TicketPage> {
  Booking? _booking;
  bool _loading = false;
  bool _downloading = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _booking = widget.preview;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(silent: widget.preview != null));
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final b = await context.read<ClientApi>().booking(widget.bookingId);
      if (!mounted) return;
      setState(() {
        _booking = b;
        _error = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      final session = context.read<SessionController>();
      if (e.statusCode == 401 || e.statusCode == 403 || e.statusCode == 404) {
        if (!session.isLoggedIn) {
          await session.clearLookupToken();
        }
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = formatUiError(e);
        });
        if (widget.preview == null) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(formatUiError(e))),
            );
          Navigator.of(context).maybePop();
        }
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

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _syncWallet() async {
    if (!mounted) return;
    final session = context.read<SessionController>();
    if (session.isLoggedIn) {
      try {
        await context.read<WalletController>().load(force: true);
      } catch (_) {}
    }
  }

  Future<void> _downloadPdf(Booking b) async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final bytes = await context.read<ClientApi>().ticketPdf(b.id);
      final dir = await getTemporaryDirectory();
      final safeCode = (b.bookingCode.isEmpty ? '${b.id}' : b.bookingCode)
          .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final file = File('${dir.path}/ticket_$safeCode.pdf');
      await file.writeAsBytes(bytes, flush: true);
      await OpenFilex.open(file.path);
    } catch (e) {
      _toast('Could not download ticket: ${formatUiError(e)}');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _printTicket(Booking b) async {
    final api = context.read<ClientApi>();
    final code = b.bookingCode.isEmpty ? '#${b.id}' : b.bookingCode;
    final message = await showTicketPrintSheet(
      context,
      data: TicketPrintData.fromBooking(b),
      loadPdf: () => api.ticketPdf(b.id),
      jobName: 'HISGC ticket ${b.bookingCode.isEmpty ? b.id : b.bookingCode}',
    );
    if (message != null) _toast('$message · $code');
  }

  String _cancelPolicyText() {
    return 'Cancellation refund tiers (based on time before departure):\n'
        '• More than 72 hours: 100% refund\n'
        '• 48 – 72 hours: 80% refund\n'
        '• 24 – 48 hours: 50% refund\n'
        '• Less than 24 hours: cancellation not allowed';
  }

  Future<void> _cancelBooking(Booking b) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.cancelTicket),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Booking ${b.bookingCode.isEmpty ? '#${b.id}' : b.bookingCode}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Text(_cancelPolicyText()),
              const SizedBox(height: 10),
              const Text(
                'The final refund amount is calculated by the server once you confirm.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Confirm cancellation'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final result =
          await context.read<ClientApi>().cancelBooking(b.id);
      await _syncWallet();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Booking cancelled'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Refund amount: ${AppFormat.tzs(result.refundAmount)}'),
              if (result.refundPercent > 0)
                Text('Refund percentage: ${result.refundPercent}%'),
              if (result.refundedTo.isNotEmpty)
                Text('Refunded to: ${result.refundedTo}'),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      await _load(silent: true);
    } on ApiException catch (e) {
      _toast(formatUiError(e));
    } catch (e) {
      _toast(formatUiError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelResaved(Booking b) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.cancelResaved),
        content: const Text(
          'Cancel this reserved ticket? The held seats will be released.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Cancel reservation'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<ClientApi>().cancelResaved(b.id);
      _toast('Reserved ticket cancelled');
      await _load(silent: true);
    } on ApiException catch (e) {
      _toast(formatUiError(e));
    } catch (e) {
      _toast(formatUiError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _payResaved(Booking b) async {
    // Refresh settings so a test-mode toggle made in admin applies here too.
    await context.read<SettingsController>().load(force: true);
    if (!mounted) return;
    final settings = context.read<SettingsController>().settings;
    final session = context.read<SessionController>();
    final isCustomer = session.isLoggedIn &&
        (session.currentUser?.isCustomer ?? false);
    final walletBalance = context.read<WalletController>().balance;
    final methods = PaymentMethods.available(
      settings,
      isCustomer: isCustomer,
      walletBalance: walletBalance,
    )
        .where((m) =>
            m == PaymentMethods.testMode ||
            PaymentMethods.isGateway(m) ||
            (m == 'wallet' && isCustomer && walletBalance > 0))
        .toList();
    if (methods.isEmpty) {
      _toast('No payment methods available');
      return;
    }
    final phoneCtrl =
        TextEditingController(text: b.contactPhone);
    String selected = methods.first;
    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final needsPhone = PaymentMethods.needsPhone(selected);
          return Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              16,
              18,
              MediaQuery.of(ctx).viewInsets.bottom + 18,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  AppStrings.payResaved,
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                if (settings.testMode) ...[
                  const TestModeNotice(),
                  const SizedBox(height: 10),
                ],
                for (final m in methods)
                  RadioListTile<String>(
                    value: m,
                    groupValue: selected,
                    onChanged: (v) => setSheet(() => selected = v ?? m),
                    title: Text(_methodLabel(m)),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                if (needsPhone) ...[
                  const SizedBox(height: 6),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Payment phone number',
                      prefixIcon: Icon(Icons.phone_android_rounded),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () {
                    final needs = PaymentMethods.needsPhone(selected);
                    final contact =
                        needs ? PhoneUtils.normalize(phoneCtrl.text) : '';
                    if (needs && !PhoneUtils.looksLikePhone(phoneCtrl.text)) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text('Enter a valid payment phone number'),
                        ),
                      );
                      return;
                    }
                    Navigator.of(ctx).pop({
                      'method': selected,
                      if (contact.isNotEmpty) 'contact': contact,
                    });
                  },
                  child: Text(
                    selected == PaymentMethods.testMode
                        ? 'Complete test payment'
                        : AppStrings.payNow,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    phoneCtrl.dispose();
    if (result == null || !mounted) return;

    final method = result['method']!;
    final contact = result['contact'];
    final wireMethod = PaymentMethods.wireMethod(
      settings,
      method,
      isCustomer: isCustomer,
    );
    setState(() => _busy = true);
    try {
      final payment = await context.read<ClientApi>().payResaved(
        b.id,
        {
          'payment_method': wireMethod,
          if (contact != null && contact.isNotEmpty)
            'payment_contact': contact,
        },
      );
      if (!mounted) return;
      if (payment.isPaid) {
        await _syncWallet();
        _toast(AppStrings.paymentReceived);
        await _load(silent: true);
        return;
      }
      if (payment.isRedirect && (payment.redirectUrl ?? '').isNotEmpty) {
        final uri = Uri.tryParse(payment.redirectUrl!);
        if (uri != null) {
          try {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          } catch (_) {}
        }
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PaymentWaitingPage(
            bookingId: b.id,
            bookingCode: b.bookingCode,
            method: method,
            preview: b,
            paymentMessage: payment.message,
            instructions: payment.instructions,
            treatResavedAsPending: true,
          ),
        ),
      );
      if (mounted) await _load(silent: true);
    } on ApiException catch (e) {
      _toast(formatUiError(e));
    } catch (e) {
      _toast(formatUiError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _methodLabel(String m) => PaymentMethods.label(m);

  Future<void> _openRefund(Booking b) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RefundFormPage(booking: b),
      ),
    );
    if (ok == true && mounted) {
      _toast(AppStrings.refundSuccess);
      await _load(silent: true);
    }
  }

  Future<void> _openRebook(Booking b) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RebookPage(booking: b),
      ),
    );
    if (ok == true && mounted) {
      _toast('Ticket rebooked');
      await _load(silent: true);
    }
  }

  Future<void> _openTransfer(Booking b) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => TransferPage(booking: b),
      ),
    );
    if (ok == true && mounted) {
      _toast(AppStrings.transferSuccess);
      await _load(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = _booking;
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.ticketTitle),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : () => _load(silent: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: AppGradientBackground(
        child: SafeArea(
          child: b == null
              ? (_loading
                  ? const Center(child: CircularProgressIndicator())
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.confirmation_number_outlined,
                              size: 48,
                              color: AppColors.muted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _error ?? 'Ticket not found',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: () => _load(),
                              child: const Text(AppStrings.retry),
                            ),
                          ],
                        ),
                      ),
                    ))
              : RefreshIndicator(
                  onRefresh: () => _load(silent: true),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      if (_error != null) ...[
                        ErrorBanner(message: _error!),
                        const SizedBox(height: 10),
                      ],
                      _TicketHeader(booking: b, justBooked: widget.justBooked),
                      const SizedBox(height: 12),
                      _TicketBody(booking: b),
                      if (b.isResaved) ...[
                        const SizedBox(height: 12),
                        _ResavedBanner(booking: b),
                      ],
                      const SizedBox(height: 14),
                      if (b.isPaid || b.isResaved) ...[
                        PrimaryButton(
                          label: AppStrings.printTicket,
                          icon: Icons.print_rounded,
                          onPressed: () => _printTicket(b),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _downloading ? null : () => _downloadPdf(b),
                          icon: _downloading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2.2),
                                )
                              : const Icon(Icons.download_rounded),
                          label: const Text(AppStrings.downloadPdf),
                        ),
                      ] else ...[
                        PrimaryButton(
                          label: AppStrings.downloadPdf,
                          icon: Icons.download_rounded,
                          isLoading: _downloading,
                          onPressed: _downloading ? null : () => _downloadPdf(b),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () => _printTicket(b),
                          icon: const Icon(Icons.print_rounded),
                          label: const Text(AppStrings.printTicket),
                        ),
                      ],
                      const SizedBox(height: 12),
                      _ActionsSection(
                        booking: b,
                        busy: _busy,
                        onPayResaved: () => _payResaved(b),
                        onCancel: () => _cancelBooking(b),
                        onRefund: () => _openRefund(b),
                        onRebook: () => _openRebook(b),
                        onTransfer: () => _openTransfer(b),
                        onCancelResaved: () => _cancelResaved(b),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _TicketHeader extends StatelessWidget {
  const _TicketHeader({required this.booking, required this.justBooked});

  final Booking booking;
  final bool justBooked;

  @override
  Widget build(BuildContext context) {
    final paid = booking.isPaid;
    final resaved = booking.isResaved;
    final bg = paid
        ? AppColors.accentDark
        : resaved
            ? AppColors.warningInk
            : AppColors.inkSoft;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [bg, Color.lerp(bg, Colors.black, 0.22)!],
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
                    : resaved
                        ? Icons.schedule_rounded
                        : Icons.confirmation_number_rounded,
                color: Colors.white,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  paid
                      ? (justBooked ? AppStrings.ticketReady : AppStrings.ticketTitle)
                      : resaved
                          ? AppStrings.resavePayLater
                          : AppStrings.ticketTitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              StatusChip.paymentStatus(booking.paymentStatus),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            booking.bookingCode.isEmpty ? '#${booking.id}' : booking.bookingCode,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
            ),
          ),
          if (booking.bus.companyName.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              booking.bus.companyName,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            '${AppFormat.date(booking.travelDate)}'
            '${booking.scheduleStart.isNotEmpty ? ' · ${AppFormat.time(booking.scheduleStart)}' : ''}'
            '${booking.scheduleEnd.isNotEmpty ? ' → ${AppFormat.time(booking.scheduleEnd)}' : ''}',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _TicketBody extends StatelessWidget {
  const _TicketBody({required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final seats = booking.seats.isNotEmpty
        ? booking.seats
        : booking.seatCsv
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
    final a = booking.amounts;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStrings.boardingPoint,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        booking.pickupPoint.isEmpty
                            ? booking.route.from
                            : booking.pickupPoint,
                        style: theme.textTheme.titleMedium,
                      ),
                      if ((booking.boardingLocation ?? '').isNotEmpty)
                        Text(
                          booking.boardingLocation!,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.arrow_forward_rounded,
                      color: AppColors.brand),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        AppStrings.droppingPoint,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        booking.droppingPoint.isEmpty
                            ? booking.route.to
                            : booking.droppingPoint,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleMedium,
                      ),
                      if ((booking.alightingLocation ?? '').isNotEmpty)
                        Text(
                          booking.alightingLocation!,
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (booking.route.from.isNotEmpty && booking.route.to.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${booking.route.from} → ${booking.route.to}'
                '${booking.route.via.isNotEmpty ? ' · via ${booking.route.via.join(', ')}' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted),
              ),
            ],
            if (booking.bookingCode.isNotEmpty) ...[
              const SizedBox(height: 14),
              Center(
                child: Column(
                  children: [
                    TicketQr(
                      data: booking.bookingCode,
                      size: 124,
                      semanticsLabel:
                          'Ticket QR code for booking ${booking.bookingCode}',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Scan at boarding',
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 24),
            _InfoRow(
              label: AppStrings.seatLabel,
              value: seats.isEmpty ? '—' : seats.join(', '),
            ),
            _InfoRow(
              label: 'Passenger',
              value: booking.passengerName.isEmpty ? '—' : booking.passengerName,
            ),
            if (booking.contactPhone.isNotEmpty)
              _InfoRow(label: 'Contact', value: booking.contactPhone),
            if ((booking.contactEmail ?? '').isNotEmpty)
              _InfoRow(label: 'Email', value: booking.contactEmail!),
            if ((booking.bus.busNumber ?? '').isNotEmpty)
              _InfoRow(label: 'Bus number', value: booking.bus.busNumber!),
            if ((booking.paymentMethod ?? '').isNotEmpty)
              _InfoRow(
                label: 'Payment method',
                value: PaymentMethods.label(booking.paymentMethod!),
              ),
            if (booking.excessLuggage)
              const _InfoRow(label: 'Excess luggage', value: 'Yes'),
            const Divider(height: 24),
            Text('Payment', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            _AmountRow(label: AppStrings.fareLabel, amount: a.fare),
            if (a.serviceFee != 0)
              _AmountRow(label: AppStrings.serviceFeeLabel, amount: a.serviceFee),
            if (a.insurance != 0)
              _AmountRow(label: AppStrings.insuranceLabel, amount: a.insurance),
            if (a.luggage != 0)
              _AmountRow(label: AppStrings.luggageFeeLabel, amount: a.luggage),
            if (a.discount != 0)
              _AmountRow(
                label: AppStrings.discountLabel,
                amount: a.discount,
                negative: true,
              ),
            if (a.walletApplied != 0)
              _AmountRow(
                label: AppStrings.walletAppliedLabel,
                amount: a.walletApplied,
                negative: true,
              ),
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    booking.isPaid ? 'Amount paid' : 'Total',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  AppFormat.tzs(a.paidTotal),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.amount,
    this.negative = false,
  });

  final String label;
  final num amount;
  final bool negative;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text(
            negative ? '- ${AppFormat.tzs(amount)}' : AppFormat.tzs(amount),
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

class _ResavedBanner extends StatelessWidget {
  const _ResavedBanner({required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final raw = booking.resavedUntil;
    final pretty = raw == null || raw.isEmpty
        ? ''
        : raw.replaceFirst('T', ' ');
    final shown = pretty.length >= 16 ? pretty.substring(0, 16) : pretty;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.schedule_rounded, color: AppColors.warningInk),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              shown.isEmpty
                  ? AppStrings.resaveHint
                  : 'Seat held until $shown. Pay before then to confirm your ticket.',
              style: const TextStyle(
                color: AppColors.warningInk,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionsSection extends StatelessWidget {
  const _ActionsSection({
    required this.booking,
    required this.busy,
    required this.onPayResaved,
    required this.onCancel,
    required this.onRefund,
    required this.onRebook,
    required this.onTransfer,
    required this.onCancelResaved,
  });

  final Booking booking;
  final bool busy;
  final VoidCallback onPayResaved;
  final VoidCallback onCancel;
  final VoidCallback onRefund;
  final VoidCallback onRebook;
  final VoidCallback onTransfer;
  final VoidCallback onCancelResaved;

  @override
  Widget build(BuildContext context) {
    final can = booking.can;
    final buttons = <Widget>[];
    if (can.payResaved) {
      buttons.add(FilledButton.icon(
        onPressed: busy ? null : onPayResaved,
        icon: const Icon(Icons.payments_rounded),
        label: const Text(AppStrings.payResaved),
      ));
    }
    if (can.cancel) {
      buttons.add(OutlinedButton.icon(
        onPressed: busy ? null : onCancel,
        icon: const Icon(Icons.cancel_outlined),
        label: const Text(AppStrings.cancelTicket),
        style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
      ));
    }
    if (can.refund) {
      buttons.add(OutlinedButton.icon(
        onPressed: busy ? null : onRefund,
        icon: const Icon(Icons.currency_exchange_rounded),
        label: const Text(AppStrings.requestRefund),
      ));
    }
    if (can.rebook) {
      buttons.add(OutlinedButton.icon(
        onPressed: busy ? null : onRebook,
        icon: const Icon(Icons.replay_rounded),
        label: const Text(AppStrings.rebookTicket),
      ));
    }
    if (can.transfer) {
      buttons.add(OutlinedButton.icon(
        onPressed: busy ? null : onTransfer,
        icon: const Icon(Icons.swap_horiz_rounded),
        label: const Text(AppStrings.transferTicket),
      ));
    }
    if (can.cancelResaved) {
      buttons.add(OutlinedButton.icon(
        onPressed: busy ? null : onCancelResaved,
        icon: const Icon(Icons.close_rounded),
        label: const Text(AppStrings.cancelResaved),
        style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
      ));
    }
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < buttons.length; i++) ...[
          buttons[i],
          if (i < buttons.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }
}
