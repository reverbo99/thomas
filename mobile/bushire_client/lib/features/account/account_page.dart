import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/session_controller.dart';
import '../../core/format.dart';
import '../../core/l10n.dart';
import '../../core/phone.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../core/wallet_controller.dart';
import '../../data/api/api_exception.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import '../mine/guest_lookup_page.dart';
import 'change_password_page.dart';
import 'login_page.dart';
import 'register_page.dart';

/// Account tab: guest prompts and customer profile, wallet, language, logout.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  int? _loadedUserId;
  bool _saving = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = context.read<SessionController>();
    final user = session.currentUser;
    if (session.isLoggedIn && user != null && _loadedUserId != user.id) {
      _loadedUserId = user.id;
      _name.text = user.name;
      _email.text = user.email;
      _phone.text = user.preferredPhone ?? '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<WalletController>().load(force: true);
      });
    }
    if (!session.isLoggedIn && _loadedUserId != null) {
      _loadedUserId = null;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _openLogin() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const LoginPage()),
    );
    if (ok == true && mounted) {
      await context.read<WalletController>().load(force: true);
      if (mounted) setState(() {});
    }
  }

  Future<void> _openRegister() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const RegisterPage()),
    );
    if (ok == true && mounted) {
      await context.read<WalletController>().load(force: true);
      if (mounted) setState(() {});
    }
  }

  Future<void> _saveProfile() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      await context.read<SessionController>().updateProfile(
            name: _name.text.trim(),
            email: _email.text.trim(),
            phone: PhoneUtils.normalize(_phone.text),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Profile updated')));
    } on ApiException catch (e) {
      if (!mounted) return;
      final fieldMsg = e.errors?.values
              .expand((l) => l)
              .where((m) => m.trim().isNotEmpty)
              .join('\n') ??
          '';
      setState(() => _error = fieldMsg.isNotEmpty ? fieldMsg : formatUiError(e));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = formatUiError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.logout),
        content: const Text(AppStrings.logoutConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(AppStrings.logout),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final wallet = context.read<WalletController>();
    await context.read<SessionController>().logout();
    wallet.clear();
    if (mounted) setState(() {});
  }

  Future<void> _openWebsite() async {
    final uri = Uri.tryParse('https://ticket.hisgc.net');
    if (uri != null) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
  }

  void _showAbout() {
    showAboutDialog(
      context: context,
      applicationName: AppStrings.appName,
      applicationLegalese: '© HISGC',
      children: const [
        SizedBox(height: 8),
        Text(
          'Bus tickets and special hire booking for Tanzania. '
          'Prices, seats and payment status are confirmed by the server.',
        ),
      ],
    );
  }

  Widget _languageCard(BuildContext context) {
    final locale = context.watch<LocaleController>();
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppStrings.languageLabel, style: theme.textTheme.titleSmall),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'en', label: Text(AppStrings.english)),
                ButtonSegment(value: 'sw', label: Text(AppStrings.swahili)),
              ],
              selected: {locale.code},
              onSelectionChanged: (s) {
                locale.setLocale(s.first);
                if (mounted) setState(() {});
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = context.watch<SessionController>();
    final wallet = context.watch<WalletController>();

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.accountTab)),
      body: AppGradientBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (!session.isLoggedIn) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.account_circle_outlined,
                          size: 54,
                          color: AppColors.brand,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          AppStrings.guestWelcome,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 16),
                        PrimaryButton(
                          label: AppStrings.loginCta,
                          onPressed: _openLogin,
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: _openRegister,
                          child: const Text(AppStrings.registerCta),
                        ),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const GuestLookupPage(),
                            ),
                          ),
                          icon: const Icon(Icons.search_rounded),
                          label: const Text(AppStrings.lookupTitle),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _languageCard(context),
              ] else ...[
                if (_error != null) ...[
                  ErrorBanner(
                    message: _error!,
                    onDismiss: () => setState(() => _error = null),
                  ),
                  const SizedBox(height: 10),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 24,
                                backgroundColor: AppColors.brand,
                                child: Text(
                                  (session.currentUser?.name.trim().isNotEmpty ??
                                          false)
                                      ? session.currentUser!.name.trim()[0]
                                          .toUpperCase()
                                      : 'U',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 20,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  AppStrings.profileTitle,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _name,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: AppStrings.nameLabel,
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty)
                                    ? AppStrings.nameRequired
                                    : null,
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: AppStrings.emailLabel,
                              prefixIcon: Icon(Icons.mail_outline),
                            ),
                            validator: (v) {
                              final s = (v ?? '').trim();
                              if (s.isEmpty) return AppStrings.emailRequired;
                              if (!PhoneUtils.looksLikeEmail(s)) {
                                return AppStrings.emailInvalid;
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _phone,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: AppStrings.phoneLabel,
                              prefixIcon: Icon(Icons.phone_outlined),
                            ),
                            validator: (v) {
                              final s = (v ?? '').trim();
                              if (s.isEmpty) return AppStrings.phoneRequired;
                              if (!PhoneUtils.looksLikePhone(s)) {
                                return 'Enter a valid phone number';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          PrimaryButton(
                            label: AppStrings.save,
                            isLoading: _saving,
                            onPressed: _saving ? null : _saveProfile,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.lock_reset_rounded,
                      color: AppColors.brand,
                    ),
                    title: const Text(AppStrings.changePassword),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ChangePasswordPage(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  color: AppColors.brandSoft,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.wallet_rounded,
                              color: AppColors.brand,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              AppStrings.walletTitle,
                              style: theme.textTheme.titleSmall,
                            ),
                            const Spacer(),
                            if (wallet.loading)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            else
                              Text(
                                AppFormat.tzs(wallet.balance),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.brand,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${AppStrings.walletBalance}: '
                          '${AppFormat.tzs(wallet.balance)}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppStrings.walletNote,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _languageCard(context),
              ],
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.public_rounded),
                      title: const Text('HISGC website'),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                      onTap: _openWebsite,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.info_outline),
                      title: const Text(AppStrings.aboutLabel),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _showAbout,
                    ),
                  ],
                ),
              ),
              if (session.isLoggedIn) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _logout,
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text(AppStrings.logout),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Center(
                child: Text(
                  context.tr('Prices confirmed by server', 'Bei zilizothibitishwa na server'),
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
