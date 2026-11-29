/// Reads CSV text into rows of text cells.
///
/// Handles: a UTF-8 BOM, `,` `;` or tab as separator (detected from the first
/// line), quoted cells with separators or new lines inside, "" as an escaped
/// quote, and both \n and \r\n line endings. Every cell stays text, so a
/// phone like +966 53 845 4228 is never turned into a number.
List<List<String>> parseCsv(String input) {
  final text = input.startsWith('\uFEFF') ? input.substring(1) : input;
  final delimiter = _detectDelimiter(text);

  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      inQuotes = true;
    } else if (c == delimiter) {
      row.add(field.toString());
      field.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <String>[];
    } else {
      field.write(c);
    }
  }

  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

String _detectDelimiter(String text) {
  final newline = text.indexOf(RegExp(r'[\r\n]'));
  final firstLine = newline == -1 ? text : text.substring(0, newline);
  var best = ',';
  var bestCount = 0;
  for (final d in const [',', ';', '\t']) {
    final count = d.allMatches(firstLine).length;
    if (count > bestCount) {
      best = d;
      bestCount = count;
    }
  }
  return best;
}