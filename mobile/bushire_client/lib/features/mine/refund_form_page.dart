import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/phone.dart';
import '../../core/strings.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';

/// Refund request form (`POST /api/client/bookings/{id}/refund-request`).
class RefundFormPage extends StatefulWidget {
  const RefundFormPage({super.key, required this.booking});

  final Booking booking;

  @override
  State<RefundFormPage> createState() => _RefundFormPageState();
}

class _RefundFormPageState extends State<RefundFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _fullname;
  late final TextEditingController _mobile;
  final _bank = TextEditingController();
  String _payoutMethod = 'mobile_money';
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fullname = TextEditingController(text: widget.booking.passengerName);
    _mobile = TextEditingController(text: widget.booking.contactPhone);
  }

  @override
  void dispose() {
    _fullname.dispose();
    _mobile.dispose();
    _bank.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final body = <String, dynamic>{
      'fullname': _fullname.text.trim(),
      'payout_method': _payoutMethod,
      if (_payoutMethod == 'mobile_money')
        'mobile_number': PhoneUtils.normalize(_mobile.text),
      if (_payoutMethod == 'bank') 'bank_number': _bank.text.trim(),
    };
    setState(() => _submitting = true);
    try {
      final result = await context
          .read<ClientApi>()
          .refundRequest(widget.booking.id, body);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Refund requested'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Status: ${result.status}'),
              if (result.amount > 0)
                Text('Amount: TZS ${result.amount.toStringAsFixed(0)}'),
              const SizedBox(height: 8),
              Text('Booking status: ${result.bookingPaymentStatus}'),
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
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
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
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.refundRequestTitle)),
      body: AppGradientBackground(
        child: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Refund policy',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Refund requests are accepted more than 6 hours before '
                          'departure, when the contact phone matches the booking '
                          'and there is no pending refund.\n\n'
                          '• 48 hours or more before departure: 100%\n'
                          '• 24 – 48 hours: 80%\n'
                          '• 6 – 24 hours: 50%\n'
                          '• Less than 6 hours: not allowed',
                          style: TextStyle(fontSize: 13, height: 1.35),
                        ),
                      ],
                    ),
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
                TextFormField(
                  controller: _fullname,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: AppStrings.nameLabel,
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? AppStrings.nameRequired
                      : null,
                ),
                const SizedBox(height: 18),
                Text(AppStrings.payoutMethod,
                    style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'mobile_money',
                      label: Text(AppStrings.mobileMoney),
                      icon: Icon(Icons.phone_android_rounded),
                    ),
                    ButtonSegment(
                      value: 'bank',
                      label: Text(AppStrings.bank),
                      icon: Icon(Icons.account_balance_outlined),
                    ),
                  ],
                  selected: {_payoutMethod},
                  onSelectionChanged: (s) =>
                      setState(() => _payoutMethod = s.first),
                ),
                const SizedBox(height: 14),
                if (_payoutMethod == 'mobile_money')
                  TextFormField(
                    controller: _mobile,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: AppStrings.mobileNumber,
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                    validator: (v) {
                      if (!PhoneUtils.looksLikePhone(v ?? '')) {
                        return 'Enter a valid mobile number';
                      }
                      return null;
                    },
                  )
                else
                  TextFormField(
                    controller: _bank,
                    decoration: const InputDecoration(
                      labelText: AppStrings.bankNumber,
                      prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter your bank account number'
                        : null,
                  ),
                const SizedBox(height: 18),
                PrimaryButton(
                  label: AppStrings.submitRefund,
                  isLoading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
