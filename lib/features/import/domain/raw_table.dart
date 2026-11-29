import 'dart:math';

/// Where the data came from. [dbValue] is stored in the `imports` table.
enum ImportSourceType {
  xlsx('xlsx'),
  csv('csv'),
  googleSheet('google_sheet');

  const ImportSourceType(this.dbValue);
  final String dbValue;
}

/// A problem with the file itself. [message] is safe to show to the user.
class ImportFormatException implements Exception {
  const ImportFormatException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The content of a file as plain text cells: a list of rows.
/// Every row is padded to the same width so we never read outside a row.
class RawTable {
  RawTable(List<List<String>> rows) : rows = _pad(rows);

  /// All rows, including the header row if the file has one.
  final List<List<String>> rows;

  int get columnCount => rows.isEmpty ? 0 : rows.first.length;

  /// The first row, cleaned (e.g. "Company :" becomes "Company").
  List<String> headers() =>
      rows.isEmpty ? const [] : rows.first.map(cleanHeader).toList();

  static String cleanHeader(String s) =>
      s.replaceAll('\uFEFF', '').replaceAll(RegExp(r'[\s:：]+$'), '').trim();

  static List<List<String>> _pad(List<List<String>> rows) {
    final width = rows.fold<int>(0, (m, r) => max(m, r.length));
    return [
      for (final r in rows) [...r, ...List.filled(width - r.length, '')],
    ];
  }
}