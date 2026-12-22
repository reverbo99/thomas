import 'package:bushire_client/core/printing/printer_service.dart';
import 'package:bushire_client/core/printing/ticket_print_data.dart';
import 'package:bushire_client/data/models/booking.dart';
import 'package:bushire_client/data/models/booking_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TicketPrintData.fromBooking', () {
    final paid = Booking(
      id: 7,
      bookingCode: 'TKT-ABC123',
      paymentStatus: 'Paid',
      travelDate: '2026-12-22',
      scheduleStart: '07:30:00',
      scheduleEnd: '12:45:00',
      seats: const ['A2', 'A3'],
      passengerName: 'Asha Juma',
      contactPhone: '+255 700 000 000',
      contactEmail: 'asha@example.com',
      bus: const BookingBus(companyName: 'HIGHLINK', busNumber: 'T123ABC'),
      route: const BookingRoute(from: 'Dar es Salaam', to: 'Dodoma', via: ['Morogoro']),
      pickupPoint: 'Ubungo',
      droppingPoint: 'Nzuguni',
      paymentMethod: 'ClickPesa',
      amounts: const BookingAmounts(
        fare: 28000,
        serviceFee: 2000,
        insurance: 1000,
        discount: 1000,
        paidTotal: 30000,
      ),
    );

    test('builds sections, badge and totals from server data', () {
      final data = TicketPrintData.fromBooking(paid);
      expect(data.title, 'HISGC Tickets');
      expect(data.code, 'TKT-ABC123');
      expect(data.badge, 'PAID');
      expect(data.headline, 'Ubungo -> Nzuguni');
      expect(data.subheadline, contains('22 Dec 2026'));
      expect(data.subheadline, contains('Dep 07:30'));
      expect(data.subheadline, contains('Arr 12:45'));
      expect(data.totalLabel, 'Amount paid');
      expect(data.totalValue, 'TZS 30,000');
      expect(data.sections.map((s) => s.title), ['Journey', 'Passenger', 'Payment']);

      final journey = data.sections.first.lines;
      expect(journey.any((l) => l.label == 'Via' && l.value == 'Morogoro'), isTrue);
      expect(journey.any((l) => l.label == 'Company' && l.value == 'HIGHLINK'), isTrue);

      final passenger = data.sections[1].lines;
      expect(passenger.any((l) => l.label == 'Seat(s)' && l.value == 'A2, A3'), isTrue);

      final payment = data.sections[2].lines;
      expect(payment.any((l) => l.label == 'Discount' && l.value == '-TZS 1,000'), isTrue);
      expect(payment.any((l) => l.label == 'Status' && l.value == 'Paid'), isTrue);
    });

    test('produces QR matrix and serializable payload', () {
      final data = TicketPrintData.fromBooking(paid);
      expect(data.qrData, 'TKT-ABC123');
      expect(data.qrSize, greaterThan(0));
      expect(data.qrRows, hasLength(data.qrSize));
      expect(data.qrRows.every((row) => row.length == data.qrSize), isTrue);

      final map = data.toMap();
      expect(map['code'], 'TKT-ABC123');
      expect(map['qrRows'], data.qrRows);
      expect((map['sections'] as List).first, containsPair('title', 'Journey'));
    });

    test('marks reserved and unpaid tickets distinctly', () {
      final reserved = TicketPrintData.fromBooking(paid.copyWith(
        paymentStatus: 'resaved',
        bookingCode: 'TKT-RSV',
      ));
      expect(reserved.badge, 'RESERVED');
      expect(reserved.totalLabel, 'Total payable');
      expect(reserved.footer.first, contains('Reserved'));

      final unpaid = TicketPrintData.fromBooking(paid.copyWith(
        paymentStatus: 'Unpaid',
        bookingCode: '',
      ));
      expect(unpaid.badge, 'UNPAID');
      expect(unpaid.code, '#7');
      expect(unpaid.footer.first, contains('Not valid for boarding'));
    });
  });

  group('TicketPrintData.fromHire', () {
    test('builds trip, customer and payment sections', () {
      final trip = BookingModel(
        id: 12,
        orderCode: 'HIRE-99',
        coasterName: 'Coaster A',
        coasterPlate: 'T456XYZ',
        pickupLocation: 'Airport',
        dropoffLocation: 'Mikumi',
        hireDate: '2026-12-24',
        hireTime: '08:00:00',
        returnDate: '2026-12-25',
        returnTime: '18:00:00',
        passengersCount: 8,
        passengerSeats: const ['1', '2'],
        purpose: 'Wedding',
        customerName: 'Juma Ali',
        customerPhone: '+255711111111',
        basePrice: 150000,
        distanceKm: 120,
        kmAmount: 60000,
        totalAmount: 210000,
        depositAmount: 70000,
        depositPaidAt: '2026-12-20',
        balanceAmount: 140000,
        paymentMethod: 'wallet',
        paymentStatus: 'deposit_paid',
      );

      final data = TicketPrintData.fromHire(trip);
      expect(data.title, 'HISGC Special Hire');
      expect(data.code, 'HIRE-99');
      expect(data.badge, 'DEPOSIT_PAID');
      expect(data.headline, 'Airport -> Mikumi');
      expect(data.subheadline, '24 Dec 2026 08:00');
      expect(data.totalValue, 'TZS 210,000');
      expect(data.sections.map((s) => s.title), ['Trip', 'Customer', 'Payment']);

      final tripLines = data.sections.first.lines;
      expect(tripLines.any((l) => l.value == 'Coaster A · T456XYZ'), isTrue);
      expect(tripLines.any((l) => l.label == 'Return' && l.value == '25 Dec 2026 18:00'), isTrue);

      final payment = data.sections[2].lines;
      expect(payment.any((l) => l.label == 'Deposit paid' && l.value == 'TZS 70,000'), isTrue);
      expect(payment.any((l) => l.label == 'Balance due' && l.value == 'TZS 140,000'), isTrue);
      expect(data.qrSize, greaterThan(0));
    });
  });

  group('PrinterService', () {
    const channel = MethodChannel('com.hisgc.client/printing');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('parses discovery response', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getPrinters');
        return {
          'builtIn': {
            'available': true,
            'name': 'Built-in 58mm POS printer',
            'status': 0,
            'statusText': 'Ready',
          },
          'bluetooth': [
            {'name': 'Thermal 58', 'address': 'AA:BB:CC:DD:EE:FF'},
            {'name': 'No address', 'address': ''},
          ],
          'bluetoothAvailable': true,
          'bluetoothEnabled': true,
          'systemPrint': true,
        };
      });

      final service = PrinterService(channel: channel);
      final result = await service.discoverPrinters();
      expect(result.builtIn.isReady, isTrue);
      expect(result.bluetooth, hasLength(1));
      expect(result.bluetooth.first.name, 'Thermal 58');
      expect(result.bluetoothEnabled, isTrue);
      expect(result.systemPrint, isTrue);
    });

    test('sends payload to built-in printer', () async {
      Map<dynamic, dynamic>? sent;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'printBuiltIn');
        sent = call.arguments as Map<dynamic, dynamic>;
        return true;
      });
      final data = TicketPrintData.fromBooking(Booking(
        id: 1,
        bookingCode: 'X1',
        paymentStatus: 'Paid',
      ));
      await PrinterService(channel: channel).printBuiltIn(data);
      expect((sent!['payload'] as Map)['code'], 'X1');
    });

    test('can request Bluetooth permission separately', () async {
      var requested = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'requestBluetoothPermission');
        requested = true;
        return true;
      });
      await PrinterService(channel: channel).requestBluetoothPermission();
      expect(requested, isTrue);
    });

    test('maps platform errors and missing plugin', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'print_failed', message: 'Out of paper');
      });
      final service = PrinterService(channel: channel);
      await expectLater(
        service.printBluetooth(
          const BluetoothPrinterDevice(name: 'P', address: 'AA:BB'),
          TicketPrintData.fromBooking(Booking(id: 1, bookingCode: 'X')),
        ),
        throwsA(isA<PrinterException>().having((e) => e.message, 'message', 'Out of paper')),
      );

      messenger.setMockMethodCallHandler(channel, null);
      await expectLater(
        service.discoverPrinters(),
        throwsA(isA<PrinterException>().having(
          (e) => e.message,
          'message',
          contains('not available'),
        )),
      );
    });
  });
}
