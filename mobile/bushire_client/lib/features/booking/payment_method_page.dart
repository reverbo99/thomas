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
import '../../data/models/booking.dart';
import '../../data/models/client_settings.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/test_mode_notice.dart';
import '../account/login_page.dart';
import '../mine/ticket_page.dart';
import 'booking_flow_controller.dart';
import 'payment_waiting_page.dart';

/// Payment method picker and booking creation.
class PaymentMethodPage extends StatefulWidget {
  const PaymentMethodPage({super.key, required this.flow});

  final BookingFlowController flow;

  @override
  State<PaymentMethodPage> createState() => _PaymentMethodPageState();
}

class _PaymentMethodPageState extends State<PaymentMethodPage> {
  final _phone = TextEditingController();
  String? _method;
  bool _submitting = false;
  bool _initialised = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Refresh settings so an admin test-mode toggle takes effect without
    // restarting the app.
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
    _phone.text = widget.flow.contactNumber.isNotEmpty
        ? widget.flow.contactNumber
        : (session.currentUser?.preferredPhone ?? '');
    final settings = context.read<SettingsController>().settings;
    final methods = _methodsFor(settings, session.isLoggedIn,
        context.read<WalletController>().balance);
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

  IconData _methodIcon(String method) {
    switch (method) {
      case PaymentMethods.testMode:
        return Icons.science_outlined;
      case 'clickpesa':
        return Icons.account_balance_wallet_outlined;
      case 'mixx':
        return Icons.phone_android_rounded;
      case 'dpo':
        return Icons.credit_card_rounded;
      case 'airtel':
        return Icons.sms_outlined;
      case 'wallet':
        return Icons.wallet_rounded;
      case 'cash':
        return Icons.payments_outlined;
      case 'resave':
        return Icons.schedule_rounded;
      default:
        return Icons.payment_rounded;
    }
  }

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
    String? contact;
    if (_needsPhone(method)) {
      if (!PhoneUtils.looksLikePhone(_phone.text)) {
        setState(() => _error = 'Enter a valid mobile money phone number');
        return;
      }
      contact = PhoneUtils.normalize(_phone.text);
    }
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
      final result = await widget.flow.createBooking(
        paymentMethod: wireMethod,
        paymentContact: contact,
        resaveTicket: method == 'resave',
      );
      if (!mounted) return;

      final paid = result.payment.isPaid ||
          PaymentStatus.isPaidLike(result.paymentStatus);
      final saved =
          result.paymentStatus.toLowerCase() == 'resaved' || method == 'resave';

      if (paid || saved) {
        await Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute<void>(
            builder: (_) => TicketPage(
              bookingId: result.bookingId,
              preview: result.booking,
              justBooked: true,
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
          } catch (_) {
            // Even if the browser could not be opened, continue polling.
          }
        }
      }

      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PaymentWaitingPage(
            bookingId: result.bookingId,
            bookingCode: result.bookingCode,
            method: method,
            preview: result.booking,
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
      if (e.statusCode == 401) {
        // Guest/draft session expired; nothing else to do here.
      }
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
    final quote = widget.flow.quote;
    final payable = quote?.breakdown.payableTotal ?? 0;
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
                                    AppFormat.tzs(payable),
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.verified_user_outlined,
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
                          child: _MethodTile(
                            icon: _methodIcon(m),
                            label: _methodLabel(
                              m,
                              walletBalance: wallet.balance,
                            ),
                            subtitle: m == 'resave'
                                ? AppStrings.resaveHint
                                : m == PaymentMethods.testMode
                                    ? 'No real money will be charged'
                                    : null,
                            selected: selected == m,
                            onTap: _submitting
                                ? null
                                : () => setState(() => _method = m),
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
                    if (selected == 'cash') ...[
                      const SizedBox(height: 10),
                      Text(
                        'Pay at the bus company office before departure. '
                        'Your booking is held until payment is confirmed.',
                        style: theme.textTheme.bodySmall,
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
                  onPressed:
                      (_submitting || selected == null) ? null : _pay,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? AppColors.brand : theme.colorScheme.outlineVariant,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: AppColors.brand),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? AppColors.brand : AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
