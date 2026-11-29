import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../domain/raw_table.dart';
import 'csv_parser.dart';
import 'xlsx_parser.dart';

class ImportFileReader {
  const ImportFileReader._();

  static ImportSourceType typeOf(String fileName) {
    final name = fileName.toLowerCase();
    if (name.endsWith('.xlsx')) return ImportSourceType.xlsx;
    if (name.endsWith('.csv')) return ImportSourceType.csv;
    if (name.endsWith('.xls')) {
      throw const ImportFormatException(
          'Old .xls files are not supported. Save the file as .xlsx or .csv.');
    }
    throw const ImportFormatException(
        'Unsupported file type. Choose an .xlsx or .csv file.');
  }

  /// Parsing runs in a background isolate so big files do not freeze the UI.
  static Future<RawTable> read(String fileName, Uint8List bytes) async {
    final type = typeOf(fileName);
    final List<List<String>> rows;

    switch (type) {
      case ImportSourceType.xlsx:
        try {
          rows = await compute(parseXlsx, bytes);
        } catch (_) {
          throw const ImportFormatException(
              'Could not read this Excel file. It may be damaged or protected.');
        }
      case ImportSourceType.csv:
        final String text;
        try {
          text = utf8.decode(bytes);
        } on FormatException {
          throw const ImportFormatException(
              'This CSV is not UTF-8. In Excel choose "Save as" > '
              '"CSV UTF-8", then try again.');
        }
        rows = await compute(parseCsv, text);
      case ImportSourceType.googleSheet:
        throw ArgumentError('Google Sheets are read with GoogleSheetFetcher.');
    }

    if (rows.isEmpty) throw const ImportFormatException('The file is empty.');
    return RawTable(rows);
  }
}