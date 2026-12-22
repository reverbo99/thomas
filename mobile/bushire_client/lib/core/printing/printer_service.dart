import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'ticket_print_data.dart';

class PrinterException implements Exception {
  const PrinterException(this.message);
  final String message;

  @override
  String toString() => message;
}

class BuiltInPrinterInfo {
  const BuiltInPrinterInfo({
    required this.available,
    required this.name,
    required this.statusText,
    this.status,
  });

  final bool available;
  final String name;
  final String statusText;
  final int? status;

  bool get isReady => available && status == 0;
}

class BluetoothPrinterDevice {
  const BluetoothPrinterDevice({required this.name, required this.address});
  final String name;
  final String address;
}

class PrinterDiscovery {
  const PrinterDiscovery({
    required this.builtIn,
    required this.bluetooth,
    required this.bluetoothAvailable,
    required this.bluetoothEnabled,
    required this.systemPrint,
    this.bluetoothPermissionGranted = true,
  });

  final BuiltInPrinterInfo builtIn;
  final List<BluetoothPrinterDevice> bluetooth;
  final bool bluetoothAvailable;
  final bool bluetoothEnabled;
  final bool bluetoothPermissionGranted;
  final bool systemPrint;
}

/// Bridge to the native Android print code: built-in iPOS 58mm printer,
/// paired Bluetooth ESC/POS printers and the system print dialog.
class PrinterService {
  PrinterService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(_channelName);

  static const _channelName = 'com.hisgc.client/printing';
  final MethodChannel _channel;

  Future<PrinterDiscovery> discoverPrinters() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('getPrinters');
      final map = raw == null
          ? const <dynamic, dynamic>{}
          : Map<dynamic, dynamic>.from(raw);
      final builtRaw = map['builtIn'];
      final builtMap = builtRaw is Map
          ? Map<dynamic, dynamic>.from(builtRaw)
          : const <dynamic, dynamic>{};
      final bluetoothRaw = map['bluetooth'];
      final devices = <BluetoothPrinterDevice>[];
      if (bluetoothRaw is List) {
        for (final item in bluetoothRaw) {
          if (item is Map) {
            final m = Map<dynamic, dynamic>.from(item);
            final address = (m['address'] ?? '').toString();
            if (address.isEmpty) continue;
            devices.add(BluetoothPrinterDevice(
              name: (m['name'] ?? 'Bluetooth printer').toString(),
              address: address,
            ));
          }
        }
      }
      return PrinterDiscovery(
        builtIn: BuiltInPrinterInfo(
          available: builtMap['available'] == true,
          name: (builtMap['name'] ?? 'Built-in 58mm POS printer').toString(),
          statusText: (builtMap['statusText'] ?? 'Not available on this device').toString(),
          status: builtMap['status'] is num
              ? (builtMap['status'] as num).toInt()
              : null,
        ),
        bluetooth: devices,
        bluetoothAvailable: map['bluetoothAvailable'] == true,
        bluetoothEnabled: map['bluetoothEnabled'] == true,
        bluetoothPermissionGranted: map['bluetoothPermissionGranted'] != false,
        systemPrint: map['systemPrint'] != false,
      );
    } on MissingPluginException {
      throw const PrinterException('Printing is not available on this device.');
    } on PlatformException catch (e) {
      throw PrinterException(_message(e));
    }
  }

  Future<void> requestBluetoothPermission() async {
    try {
      await _channel.invokeMethod<dynamic>('requestBluetoothPermission');
    } on MissingPluginException {
      throw const PrinterException('Printing is not available on this device.');
    } on PlatformException catch (e) {
      throw PrinterException(_message(e));
    }
  }

  Future<void> printBuiltIn(TicketPrintData data) async {
    try {
      await _channel.invokeMethod<dynamic>('printBuiltIn', {
        'payload': data.toMap(),
      });
    } on MissingPluginException {
      throw const PrinterException('Printing is not available on this device.');
    } on PlatformException catch (e) {
      throw PrinterException(_message(e));
    }
  }

  Future<void> printBluetooth(
    BluetoothPrinterDevice device,
    TicketPrintData data,
  ) async {
    try {
      await _channel.invokeMethod<dynamic>('printBluetooth', {
        'address': device.address,
        'payload': data.toMap(),
      });
    } on MissingPluginException {
      throw const PrinterException('Printing is not available on this device.');
    } on PlatformException catch (e) {
      throw PrinterException(_message(e));
    }
  }

  Future<void> printSystemPdf(Uint8List pdfBytes, {required String jobName}) async {
    try {
      await _channel.invokeMethod<dynamic>('printSystemPdf', {
        'bytes': pdfBytes,
        'jobName': jobName,
      });
    } on MissingPluginException {
      throw const PrinterException('Printing is not available on this device.');
    } on PlatformException catch (e) {
      throw PrinterException(_message(e));
    }
  }

  String _message(PlatformException e) {
    final message = (e.message ?? '').trim();
    if (message.isNotEmpty) return message;
    switch (e.code) {
      case 'permission_denied':
        return 'Bluetooth permission is required to use Bluetooth printers.';
      case 'invalid_request':
        return 'Ticket data is incomplete.';
      default:
        return 'Could not print the ticket. Check the printer and try again.';
    }
  }
}
