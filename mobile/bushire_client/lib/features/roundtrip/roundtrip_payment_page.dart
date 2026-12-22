import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/session_controller.dart';
import '../../core/format.dart';
import '../../core/payment_methods.dart';
import '../../core/phone.dart';
import '../../core/settings_controller.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../core/wallet_controller.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../data/models/client_settings.dart';
import '../../data/models/trip_result.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/test_mode_notice.dart';
import '../account/login_page.dart';
import '../booking/booking_flow_controller.dart';
import 'roundtrip_ticket_page.dart';
import 'roundtrip_waiting_page.dart';

/// Payment method picker for the combined round-trip booking.
class RoundTripPaymentPage extends StatefulWidget {
  const RoundTripPaymentPage({
    super.key,
    required this.outboundFlow,
    required this.returnFlow,
    required this.outboundTrip,
    required this.returnTrip,
    required this.quote,
  });

  final BookingFlowController outboundFlow;
  final BookingFlowController returnFlow;
  final TripResult outboundTrip;
  final TripResult returnTrip;
  final RoundTripQuote quote;

  @override
  State<RoundTripPaymentPage> createState() => _RoundTripPaymentPageState();
}

class _RoundTripPaymentPageState extends State<RoundTripPaymentPage> {
  final _phone = TextEditingController();
  String? _method;
  bool _submitting = false;
  bool _initialised = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Pick up an admin test-mode toggle without restarting the app.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<SettingsController>().load(force: true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    final session = context.read<SessionController>();
    final contact = widget.outboundFlow.contactNumber.isNotEmpty
        ? widget.outboundFlow.contactNumber
        : (widget.returnFlow.contactNumber.isNotEmpty
            ? widget.returnFlow.contactNumber
            : (session.currentUser?.preferredPhone ?? ''));
    _phone.text = contact;
    final methods = _methodsFor(
      context.read<SettingsController>().settings,
      session.isLoggedIn,
      context.read<WalletController>().balance,
    );
    if (methods.isNotEmpty) _method = methods.first;
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  List<String> _methodsFor(
    ClientSettings settings,
    bool isCustomer,
    num walletBalance,
  ) =>
      PaymentMethods.available(
        settings,
        isCustomer: isCustomer,
        walletBalance: walletBalance,
      );

  bool _needsPhone(String method) => PaymentMethods.needsPhone(method);

  String _methodLabel(String method, {num walletBalance = 0}) =>
      PaymentMethods.label(method, walletBalance: walletBalance);

  Future<void> _openLogin() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const LoginPage()),
    );
    if (ok == true && mounted) {
      await context.read<WalletController>().load(force: true);
      setState(() {});
    }
  }

  Future<void> _pay() async {
    final method = _method;
    if (method == null) {
      setState(() => _error = 'Select a payment method');
      return;
    }
    if (_submitting) return;

    final contactNumber = widget.outboundFlow.contactNumber.isNotEmpty
        ? widget.outboundFlow.contactNumber
        : widget.returnFlow.contactNumber;
    if (!PhoneUtils.looksLikePhone(contactNumber)) {
      setState(() => _error = 'Contact number is missing. Go back and review the leg details.');
      return;
    }
    String? paymentContact;
    if (_needsPhone(method)) {
      if (!PhoneUtils.looksLikePhone(_phone.text)) {
        setState(() => _error = 'Enter a valid mobile money phone number');
        return;
      }
      paymentContact = PhoneUtils.normalize(_phone.text);
    }
    final email = widget.outboundFlow.contactEmail.isNotEmpty
        ? widget.outboundFlow.contactEmail
        : widget.returnFlow.contactEmail;

    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final settings = context.read<SettingsController>().settings;
      final isCustomer = context.read<SessionController>().isLoggedIn;
      final wireMethod = PaymentMethods.wireMethod(
        settings,
        method,
        isCustomer: isCustomer,
      );
      final body = <String, dynamic>{
        'round_trip_token': widget.quote.roundTripToken,
        'contactNumber': contactNumber,
        if (email.isNotEmpty) 'contactEmail': email,
        'payment_method': wireMethod,
        if (paymentContact != null) 'payment_contact': paymentContact,
        if (method == 'resave') 'resave_ticket': 1,
      };
      final result =
          await context.read<ClientApi>().roundTripBookings(body);
      if (!mounted) return;

      final paid = result.payment.isPaid ||
          PaymentStatus.isPaidLike(result.paymentStatus);
      final saved = result.paymentStatus.toLowerCase() == 'resaved' ||
          method == 'resave';

      if (paid || saved) {
        await Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute<void>(
            builder: (_) => RoundTripTicketPage(
              booking1Id: result.booking1Id,
              booking2Id: result.booking2Id,
              previews: result.legs,
            ),
          ),
          (route) => route.isFirst,
        );
        return;
      }

      if (result.payment.isRedirect &&
          (result.payment.redirectUrl ?? '').isNotEmpty) {
        final uri = Uri.tryParse(result.payment.redirectUrl!);
        if (uri != null) {
          try {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          } catch (_) {}
        }
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RoundTripWaitingPage(
            booking1Id: result.booking1Id,
            booking2Id: result.booking2Id,
            method: method,
            previews: result.legs,
            paymentMessage: result.payment.message,
            instructions: result.payment.instructions,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (method == PaymentMethods.testMode && e.statusCode == 422) {
        await context.read<SettingsController>().load(force: true);
        if (!mounted) return;
      }
      final fieldMsg = e.errors?.values
              .expand((l) => l)
              .where((m) => m.trim().isNotEmpty)
              .join('\n') ??
          '';
      setState(() {
        _error = fieldMsg.isNotEmpty ? fieldMsg : formatUiError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = formatUiError(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = context.watch<SessionController>();
    final settings = context.watch<SettingsController>().settings;
    final wallet = context.watch<WalletController>();
    final methods = _methodsFor(settings, session.isLoggedIn, wallet.balance);
    if (_method == null || !methods.contains(_method)) {
      _method = methods.isNotEmpty ? methods.first : null;
    }
    final selected = _method;

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.paymentMethod)),
      body: AppGradientBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    AppStrings.payableTotal,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    AppFormat.tzs(widget.quote.totalPayable),
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${widget.outboundTrip.from} ⇄ ${widget.outboundTrip.to} · '
                                    '2 legs',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.repeat_rounded,
                              color: AppColors.brand,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (settings.testMode) ...[
                      const SizedBox(height: 12),
                      const TestModeNotice(),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      ErrorBanner(
                        message: _error!,
                        onDismiss: () => setState(() => _error = null),
                      ),
                    ],
                    if (!session.isLoggedIn && !settings.testMode) ...[
                      const SizedBox(height: 12),
                      Card(
                        color: AppColors.brandSoft,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              const Icon(Icons.info_outline, color: AppColors.brand),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Sign in to use wallet, cash payment or pay later.',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                              TextButton(
                                onPressed: _openLogin,
                                child: const Text('Login'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text(
                      AppStrings.paymentMethod,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (methods.isEmpty)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'No payment methods are available right now.',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      )
                    else
                      for (final m in methods)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: RadioListTile<String>(
                            value: m,
                            groupValue: selected,
                            onChanged: _submitting
                                ? null
                                : (v) => setState(() => _method = v),
                            title: Text(
                              _methodLabel(
                                m,
                                walletBalance: wallet.balance,
                              ),
                            ),
                            subtitle: m == 'resave'
                                ? const Text(AppStrings.resaveHint)
                                : m == PaymentMethods.testMode
                                    ? const Text(
                                        'No real money will be charged',
                                      )
                                    : null,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(
                                color: selected == m
                                    ? AppColors.brand
                                    : theme.colorScheme.outlineVariant,
                              ),
                            ),
                            tileColor: theme.colorScheme.surface,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                            ),
                          ),
                        ),
                    if (selected != null && _needsPhone(selected)) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Payment phone number',
                          prefixIcon: Icon(Icons.phone_android_rounded),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  border: Border(
                    top: BorderSide(color: theme.colorScheme.outlineVariant),
                  ),
                ),
                child: PrimaryButton(
                  label: selected == PaymentMethods.testMode
                      ? 'Complete test payment'
                      : selected == 'resave'
                          ? AppStrings.resavePayLater
                          : selected == 'wallet'
                              ? AppStrings.payWithWallet
                              : AppStrings.payNow,
                  isLoading: _submitting,
                  onPressed: (_submitting || selected == null) ? null : _pay,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
