import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/auth/session_controller.dart';
import '../../core/strings.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';

/// Email lookup: 6-digit OTP verification. Pops with a [LookupResult] on
/// success (lookup token already stored in session).
class OtpPage extends StatefulWidget {
  const OtpPage({super.key, required this.email});

  final String email;

  @override
  State<OtpPage> createState() => _OtpPageState();
}

class _OtpPageState extends State<OtpPage> {
  final _code = TextEditingController();
  bool _verifying = false;
  bool _resending = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    FocusScope.of(context).unfocus();
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit code');
      return;
    }
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      final api = context.read<ClientApi>();
      final session = context.read<SessionController>();
      final result = await api.lookupVerify(email: widget.email, code: code);
      await session.acceptLookupResult(result);
      if (!mounted) return;
      Navigator.of(context).pop<LookupResult>(result);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = formatUiError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = formatUiError(e);
      });
    }
  }

  Future<void> _resend() async {
    if (_resending) return;
    setState(() {
      _resending = true;
      _error = null;
    });
    try {
      await context.read<ClientApi>().lookupResend(widget.email);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('A new code was sent to ${widget.email}'),
          ),
        );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = formatUiError(e));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = formatUiError(e));
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.otpTitle)),
      body: AppGradientBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              const Icon(
                Icons.mark_email_read_outlined,
                size: 56,
                color: Color(0xFF0F766E),
              ),
              const SizedBox(height: 14),
              Text(
                '${AppStrings.otpHint}\n${widget.email}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 20),
              if (_error != null) ...[
                ErrorBanner(
                  message: _error!,
                  onDismiss: () => setState(() => _error = null),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 6,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 8,
                ),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  counterText: '',
                  hintText: '••••••',
                ),
                onSubmitted: (_) => _verify(),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: AppStrings.verifyLabel,
                isLoading: _verifying,
                onPressed: _verifying ? null : _verify,
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _resending ? null : _resend,
                child: Text(
                  _resending ? 'Sending…' : AppStrings.resendCode,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
