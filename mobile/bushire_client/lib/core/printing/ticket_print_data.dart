import 'package:qr/qr.dart';

import '../../data/models/booking.dart';
import '../../data/models/booking_model.dart';
import '../format.dart';

class PrintLine {
  const PrintLine(this.label, this.value);
  final String label;
  final String value;

  List<String> toList() => [label, value];
}

class PrintSection {
  const PrintSection(this.title, this.lines);
  final String title;
  final List<PrintLine> lines;

  Map<String, dynamic> toMap() => {
        'title': title,
        'lines': [for (final l in lines) l.toList()],
      };
}

class _QrData {
  const _QrData(this.data, this.size, this.rows);
  final String data;
  final int size;
  final List<String> rows;
}

/// Printer-agnostic ticket content shared by the built-in 58mm printer
/// (bitmap), Bluetooth ESC/POS printers and the Android print dialog.
class TicketPrintData {
  const TicketPrintData({
    required this.title,
    required this.subtitle,
    required this.code,
    required this.badge,
    required this.headline,
    required this.subheadline,
    required this.sections,
    required this.totalLabel,
    required this.totalValue,
    required this.footer,
    required this.qrData,
    required this.qrSize,
    required this.qrRows,
  });

  final String title;
  final String subtitle;
  final String code;
  final String badge;
  final String headline;
  final String subheadline;
  final List<PrintSection> sections;
  final String totalLabel;
  final String totalValue;
  final List<String> footer;
  final String qrData;
  final int qrSize;
  final List<String> qrRows;

  Map<String, dynamic> toMap() => {
        'title': title,
        'subtitle': subtitle,
        'code': code,
        'badge': badge,
        'headline': headline,
        'subheadline': subheadline,
        'sections': [for (final s in sections) s.toMap()],
        'totalLabel': totalLabel,
        'totalValue': totalValue,
        'footer': footer,
        'qrData': qrData,
        'qrSize': qrSize,
        'qrRows': qrRows,
      };

  factory TicketPrintData.fromBooking(Booking b) {
    final code = b.bookingCode.isNotEmpty ? b.bookingCode : '#${b.id}';
    final from = b.pickupPoint.isNotEmpty ? b.pickupPoint : b.route.from;
    final to = b.droppingPoint.isNotEmpty ? b.droppingPoint : b.route.to;
    final seats = b.seats.isNotEmpty ? b.seats.join(', ') : b.seatCsv;
    final a = b.amounts;
    final badge = b.isPaid
        ? 'PAID'
        : b.isResaved
            ? 'RESERVED'
            : b.paymentStatus.toUpperCase();
    final timeParts = <String>[
      if (b.scheduleStart.isNotEmpty) 'Dep ${AppFormat.time(b.scheduleStart)}',
      if (b.scheduleEnd.isNotEmpty) 'Arr ${AppFormat.time(b.scheduleEnd)}',
    ];
    final sub = [
      AppFormat.date(b.travelDate),
      if (timeParts.isNotEmpty) timeParts.join(' - '),
    ].join(' | ');

    final journey = <PrintLine>[
      PrintLine('From', from.isEmpty ? '—' : from),
      PrintLine('To', to.isEmpty ? '—' : to),
      if (b.route.via.isNotEmpty) PrintLine('Via', b.route.via.join(', ')),
      PrintLine('Date', AppFormat.date(b.travelDate)),
      if (b.scheduleStart.isNotEmpty)
        PrintLine('Departure', AppFormat.time(b.scheduleStart)),
      if (b.scheduleEnd.isNotEmpty)
        PrintLine('Arrival', AppFormat.time(b.scheduleEnd)),
      if (b.bus.companyName.isNotEmpty)
        PrintLine('Company', b.bus.companyName),
      if ((b.bus.busNumber ?? '').isNotEmpty)
        PrintLine('Bus no.', b.bus.busNumber!),
      if ((b.boardingLocation ?? '').isNotEmpty)
        PrintLine('Boarding at', b.boardingLocation!),
    ];

    final passenger = <PrintLine>[
      PrintLine('Name', b.passengerName.isEmpty ? '—' : b.passengerName),
      PrintLine('Seat(s)', seats.isEmpty ? '—' : seats),
      if (b.contactPhone.isNotEmpty) PrintLine('Phone', b.contactPhone),
      if ((b.contactEmail ?? '').isNotEmpty)
        PrintLine('Email', b.contactEmail!),
      if (b.excessLuggage) const PrintLine('Luggage', 'Excess luggage'),
    ];

    final payment = <PrintLine>[
      PrintLine('Bus fare', AppFormat.tzs(a.fare)),
      if (a.serviceFee != 0)
        PrintLine('Service fee', AppFormat.tzs(a.serviceFee)),
      if (a.insurance != 0)
        PrintLine('Insurance', AppFormat.tzs(a.insurance)),
      if (a.luggage != 0) PrintLine('Luggage', AppFormat.tzs(a.luggage)),
      if (a.discount != 0)
        PrintLine('Discount', AppFormat.tzs(-a.discount)),
      if (a.walletApplied != 0)
        PrintLine('Wallet', AppFormat.tzs(-a.walletApplied)),
      if ((b.paymentMethod ?? '').isNotEmpty)
        PrintLine('Method', b.paymentMethod!),
      PrintLine('Status', b.paymentStatus),
    ];

    final qr = _buildQr(code);

    return TicketPrintData(
      title: 'HISGC Tickets',
      subtitle: 'Bus ticket',
      code: code,
      badge: badge,
      headline: (from.isNotEmpty || to.isNotEmpty)
          ? '${from.isEmpty ? '—' : from} -> ${to.isEmpty ? '—' : to}'
          : 'Bus ticket',
      subheadline: sub,
      sections: [
        PrintSection('Journey', journey),
        PrintSection('Passenger', passenger),
        PrintSection('Payment', payment),
      ],
      totalLabel: b.isPaid ? 'Amount paid' : 'Total payable',
      totalValue: AppFormat.tzs(a.paidTotal),
      footer: [
        if (b.isPaid)
          'Show this ticket and QR code at boarding.'
        else if (b.isResaved)
          'Reserved - pay before departure to confirm.'
        else
          'Not valid for boarding until payment is confirmed.',
        'Booking: $code',
      ],
      qrData: qr.data,
      qrSize: qr.size,
      qrRows: qr.rows,
    );
  }

  factory TicketPrintData.fromHire(BookingModel b) {
    final code = (b.orderCode ?? '').isNotEmpty ? b.orderCode! : '#${b.id}';
    final from = b.pickupLocation ?? '';
    final to = b.dropoffLocation ?? '';
    final badge = (b.paymentStatus ?? b.orderStatus ?? '').toUpperCase();
    final subParts = <String>[
      if ((b.hireDate ?? '').isNotEmpty) AppFormat.date(b.hireDate),
      if ((b.hireTime ?? '').isNotEmpty) AppFormat.time(b.hireTime),
    ];
    final sub = subParts.isEmpty ? '' : subParts.join(' ');

    final trip = <PrintLine>[
      if ((b.coasterName ?? '').isNotEmpty)
        PrintLine(
          'Coaster',
          [
            b.coasterName!,
            if ((b.coasterPlate ?? '').isNotEmpty) b.coasterPlate!,
          ].join(' · '),
        ),
      PrintLine('Pickup', from.isEmpty ? '—' : from),
      PrintLine('Drop-off', to.isEmpty ? '—' : to),
      PrintLine('Date', AppFormat.date(b.hireDate)),
      if ((b.hireTime ?? '').isNotEmpty)
        PrintLine('Hire time', AppFormat.time(b.hireTime)),
      if ((b.returnDate ?? '').isNotEmpty)
        PrintLine(
          'Return',
          [
            AppFormat.date(b.returnDate),
            if ((b.returnTime ?? '').isNotEmpty) AppFormat.time(b.returnTime),
          ].join(' '),
        ),
      if (b.passengersCount != null)
        PrintLine('Passengers', '${b.passengersCount}'),
      if ((b.passengerSeats ?? const []).isNotEmpty)
        PrintLine('Seats', b.passengerSeats!.join(', ')),
      if ((b.purpose ?? '').isNotEmpty) PrintLine('Purpose', b.purpose!),
    ];

    final customer = <PrintLine>[
      PrintLine('Name', (b.customerName ?? '').isEmpty ? '—' : b.customerName!),
      if ((b.customerPhone ?? '').isNotEmpty)
        PrintLine('Phone', b.customerPhone!),
      if ((b.customerEmail ?? '').isNotEmpty)
        PrintLine('Email', b.customerEmail!),
    ];

    final payment = <PrintLine>[
      if (b.basePrice != null) PrintLine('Base price', AppFormat.tzs(b.basePrice)),
      if (b.distanceKm != null) PrintLine('Distance', AppFormat.km(b.distanceKm)),
      if (b.kmAmount != null) PrintLine('Distance cost', AppFormat.tzs(b.kmAmount)),
      if (b.surchargeAmount != null && b.surchargeAmount != 0)
        PrintLine('Surcharge', AppFormat.tzs(b.surchargeAmount)),
      if (b.depositAmount != null)
        PrintLine(
          b.depositPaidAt != null ? 'Deposit paid' : 'Deposit',
          AppFormat.tzs(b.depositAmount),
        ),
      if (b.balanceAmount != null && b.balanceAmount != 0)
        PrintLine(
          b.balancePaidAt != null ? 'Balance paid' : 'Balance due',
          AppFormat.tzs(b.balanceAmount),
        ),
      if ((b.paymentMethod ?? '').isNotEmpty)
        PrintLine('Method', b.paymentMethod!),
      if ((b.paymentStatus ?? '').isNotEmpty)
        PrintLine('Status', b.paymentStatus!),
    ];

    final qr = _buildQr(code);

    return TicketPrintData(
      title: 'HISGC Special Hire',
      subtitle: 'Hire receipt',
      code: code,
      badge: badge,
      headline: (from.isNotEmpty || to.isNotEmpty)
          ? '${from.isEmpty ? '—' : from} -> ${to.isEmpty ? '—' : to}'
          : 'Special hire',
      subheadline: sub,
      sections: [
        PrintSection('Trip', trip),
        PrintSection('Customer', customer),
        PrintSection('Payment', payment),
      ],
      totalLabel: 'Total',
      totalValue: AppFormat.tzs(b.totalAmount),
      footer: [
        'Thank you for choosing HISGC Special Hire.',
        'Order: $code',
      ],
      qrData: qr.data,
      qrSize: qr.size,
      qrRows: qr.rows,
    );
  }

  static _QrData _buildQr(String data) {
    if (data.isEmpty) return const _QrData('', 0, []);
    try {
      final code = QrCode.fromData(
        data: data,
        errorCorrectLevel: QrErrorCorrectLevel.M,
      );
      final image = QrImage(code);
      final rows = <String>[];
      for (var r = 0; r < image.moduleCount; r++) {
        final buffer = StringBuffer();
        for (var c = 0; c < image.moduleCount; c++) {
          buffer.write(image.isDark(r, c) ? '1' : '0');
        }
        rows.add(buffer.toString());
      }
      return _QrData(data, image.moduleCount, rows);
    } catch (_) {
      return const _QrData('', 0, []);
    }
  }
}
