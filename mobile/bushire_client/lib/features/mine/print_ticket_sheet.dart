import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/printing/printer_service.dart';
import '../../core/printing/ticket_print_data.dart';
import '../../core/theme/app_colors.dart';
import '../../core/ui_errors.dart';
import '../../widgets/error_banner.dart';

/// Opens the ticket print destination sheet.
///
/// Returns a success message when a job is sent to a printer, or null when
/// dismissed.
Future<String?> showTicketPrintSheet(
  BuildContext context, {
  required TicketPrintData data,
  required Future<Uint8List> Function() loadPdf,
  required String jobName,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _PrintTicketSheet(
      data: data,
      loadPdf: loadPdf,
      jobName: jobName,
    ),
  );
}

class _PrintTicketSheet extends StatefulWidget {
  const _PrintTicketSheet({
    required this.data,
    required this.loadPdf,
    required this.jobName,
  });

  final TicketPrintData data;
  final Future<Uint8List> Function() loadPdf;
  final String jobName;

  @override
  State<_PrintTicketSheet> createState() => _PrintTicketSheetState();
}

class _PrintTicketSheetState extends State<_PrintTicketSheet> {
  PrinterDiscovery? _discovery;
  bool _loading = true;
  String? _error;
  String? _busyKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPrinters());
  }

  Future<void> _loadPrinters() async {
    if (!mounted) return;
    setState(() {
      _loading = _discovery == null;
      _error = null;
    });
    try {
      final discovery = await context.read<PrinterService>().discoverPrinters();
      if (!mounted) return;
      setState(() {
        _discovery = discovery;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is PrinterException ? e.message : 'Could not find printers. ${formatUiError(e)}';
      });
    }
  }

  Future<void> _run(
    String key,
    Future<void> Function() action,
    String successMessage,
  ) async {
    if (_busyKey != null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _busyKey = key;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(successMessage);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busyKey = null;
        _error = e is PrinterException ? e.message : formatUiError(e);
      });
    }
  }

  Future<void> _allowBluetooth() async {
    final printer = context.read<PrinterService>();
    setState(() {
      _busyKey = 'permission';
      _error = null;
    });
    try {
      await printer.requestBluetoothPermission();
      if (!mounted) return;
      setState(() => _busyKey = null);
      await _loadPrinters();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busyKey = null;
        _error = e is PrinterException ? e.message : formatUiError(e);
      });
    }
  }

  Future<void> _printBuiltIn(BuiltInPrinterInfo info) {
    final printer = context.read<PrinterService>();
    return _run(
      'builtin',
      () => printer.printBuiltIn(widget.data),
      'Sent to ${info.name}',
    );
  }

  Future<void> _printBluetooth(BluetoothPrinterDevice device) {
    final printer = context.read<PrinterService>();
    return _run(
      'bt:${device.address}',
      () => printer.printBluetooth(device, widget.data),
      'Sent to ${device.name}',
    );
  }

  Future<void> _printSystem() {
    final printer = context.read<PrinterService>();
    return _run(
      'system',
      () async {
        final bytes = await widget.loadPdf();
        await printer.printSystemPdf(bytes, jobName: widget.jobName);
      },
      'Print dialog opened',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = widget.data;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.82,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Print ticket', style: theme.textTheme.titleLarge),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _TicketSummary(data: data),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null) ...[
                        ErrorBanner(
                          message: _error!,
                          onDismiss: () => setState(() => _error = null),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (_loading)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Column(
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(height: 12),
                              Text(
                                'Looking for printers…',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        )
                      else ...[
                        Text(
                          'Choose a printer',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        _buildOptions(theme),
                      ],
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

  Widget _buildOptions(ThemeData theme) {
    final discovery = _discovery;
    if (discovery == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: OutlinedButton.icon(
          onPressed: _loadPrinters,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Try again'),
        ),
      );
    }

    final builtIn = discovery.builtIn;
    final bluetooth = discovery.bluetooth;
    final busy = _busyKey;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PrinterOption(
          icon: Icons.point_of_sale_rounded,
          title: builtIn.name,
          subtitle: builtIn.isReady
              ? 'Ready · 58mm thermal paper'
              : builtIn.available
                  ? builtIn.statusText
                  : 'Not available on this device',
          enabled: builtIn.isReady,
          busy: busy == 'builtin',
          locked: busy != null && busy != 'builtin',
          onTap: builtIn.isReady ? () => _printBuiltIn(builtIn) : null,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                'Bluetooth printers',
                style: theme.textTheme.titleSmall,
              ),
            ),
            IconButton(
              tooltip: 'Refresh printers',
              onPressed: busy != null ? null : _loadPrinters,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (!discovery.bluetoothAvailable)
          const _InfoNote(
            icon: Icons.bluetooth_disabled_rounded,
            text: 'Bluetooth is not supported on this device.',
          )
        else if (!discovery.bluetoothPermissionGranted) ...[
          const _InfoNote(
            icon: Icons.bluetooth_searching_rounded,
            text:
                'Allow nearby Bluetooth access to list your paired thermal printers.',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy != null ? null : _allowBluetooth,
            icon: busy == 'permission'
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                : const Icon(Icons.bluetooth_rounded),
            label: const Text('Allow Bluetooth'),
          ),
        ] else if (!discovery.bluetoothEnabled)
          const _InfoNote(
            icon: Icons.bluetooth_disabled_rounded,
            text:
                'Bluetooth is turned off. Turn it on in Android settings, then refresh.',
          )
        else if (bluetooth.isEmpty)
          const _InfoNote(
            icon: Icons.bluetooth_searching_rounded,
            text:
                'No paired printers found. Pair your thermal printer in Android Bluetooth settings, then refresh.',
          )
        else
          for (final device in bluetooth) ...[
            _PrinterOption(
              icon: Icons.bluetooth_rounded,
              title: device.name,
              subtitle: device.address,
              enabled: true,
              busy: busy == 'bt:${device.address}',
              locked: busy != null && busy != 'bt:${device.address}',
              onTap: () => _printBluetooth(device),
            ),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 8),
        if (discovery.systemPrint) ...[
          Text('Other printers', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          _PrinterOption(
            icon: Icons.print_rounded,
            title: 'Any printer or Save as PDF',
            subtitle: 'Opens Android print dialog — Wi-Fi, USB or system printers',
            enabled: true,
            busy: busy == 'system',
            locked: busy != null && busy != 'system',
            onTap: _printSystem,
          ),
        ],
        const SizedBox(height: 4),
      ],
    );
  }
}

class _TicketSummary extends StatelessWidget {
  const _TicketSummary({required this.data});
  final TicketPrintData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = data.badge;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.brandSofter,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.brandSoft,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(Icons.confirmation_number_rounded, color: AppColors.brand),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.code,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  data.headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                if (data.subheadline.isNotEmpty)
                  Text(
                    data.subheadline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted),
                  ),
              ],
            ),
          ),
          if (badge.isNotEmpty) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.borderStrong),
              ),
              child: Text(
                badge,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.brandDark,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PrinterOption extends StatelessWidget {
  const _PrinterOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.busy,
    required this.locked,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool enabled;
  final bool busy;
  final bool locked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = enabled && !busy && !locked && onTap != null;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: AppColors.border),
    );
    return Semantics(
      button: true,
      enabled: active,
      label: '$title. $subtitle',
      child: Opacity(
        opacity: active ? 1 : 0.55,
        child: Material(
          color: AppColors.surface,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: active ? onTap : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 68),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.brandSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: AppColors.brand),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.titleSmall),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (busy)
                      const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    else if (active)
                      const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoNote extends StatelessWidget {
  const _InfoNote({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.muted),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}
