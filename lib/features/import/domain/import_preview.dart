import '../../../core/utils/phone_normalizer.dart';
import '../../contacts/domain/contact.dart';
import 'column_mapping.dart';
import 'raw_table.dart';

enum RowOutcome { ready, invalidPhone, duplicateInFile, duplicateInDatabase }

/// One row of the file after checking.
class PreviewRow {
  const PreviewRow({
    required this.rowNumber,
    required this.outcome,
    required this.storeName,
    required this.rawPhone,
    this.contact,
    this.phoneError,
    this.firstRowNumber,
    this.existing,
  });

  /// The row number as you see it in Excel (the header row is row 1).
  final int rowNumber;
  final RowOutcome outcome;
  final String storeName;
  final String rawPhone;

  /// The contact that will be saved. Only for [RowOutcome.ready].
  final Contact? contact;

  /// Why the phone was rejected. Only for [RowOutcome.invalidPhone].
  final PhoneError? phoneError;

  /// The earlier row that has the same number. Only for duplicateInFile.
  final int? firstRowNumber;

  /// The contact already saved with this number. Only for duplicateInDatabase.
  final Contact? existing;
}

/// The numbers shown in the import report.
/// total == imported + duplicatesInFile + duplicatesInDatabase + invalid.
class ImportSummary {
  const ImportSummary({
    required this.total,
    required this.imported,
    required this.duplicatesInFile,
    required this.duplicatesInDatabase,
    required this.invalid,
  });

  /// Rows with data (empty rows are ignored).
  final int total;

  /// In a preview: rows that WILL be imported. After saving: rows imported.
  final int imported;
  final int duplicatesInFile;
  final int duplicatesInDatabase;
  final int invalid;
}

class ImportPreview {
  const ImportPreview(this.rows);

  final List<PreviewRow> rows;

  List<PreviewRow> withOutcome(RowOutcome outcome) =>
      rows.where((r) => r.outcome == outcome).toList();

  ImportSummary get summary => ImportSummary(
        total: rows.length,
        imported: withOutcome(RowOutcome.ready).length,
        duplicatesInFile: withOutcome(RowOutcome.duplicateInFile).length,
        duplicatesInDatabase:
            withOutcome(RowOutcome.duplicateInDatabase).length,
        invalid: withOutcome(RowOutcome.invalidPhone).length,
      );
}

/// Checks every row of a file. It never writes to the database.
class ImportPlanner {
  ImportPlanner({required this.normalizer, required this.findExisting});

  final PhoneNormalizer normalizer;

  /// Looks up phones that are already saved (key = normalized phone).
  final Future<Map<String, Contact>> Function(Iterable<String> phones)
      findExisting;

  Future<ImportPreview> plan(
    RawTable table,
    ColumnMapping mapping, {
    bool hasHeader = true,
    DateTime? now,
  }) async {
    final phoneColumn = mapping[ImportField.phone];
    if (phoneColumn == null) {
      throw ArgumentError('The phone column must be mapped.');
    }

    final headers = hasHeader && table.rows.isNotEmpty
        ? table.headers()
        : List.generate(table.columnCount, (i) => 'column_${i + 1}');
    final importedAt = now ?? DateTime.now();

    // Pass 1: clean every phone.
    final parsed = <_ParsedRow>[];
    for (var i = hasHeader ? 1 : 0; i < table.rows.length; i++) {
      final row = table.rows[i];
      if (row.every((c) => c.trim().isEmpty)) continue; // empty row
      final rawPhone = _cell(row, phoneColumn);
      parsed.add(_ParsedRow(i + 1, row, rawPhone, normalizer.parse(rawPhone)));
    }

    // One database lookup for all phones.
    final existing = await findExisting(
      parsed.where((p) => p.result.isValid).map((p) => p.result.normalized!),
    );

    // Pass 2: decide what happens to each row.
    final firstSeen = <String, int>{};
    final rows = <PreviewRow>[];
    for (final p in parsed) {
      final name = _cell(p.row, mapping[ImportField.storeName]);

      if (!p.result.isValid) {
        rows.add(PreviewRow(
          rowNumber: p.rowNumber,
          outcome: RowOutcome.invalidPhone,
          storeName: name,
          rawPhone: p.rawPhone,
          phoneError: p.result.error,
        ));
        continue;
      }

      final phone = p.result.normalized!;

      final inDatabase = existing[phone];
      if (inDatabase != null) {
        rows.add(PreviewRow(
          rowNumber: p.rowNumber,
          outcome: RowOutcome.duplicateInDatabase,
          storeName: name,
          rawPhone: p.rawPhone,
          existing: inDatabase,
        ));
        continue;
      }

      final firstRow = firstSeen[phone];
      if (firstRow != null) {
        rows.add(PreviewRow(
          rowNumber: p.rowNumber,
          outcome: RowOutcome.duplicateInFile,
          storeName: name,
          rawPhone: p.rawPhone,
          firstRowNumber: firstRow,
        ));
        continue;
      }
      firstSeen[phone] = p.rowNumber;

      final contact = _buildContact(p, mapping, headers, name, importedAt);
      rows.add(PreviewRow(
        rowNumber: p.rowNumber,
        outcome: RowOutcome.ready,
        storeName: contact.storeName,
        rawPhone: p.rawPhone,
        contact: contact,
      ));
    }
    return ImportPreview(rows);
  }

  Contact _buildContact(
    _ParsedRow p,
    ColumnMapping mapping,
    List<String> headers,
    String name,
    DateTime importedAt,
  ) {
    final metadata = <String, String>{};

    final contactName = _cell(p.row, mapping[ImportField.contactName]);
    if (contactName.isNotEmpty) metadata['contact_name'] = contactName;

    final mappedColumns = mapping.columns.values.toSet();
    final extra = mapping.metadataColumns.toList()..sort();
    for (final column in extra) {
      if (column >= p.row.length || column >= headers.length) continue;
      if (mappedColumns.contains(column)) continue;
      final value = p.row[column].trim();
      if (value.isEmpty) continue;
      var key = _slug(headers[column]);
      if (key.isEmpty) key = 'column_${column + 1}';
      var unique = key;
      for (var n = 2; metadata.containsKey(unique); n++) {
        unique = '${key}_$n';
      }
      metadata[unique] = value;
    }

    final phone = p.result.normalized!;
    return Contact(
      // No name column (or an empty cell): fall back to the phone number.
      storeName: name.isEmpty ? '+$phone' : name,
      phoneRaw: p.rawPhone,
      phoneNormalized: phone,
      phoneCountry: p.result.countryIso,
      businessUrl: _nullIfEmpty(_cell(p.row, mapping[ImportField.businessUrl])),
      contactPersonUrl:
          _nullIfEmpty(_cell(p.row, mapping[ImportField.contactPersonUrl])),
      importedAt: importedAt,
      metadata: metadata,
    );
  }

  static String _cell(List<String> row, int? index) =>
      (index == null || index >= row.length) ? '' : row[index].trim();

  static String? _nullIfEmpty(String s) => s.isEmpty ? null : s;

  /// "Social media" -> "social_media"
  static String _slug(String header) => header
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
}

class _ParsedRow {
  _ParsedRow(this.rowNumber, this.row, this.rawPhone, this.result);

  final int rowNumber;
  final List<String> row;
  final String rawPhone;
  final PhoneParseResult result;
}