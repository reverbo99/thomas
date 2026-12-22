import 'package:qr/qr.dart';

import '../../data/models/booking.dart';
import '../../data/models/booking_model.dart';
import '../format.dart';
import '../payment_methods.dart';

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

    final bus = b.bus;
    final route = b.route;
    final busRouteFrom = bus.routeFrom.isNotEmpty
        ? bus.routeFrom
        : (route.busFrom.isNotEmpty ? route.busFrom : route.from);
    final busRouteTo = bus.routeTo.isNotEmpty
        ? bus.routeTo
        : (route.busTo.isNotEmpty ? route.busTo : route.to);
    final issued = (b.issuedLabel ?? '').isNotEmpty
        ? b.issuedLabel!
        : AppFormat.isoDateTime(b.createdAt);
    final arrivalDate =
        (b.arrivalDate ?? '').isNotEmpty ? b.arrivalDate! : b.travelDate;
    final arrivalValue = arrivalDate.isNotEmpty && arrivalDate != b.travelDate
        ? AppFormat.dateTime(arrivalDate, b.scheduleEnd)
        : AppFormat.time(b.scheduleEnd);
    final vendor = b.vendor;
    final insurance = b.insurance;
    final luggage = b.luggage;
    final tra = b.tra;
    final entries = b.passengerEntries;
    final initialPassenger = entries.isNotEmpty ? entries.first.name : '';

    final journey = <PrintLine>[
      PrintLine('From', from.isEmpty ? '—' : from),
      PrintLine('To', to.isEmpty ? '—' : to),
      if (busRouteFrom.isNotEmpty && busRouteTo.isNotEmpty)
        PrintLine('Bus route', '$busRouteFrom -> $busRouteTo'),
      if (route.via.isNotEmpty) PrintLine('Via', route.via.join(', ')),
      PrintLine('Date', AppFormat.date(b.travelDate)),
      if ((b.reportingTime ?? '').isNotEmpty)
        PrintLine('Reporting', AppFormat.time(b.reportingTime)),
      if (b.scheduleStart.isNotEmpty)
        PrintLine('Departure', AppFormat.time(b.scheduleStart)),
      if (b.scheduleEnd.isNotEmpty) PrintLine('Arrival', arrivalValue),
      if (bus.companyName.isNotEmpty)
        PrintLine('Company', bus.companyName),
      if ((bus.registrationNumber ?? '').isNotEmpty)
        PrintLine('Reg. no.', bus.registrationNumber!),
      if ((bus.poBox ?? '').isNotEmpty) PrintLine('P.O. Box', bus.poBox!),
      if ((bus.city ?? '').isNotEmpty) PrintLine('City/Town', bus.city!),
      if ((bus.busNumber ?? '').isNotEmpty)
        PrintLine('Bus no.', bus.busNumber!),
      if (bus.busType.isNotEmpty) PrintLine('Bus type', bus.busType),
      if ((bus.conductor ?? '').isNotEmpty)
        PrintLine('Conductor', bus.conductor!),
      if ((bus.conductorName ?? '').isNotEmpty)
        PrintLine('Conductor name', bus.conductorName!),
      if ((b.boardingLocation ?? '').isNotEmpty)
        PrintLine('Boarding at', b.boardingLocation!),
      if ((b.alightingLocation ?? '').isNotEmpty)
        PrintLine('Alighting at', b.alightingLocation!),
      if (vendor.name.isNotEmpty) PrintLine('Vendor', vendor.name),
      if (vendor.contact.isNotEmpty)
        PrintLine('Vendor phone', vendor.contact),
      if (issued.isNotEmpty) PrintLine('Issued', issued),
    ];

    final passenger = <PrintLine>[
      PrintLine(
        'Name',
        b.passengerName.isNotEmpty
            ? b.passengerName
            : (initialPassenger.isEmpty ? '—' : initialPassenger),
      ),
      PrintLine('Seat(s)', seats.isEmpty ? '—' : seats),
      if (entries.length > 1)
        for (final entry in entries)
          PrintLine(
            entry.seat.isEmpty ? 'Passenger' : 'Seat ${entry.seat}',
            [
              if (entry.name.isNotEmpty) entry.name,
              if (entry.phone.isNotEmpty) entry.phone,
            ].join(' · '),
          ),
      if (b.contactPhone.isNotEmpty) PrintLine('Phone', b.contactPhone),
      if ((b.contactEmail ?? '').isNotEmpty)
        PrintLine('Email', b.contactEmail!),
      if (b.excessLuggage || luggage.enabled)
        const PrintLine('Luggage', 'Excess luggage'),
    ];

    final payment = <PrintLine>[
      PrintLine('Bus fare', AppFormat.tzs(a.fare)),
      if (a.serviceFee != 0)
        PrintLine('Service fee', AppFormat.tzs(a.serviceFee)),
      if (a.insurance != 0)
        PrintLine('Insurance', AppFormat.tzs(a.insurance)),
      if (a.luggage != 0) PrintLine('Luggage', AppFormat.tzs(a.luggage)),
      if (a.discount != 0)
        PrintLine(
          (b.discountPercentage ?? 0) > 0
              ? 'Discount (${AppFormat.percent(b.discountPercentage)})'
              : 'Discount',
          AppFormat.tzs(-a.discount),
        ),
      if ((b.discountCode ?? '').isNotEmpty)
        PrintLine('Discount code', b.discountCode!),
      if (a.walletApplied != 0)
        PrintLine('Wallet', AppFormat.tzs(-a.walletApplied)),
      if ((b.paymentMethod ?? '').isNotEmpty)
        PrintLine('Method', PaymentMethods.label(b.paymentMethod!)),
      PrintLine('Status', b.paymentStatus),
      if ((b.transactionRefId ?? '').isNotEmpty)
        PrintLine('Transaction', b.transactionRefId!),
    ];

    final sections = <PrintSection>[
      PrintSection('Journey', journey),
      PrintSection('Passenger', passenger),
      PrintSection('Payment', payment),
    ];

    if (insurance.enabled) {
      sections.add(PrintSection('Insurance', [
        if (insurance.company.isNotEmpty)
          PrintLine('Company', insurance.company),
        if (insurance.type.isNotEmpty) PrintLine('Type', insurance.type),
        if (insurance.policy.isNotEmpty) PrintLine('Policy', insurance.policy),
        if ((insurance.startDate ?? '').isNotEmpty)
          PrintLine('Issued', AppFormat.date(insurance.startDate)),
        if ((insurance.expireDate ?? '').isNotEmpty)
          PrintLine('Expires', AppFormat.date(insurance.expireDate)),
        PrintLine('Amount', AppFormat.tzs(insurance.amount)),
      ]));
    }

    if (luggage.enabled || b.excessLuggage) {
      final weight = luggage.actualWeight != null
          ? AppFormat.weight(luggage.actualWeight)
          : luggage.estimatedWeight != null
              ? '${AppFormat.weight(luggage.estimatedWeight)} (est.)'
              : '—';
      sections.add(PrintSection('Excess luggage', [
        const PrintLine('Excess luggage', 'Yes'),
        PrintLine('Weight', weight),
        if (luggage.fee != 0)
          PrintLine('Fee', AppFormat.tzs(luggage.fee)),
        if ((luggage.description ?? '').isNotEmpty)
          PrintLine('Description', luggage.description!),
        if (luggage.feePerKg > 0)
          PrintLine('Rate/kg', AppFormat.tzs(luggage.feePerKg)),
      ]));
    }

    if (tra.hasDetails) {
      sections.add(PrintSection('TRA verification', [
        if ((tra.status ?? '').isNotEmpty) PrintLine('Status', tra.status!),
        if ((tra.receiptNo ?? '').isNotEmpty)
          PrintLine('Receipt no.', tra.receiptNo!),
        if ((tra.vnum ?? '').isNotEmpty) PrintLine('VNUM', tra.vnum!),
        if ((tra.zNumber ?? '').isNotEmpty)
          PrintLine('Z number', tra.zNumber!),
        if (tra.governmentLevy != 0 || tra.governmentLevyPercent != 0)
          PrintLine(
            'Gov. levy (${AppFormat.percent(tra.governmentLevyPercent)})',
            AppFormat.tzs(tra.governmentLevy),
          ),
      ]));
    }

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
      sections: sections,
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
        'www.hisgc.co.tz | *149*46*36# | +255 755 879 793',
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
