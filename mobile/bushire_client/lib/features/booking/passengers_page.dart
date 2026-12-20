import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/auth/session_controller.dart';
import '../../core/format.dart';
import '../../core/phone.dart';
import '../../core/settings_controller.dart';
import '../../core/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../core/wallet_controller.dart';
import '../../data/api/api_exception.dart';
import '../../data/models/client_settings.dart';
import '../../data/models/passenger.dart';
import '../../widgets/app_gradient_background.dart';
import '../../widgets/error_banner.dart';
import '../../widgets/primary_button.dart';
import 'booking_flow_controller.dart';
import 'quote_review_page.dart';

class _PassengerForm {
  _PassengerForm({
    required this.seat,
    String name = '',
    String phone = '',
    this.ageGroup = 'adult',
  })  : name = TextEditingController(text: name),
        phone = TextEditingController(text: phone);

  final String seat;
  final TextEditingController name;
  final TextEditingController phone;
  String ageGroup;

  void dispose() {
    name.dispose();
    phone.dispose();
  }
}

/// Passenger details, contact info and optional extras (insurance, excess
/// luggage, coupon, wallet).
class PassengersPage extends StatefulWidget {
  const PassengersPage({
    super.key,
    required this.flow,
    this.roundTripLeg = false,
  });

  final BookingFlowController flow;
  final bool roundTripLeg;

  @override
  State<PassengersPage> createState() => _PassengersPageState();
}

class _PassengersPageState extends State<PassengersPage> {
  final _formKey = GlobalKey<FormState>();
  final List<_PassengerForm> _passengers = [];

  final _contactNumber = TextEditingController();
  final _contactEmail = TextEditingController();
  final _couponCode = TextEditingController();
  final _weight = TextEditingController();
  final _luggageDescription = TextEditingController();

  bool _insurance = false;
  String? _insuranceDate;
  bool _excessLuggage = false;
  bool _applyWallet = false;
  bool _submitting = false;
  String? _error;
  bool _initialised = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    _initFromFlow();
  }

  void _initFromFlow() {
    final flow = widget.flow;
    final session = context.read<SessionController>();
    final user = session.currentUser;
    final seats = flow.selectedSeats;
    final existing = flow.passengers;

    for (var i = 0; i < seats.length; i++) {
      final prior = i < existing.length ? existing[i] : null;
      final fallbackName = (i == 0 && existing.isEmpty)
          ? (user?.name ?? '')
          : '';
      final fallbackPhone = (i == 0 && existing.isEmpty)
          ? (user?.preferredPhone ?? '')
          : '';
      _passengers.add(_PassengerForm(
        seat: seats[i],
        name: prior?.name ?? fallbackName,
        phone: prior?.phone ?? fallbackPhone,
        ageGroup: prior?.ageGroup ?? 'adult',
      ));
    }

    _contactNumber.text = flow.contactNumber.isNotEmpty
        ? flow.contactNumber
        : (user?.preferredPhone ?? '');
    _contactEmail.text = flow.contactEmail.isNotEmpty
        ? flow.contactEmail
        : (user?.email ?? '');
    _couponCode.text = flow.couponCode;
    _weight.text = flow.estimatedWeight;
    _luggageDescription.text = flow.luggageDescription;
    _excessLuggage = flow.excessLuggage;
    _insurance = flow.insurance;
    _insuranceDate = flow.insuranceDate ?? flow.context?.travelDate;
    _applyWallet = flow.applyWallet;
  }

  @override
  void dispose() {
    for (final p in _passengers) {
      p.dispose();
    }
    _contactNumber.dispose();
    _contactEmail.dispose();
    _couponCode.dispose();
    _weight.dispose();
    _luggageDescription.dispose();
    super.dispose();
  }

  String get _today {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  num get _routeDistance =>
      widget.flow.context?.routeDistance ??
      widget.flow.tripDetail?.routeDistance ??
      0;

  String get _travelDate =>
      widget.flow.context?.travelDate ??
      widget.flow.query?.departureDate ??
      '';

  bool _insuranceEligible(ClientSettings settings) {
    if (_routeDistance <= settings.insuranceEligibleAboveKm) return false;
    if (settings.insuranceNotToday && _travelDate == _today) return false;
    return true;
  }

  Future<void> _pickInsuranceDate() async {
    final today = DateTime.now();
    final first = DateTime(today.year, today.month, today.day)
        .add(const Duration(days: 1));
    final travel = DateTime.tryParse(_travelDate);
    final last = travel != null && travel.isAfter(first)
        ? travel
        : first.add(const Duration(days: 30));
    final initial = DateTime.tryParse(_insuranceDate ?? '') ?? first;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first)
          ? first
          : (initial.isAfter(last) ? last : initial),
      firstDate: first,
      lastDate: last,
    );
    if (picked != null) {
      setState(() {
        _insuranceDate = '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}-'
            '${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _getTotal() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);

    if (_formKey.currentState != null && !_formKey.currentState!.validate()) {
      setState(() => _error = 'Check the highlighted fields');
      return;
    }
    if (!PhoneUtils.looksLikePhone(_contactNumber.text)) {
      setState(() => _error = 'Enter a valid contact phone number');
      return;
    }
    final email = _contactEmail.text.trim();
    if (email.isNotEmpty && !PhoneUtils.looksLikeEmail(email)) {
      setState(() => _error = 'Enter a valid contact email');
      return;
    }
    if (_insurance && (_insuranceDate == null || _insuranceDate!.isEmpty)) {
      setState(() => _error = 'Select an insurance date');
      return;
    }
    if (_excessLuggage) {
      final w = num.tryParse(_weight.text.trim());
      if (w == null || w <= 0) {
        setState(() => _error = 'Enter a valid estimated luggage weight');
        return;
      }
    }

    final passengers = <Passenger>[];
    for (final p in _passengers) {
      final rawPhone = p.phone.text.trim();
      passengers.add(Passenger(
        seat: p.seat,
        name: p.name.text.trim(),
        phone: rawPhone.isEmpty ? '' : PhoneUtils.normalize(rawPhone),
        ageGroup: p.ageGroup,
        infantChild: p.ageGroup == 'infant',
      ));
    }

    setState(() => _submitting = true);
    try {
      await widget.flow.requestQuote(
        passengers: passengers,
        contactNumber: PhoneUtils.normalize(_contactNumber.text),
        contactEmail: email,
        couponCode: _couponCode.text.trim(),
        insurance: _insurance,
        insuranceDate: _insurance ? _insuranceDate : null,
        excessLuggage: _excessLuggage,
        estimatedWeight: _excessLuggage ? _weight.text.trim() : '',
        luggageDescription:
            _excessLuggage ? _luggageDescription.text.trim() : '',
        applyWallet: _applyWallet,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => QuoteReviewPage(
            flow: widget.flow,
            roundTripLeg: widget.roundTripLeg,
          ),
        ),
      );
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
    final settings = context.watch<SettingsController>().settings;
    final session = context.watch<SessionController>();
    final wallet = context.watch<WalletController>();
    final eligible = _insuranceEligible(settings);
    final walletBalance = wallet.balance;
    final showWallet = session.isLoggedIn && walletBalance > 0;
    final weight = num.tryParse(_weight.text.trim());
    final luggageEstimate = (weight != null && weight > 0)
        ? weight * settings.excessLuggageFeePerKg
        : 0;

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.passengersTitleClient)),
      body: AppGradientBackground(
        child: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (_error != null) ...[
                  ErrorBanner(
                    message: _error!,
                    onDismiss: () => setState(() => _error = null),
                  ),
                  const SizedBox(height: 12),
                ],
                for (var i = 0; i < _passengers.length; i++) ...[
                  _passengerCard(context, i, _passengers[i]),
                  const SizedBox(height: 12),
                ],
                Text(AppStrings.contactNumber, style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _contactNumber,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: AppStrings.contactNumber,
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  validator: (v) {
                    if (v == null || !PhoneUtils.looksLikePhone(v)) {
                      return 'Enter a valid phone number';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _contactEmail,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: AppStrings.contactEmail,
                    prefixIcon: Icon(Icons.mail_outline),
                  ),
                  validator: (v) {
                    final s = (v ?? '').trim();
                    if (s.isNotEmpty && !PhoneUtils.looksLikeEmail(s)) {
                      return AppStrings.emailInvalid;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 20),
                Text('Extras', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _couponCode,
                                textCapitalization: TextCapitalization.characters,
                                decoration: const InputDecoration(
                                  labelText: AppStrings.couponCode,
                                  prefixIcon: Icon(Icons.local_offer_outlined),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 26),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _insurance && eligible,
                          onChanged: eligible
                              ? (v) => setState(() {
                                    _insurance = v;
                                    _insuranceDate ??= _travelDate;
                                  })
                              : null,
                          title: const Text(AppStrings.insurance),
                          subtitle: Text(
                            eligible
                                ? 'Cover for this trip (${_routeDistance.toStringAsFixed(0)} km).'
                                : '${AppStrings.insuranceHint} '
                                    '(${_routeDistance.toStringAsFixed(0)} km).',
                          ),
                        ),
                        if (eligible && _insurance)
                          InkWell(
                            onTap: _pickInsuranceDate,
                            borderRadius: BorderRadius.circular(12),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Insurance date',
                                prefixIcon: Icon(Icons.event_available_outlined),
                              ),
                              child: Text(_insuranceDate ?? '—'),
                            ),
                          ),
                        const Divider(height: 26),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _excessLuggage,
                          onChanged: (v) =>
                              setState(() => _excessLuggage = v),
                          title: const Text(AppStrings.excessLuggage),
                          subtitle: Text(
                            '${AppFormat.tzs(settings.excessLuggageFeePerKg)} per kg',
                          ),
                        ),
                        if (_excessLuggage) ...[
                          const SizedBox(height: 6),
                          TextField(
                            controller: _weight,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[\d.]'),
                              ),
                            ],
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: AppStrings.estimatedWeight,
                              prefixIcon: Icon(Icons.scale_outlined),
                            ),
                          ),
                          if (luggageEstimate > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                'Estimated luggage fee: '
                                '${AppFormat.tzs(luggageEstimate)} '
                                '(final amount shown in quote)',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _luggageDescription,
                            maxLength: 255,
                            decoration: const InputDecoration(
                              labelText: AppStrings.luggageDescription,
                              prefixIcon: Icon(Icons.luggage_outlined),
                            ),
                          ),
                        ],
                        if (showWallet) ...[
                          const Divider(height: 26),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _applyWallet,
                            onChanged: (v) =>
                                setState(() => _applyWallet = v),
                            title: const Text(AppStrings.applyWallet),
                            subtitle: Text(
                              '${AppStrings.walletBalance}: '
                              '${AppFormat.tzs(walletBalance)}',
                            ),
                          ),
                        ] else if (!session.isLoggedIn) ...[
                          const Divider(height: 26),
                          Text(
                            'Wallet is available for signed-in customers.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                PrimaryButton(
                  label: AppStrings.getTotal,
                  isLoading: _submitting,
                  onPressed: _submitting ? null : _getTotal,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _passengerCard(BuildContext context, int index, _PassengerForm p) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.brandSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${AppStrings.seatLabel} ${p.seat}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.brand,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Passenger ${index + 1}',
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: p.name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: AppStrings.passengerNameLabel,
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? AppStrings.nameRequired : null,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: p.phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: AppStrings.passengerPhoneLabel,
                prefixIcon: Icon(Icons.phone_outlined),
              ),
              validator: (v) {
                final s = (v ?? '').trim();
                if (p.ageGroup == 'infant' && s.isEmpty) return null;
                if (!PhoneUtils.looksLikePhone(s)) {
                  return 'Enter a valid phone number';
                }
                return null;
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: p.ageGroup,
              decoration: const InputDecoration(
                labelText: AppStrings.ageGroupLabel,
                prefixIcon: Icon(Icons.escalator_warning_outlined),
              ),
              items: const [
                DropdownMenuItem(value: 'adult', child: Text(AppStrings.adult)),
                DropdownMenuItem(value: 'child', child: Text(AppStrings.child)),
                DropdownMenuItem(value: 'infant', child: Text(AppStrings.infant)),
              ],
              onChanged: (v) => setState(() => p.ageGroup = v ?? 'adult'),
            ),
          ],
        ),
      ),
    );
  }
}
