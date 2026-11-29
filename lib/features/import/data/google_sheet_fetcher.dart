import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/raw_table.dart';
import 'csv_parser.dart';

class GoogleSheetFetcher {
  GoogleSheetFetcher({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// Turns a normal sheet link into a CSV download link. Null if the text is
  /// not a Google Sheets link. Keeps the tab (gid) if the link has one.
  static Uri? exportUri(String url) {
    final id = RegExp(r'/spreadsheets/d/([a-zA-Z0-9_-]+)')
        .firstMatch(url)
        ?.group(1);
    if (id == null) return null;
    final gid = RegExp(r'[#&?]gid=(\d+)').firstMatch(url)?.group(1) ?? '0';
    return Uri.https('docs.google.com', '/spreadsheets/d/$id/export', {
      'format': 'csv',
      'gid': gid,
    });
  }

  Future<RawTable> fetchTable(String url) async {
    final uri = exportUri(url.trim());
    if (uri == null) {
      throw const ImportFormatException(
          'This does not look like a Google Sheets link.');
    }

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(const Duration(seconds: 30));
    } on Exception {
      throw const ImportFormatException(
          'Could not reach Google. Check your internet connection.');
    }

    final contentType = response.headers['content-type'] ?? '';
    if (response.statusCode != 200 || contentType.contains('text/html')) {
      // A private sheet answers with a login page (HTML) instead of data.
      throw const ImportFormatException(
          'Could not read the sheet. Open it in Google Sheets, press Share, '
          'and set "Anyone with the link" to Viewer.');
    }

    final rows = parseCsv(utf8.decode(response.bodyBytes));
    if (rows.isEmpty) throw const ImportFormatException('The sheet is empty.');
    return RawTable(rows);
  }
}