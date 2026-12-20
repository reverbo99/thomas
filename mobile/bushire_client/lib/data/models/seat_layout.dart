import 'dart:convert';

import 'json_utils.dart';

/// A single grid cell in the parsed seat layout.
class SeatCell {
  const SeatCell({
    required this.row,
    required this.col,
    this.label,
    this.isAisle = false,
  });

  final int row;
  final int col;

  /// Seat label when this cell contains a seat; null for empty/aisle cells.
  final String? label;
  final bool isAisle;

  bool get hasSeat => label != null && label!.isNotEmpty;
}

/// Parsed `buses.seate_json` layout.
///
/// Supports `{rows, cols, aisles:[{row,col}], seats:[{row,col,label}]}`,
/// a nested `{layout: {...}}`, a row/column string grid, and falls back to a
/// numbered 2+2 grid for [totalSeats].
class SeatLayout {
  const SeatLayout({
    required this.rows,
    required this.cols,
    required this.cells,
  });

  final int rows;
  final int cols;
  final List<SeatCell> cells;

  factory SeatLayout.fallback(int totalSeats) {
    final total = totalSeats <= 0 ? 40 : totalSeats;
    final rowCount = ((total + 3) ~/ 4).clamp(1, 100);
    const cols = 5;
    final cells = <SeatCell>[];
    var made = 0;
    for (var r = 1; r <= rowCount && made < total; r++) {
      final letter = String.fromCharCode(65 + (r - 1) % 26);
      final remain = total - made;
      // 2 + aisle + 2 pattern: columns 1,2 | 3 aisle | 4,5.
      final left = remain >= 2 ? 2 : remain;
      var n = 1;
      for (var i = 0; i < left; i++) {
        cells.add(SeatCell(row: r, col: i + 1, label: '$letter${n++}'));
      }
      made += left;
      final right = (remain - left).clamp(0, 2);
      for (var i = 0; i < right; i++) {
        cells.add(SeatCell(
          row: r,
          col: i == 0 ? 4 : 5,
          label: '$letter${n++}',
        ));
      }
      made += right;
      cells.add(SeatCell(row: r, col: 3, isAisle: true));
    }
    return SeatLayout(rows: rowCount, cols: cols, cells: cells);
  }

  factory SeatLayout.parse(dynamic raw, {int totalSeats = 0}) {
    dynamic decoded = raw;
    if (decoded is String) {
      final trimmed = decoded.trim();
      if (trimmed.isEmpty) return SeatLayout.fallback(totalSeats);
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return SeatLayout.fallback(totalSeats);
      }
    }
    if (decoded is Map) {
      final map = asMap(decoded);
      if (map['layout'] is Map) {
        return SeatLayout.parse(map['layout'], totalSeats: totalSeats);
      }
      final rows = asInt(map['rows']);
      final cols = asInt(map['cols']);
      if (rows > 0 && cols > 0) {
        final aisles = <String>{};
        final aisleList = map['aisles'];
        if (aisleList is List) {
          for (final a in aisleList) {
            final am = asMap(a);
            aisles.add('${asInt(am['row'])}-${asInt(am['col'])}');
          }
        }
        final seats = <String, String>{};
        final seatList = map['seats'];
        if (seatList is List) {
          for (final s in seatList) {
            final sm = asMap(s);
            final r = asInt(sm['row']);
            final c = asInt(sm['col']);
            final label = asString(sm['label'] ?? sm['name'] ?? sm['seat']);
            if (r > 0 && c > 0 && label.isNotEmpty) {
              seats['$r-$c'] = label;
            }
          }
        }
        if (seats.isEmpty && aisles.isEmpty) {
          return SeatLayout.fallback(totalSeats > 0 ? totalSeats : rows * cols);
        }
        var maxRow = rows;
        var maxCol = cols;
        for (final s in seatList is List ? seatList : const []) {
          final sm = asMap(s);
          if (asInt(sm['row']) > maxRow) maxRow = asInt(sm['row']);
          if (asInt(sm['col']) > maxCol) maxCol = asInt(sm['col']);
        }
        final cells = <SeatCell>[];
        for (var r = 1; r <= maxRow; r++) {
          for (var c = 1; c <= maxCol; c++) {
            final key = '$r-$c';
            cells.add(SeatCell(
              row: r,
              col: c,
              label: seats[key],
              isAisle: aisles.contains(key),
            ));
          }
        }
        return SeatLayout(rows: maxRow, cols: maxCol, cells: cells);
      }
    }
    if (decoded is List && decoded.isNotEmpty) {
      // Row-of-columns grid: [[label|''|null, ...], ...]
      final cells = <SeatCell>[];
      var maxCols = 0;
      for (var r = 0; r < decoded.length; r++) {
        final row = decoded[r];
        if (row is! List) continue;
        if (row.length > maxCols) maxCols = row.length;
        for (var c = 0; c < row.length; c++) {
          final v = row[c];
          if (v == null) {
            cells.add(SeatCell(row: r + 1, col: c + 1, isAisle: true));
          } else {
            final label = v.toString().trim();
            cells.add(SeatCell(
              row: r + 1,
              col: c + 1,
              label: label.isEmpty ? null : label,
              isAisle: label.isEmpty,
            ));
          }
        }
      }
      if (maxCols > 0) {
        // Fill missing cells for short rows.
        final byKey = {for (final c in cells) '${c.row}-${c.col}': c};
        final full = <SeatCell>[];
        for (var r = 1; r <= decoded.length; r++) {
          for (var c = 1; c <= maxCols; c++) {
            full.add(byKey['$r-$c'] ??
                SeatCell(row: r, col: c, isAisle: true));
          }
        }
        return SeatLayout(rows: decoded.length, cols: maxCols, cells: full);
      }
    }
    return SeatLayout.fallback(totalSeats);
  }

  List<String> get seatLabels => cells
      .where((c) => c.hasSeat)
      .map((c) => c.label!)
      .toList(growable: false);
}
