import 'dart:typed_data';

import 'package:excel/excel.dart' show Data, DoubleCellValue, Excel, IntCellValue;

/// Reads the first sheet that has data. Every cell becomes text.
List<List<String>> parseXlsx(Uint8List bytes) {
  final excel = Excel.decodeBytes(bytes);
  for (final sheet in excel.tables.values) {
    final rows = [
      for (final row in sheet.rows) [for (final cell in row) _cellText(cell)],
    ];
    if (rows.any((r) => r.any((c) => c.trim().isNotEmpty))) return rows;
  }
  return [];
}

String _cellText(Data? cell) {
  final v = cell?.value;
  if (v == null) return '';
  if (v is IntCellValue) return v.value.toString();
  if (v is DoubleCellValue) {
    final d = v.value;
    // 966538454228.0 -> 966538454228
    return d == d.truncateToDouble() ? d.toStringAsFixed(0) : d.toString();
  }
  return v.toString();
}