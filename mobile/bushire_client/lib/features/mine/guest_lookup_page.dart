import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/auth/session_controller.dart';
import '../../core/phone.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/client_api.dart';
import '../../data/models/booking.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import 'guest_trips_page.dart';
import 'otp_page.dart';

/// Guest ticket lookup by phone (immediate) or email (OTP).
class GuestLookupPage extends StatefulWidget {
  const GuestLookupPage({super.key});

  @override
  State<GuestLookupPage> createState() => _GuestLookupPageState();
}

class _GuestLookupPageState extends State<GuestLookupPage> {
  final _data = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    FocusScope.of(context).unfocus();
    final raw = _data.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = 'Enter your phone number or email');
      return;
    }
    final isEmail = PhoneUtils.looksLikeEmail(raw);
    if (!isEmail && !PhoneUtils.looksLikePhone(raw)) {
      setState(() => _error = 'Enter a valid phone number or email');
      return;
    }
    final value = isEmail ? raw : PhoneUtils.normalize(raw);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = context.read<ClientApi>();
      final session = context.read<SessionController>();
      final result = await api.lookupRequest(value);
      if (!mounted) return;
      if (result.verificationRequired) {
        setState(() => _loading = false);
        final verified = await Navigator.of(context).push<LookupResult>(
          MaterialPageRoute<LookupResult>(
            builder: (_) => OtpPage(email: value),
          ),
        );
        if (verified != null && mounted) {
          await _openResults(verified.bookings);
        }
        return;
      }
      await session.acceptLookupResult(result);
      if (!mounted) return;
      setState(() => _loading = false);
      await _openResults(result.bookings);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.statusCode == 404
            ? AppStrings.noBookingsFound
            : formatUiError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = formatUiError(e);
      });
    }
  }

  Future<void> _openResults(List<Booking> bookings) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GuestTripsPage(initialBookings: bookings),
      ),
    );
  }

  Future<void> _openSavedLookup() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const GuestTripsPage(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = context.watch<SessionController>();

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.lookupTitle)),
      body: AppGradientBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Icon(
                  Icons.confirmation_number_outlined,
                  size: 34,
                  color: AppColors.brand,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                AppStrings.lookupTitle,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                AppStrings.lookupHint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.muted,
                ),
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
                controller: _data,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: 'Phone number or email',
                  prefixIcon: Icon(Icons.person_search_outlined),
                ),
                onSubmitted: (_) => _lookup(),
              ),
              const SizedBox(height: 16),
              PrimaryButton(
                label: AppStrings.lookupButton,
                isLoading: _loading,
                onPressed: _loading ? null : _lookup,
              ),
              if (session.hasValidLookupToken) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _openSavedLookup,
                  icon: const Icon(Icons.history_rounded),
                  label: const Text('View tickets from last lookup'),
                ),
              ],
              const SizedBox(height: 24),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.lock_outline, color: AppColors.muted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Phone lookups show tickets instantly. Email lookups '
                          'require a 6-digit verification code.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.muted,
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
