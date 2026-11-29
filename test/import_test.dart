import 'dart:typed_data';

import 'package:excel/excel.dart' show Excel, IntCellValue, TextCellValue;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ksender/core/database/app_database.dart';
import 'package:ksender/core/utils/phone_normalizer.dart';
import 'package:ksender/features/contacts/data/contact_repository.dart';
import 'package:ksender/features/contacts/domain/contact.dart';
import 'package:ksender/features/import/data/csv_parser.dart';
import 'package:ksender/features/import/data/google_sheet_fetcher.dart';
import 'package:ksender/features/import/data/import_repository.dart';
import 'package:ksender/features/import/data/xlsx_parser.dart';
import 'package:ksender/features/import/domain/column_mapping.dart';
import 'package:ksender/features/import/domain/import_preview.dart';
import 'package:ksender/features/import/domain/raw_table.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const sampleHeaders = [
  'No.',
  'Company',
  'Category',
  'City',
  'Website',
  'Published business phone',
  'Social media',
  'Decision maker (publicly identified)',
  'Why it may be a good lead',
  'Advertising / mobile-team verification status',
  'Source links',
  'Search reference IDs',
];

List<String> leadRow(String name, String phone) => [
      '1',
      name,
      'Marketing / Advertising',
      'Riyadh',
      'https://reeva.sa',
      phone,
      'LinkedIn: reevamarketing',
      'Abdulwahab Sultan (CEO)',
      'Potential white-label partner',
      'Not fully verified',
      'https://reeva.sa',
      'N/A',
    ];

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('CSV parser', () {
    test('quotes, commas, new lines and escaped quotes', () {
      final rows = parseCsv('a,b\n"x, y","line1\nline2"\n"he said ""hi""",z\n');
      expect(rows, [
        ['a', 'b'],
        ['x, y', 'line1\nline2'],
        ['he said "hi"', 'z'],
      ]);
    });

    test('semicolon separator', () {
      expect(parseCsv('Company;Phone\nReeVa;+966538454228'), [
        ['Company', 'Phone'],
        ['ReeVa', '+966538454228'],
      ]);
    });

    test('BOM is removed and Windows line endings work', () {
      expect(parseCsv('\uFEFFa,b\r\n1,2\r\n'), [
        ['a', 'b'],
        ['1', '2'],
      ]);
    });

    test('Arabic text and phone stay as text', () {
      expect(parseCsv('الاسم,الهاتف\nمتجر,+966 53 845 4228'), [
        ['الاسم', 'الهاتف'],
        ['متجر', '+966 53 845 4228'],
      ]);
    });
  });

  test('Excel: write a file with the excel package and read it back', () {
    final excel = Excel.createExcel();
    final sheet = excel['Sheet1'];
    sheet.appendRow([TextCellValue('Company'), TextCellValue('Phone')]);
    sheet.appendRow([TextCellValue('ReeVa'), TextCellValue('+966 53 845 4228')]);
    sheet.appendRow([TextCellValue('Numeric'), IntCellValue(966538454228)]);

    final rows = parseXlsx(Uint8List.fromList(excel.encode()!));

    expect(rows[0].sublist(0, 2), ['Company', 'Phone']);
    expect(rows[1].sublist(0, 2), ['ReeVa', '+966 53 845 4228']);
    expect(rows[2].sublist(0, 2), ['Numeric', '966538454228']);
  });

  group('Google Sheets', () {
    test('builds the CSV link and keeps the tab', () {
      expect(
        GoogleSheetFetcher.exportUri(
                'https://docs.google.com/spreadsheets/d/ABC123/edit#gid=456')
            .toString(),
        'https://docs.google.com/spreadsheets/d/ABC123/export?format=csv&gid=456',
      );
      expect(
        GoogleSheetFetcher.exportUri(
                'https://docs.google.com/spreadsheets/d/ABC123/edit')
            .toString(),
        'https://docs.google.com/spreadsheets/d/ABC123/export?format=csv&gid=0',
      );
      expect(GoogleSheetFetcher.exportUri('https://example.com'), isNull);
    });

    test('reads a shared sheet', () async {
      final client = MockClient((_) async => http.Response(
            'Company,Phone\nمتجر,+966538454228',
            200,
            headers: {'content-type': 'text/csv; charset=utf-8'},
          ));
      final table = await GoogleSheetFetcher(client: client).fetchTable(
          'https://docs.google.com/spreadsheets/d/ABC123/edit');
      expect(table.rows[1], ['متجر', '+966538454228']);
    });

    test('a private sheet gives a clear error', () async {
      final client = MockClient((_) async => http.Response(
            '<html>Sign in</html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          ));
      expect(
        GoogleSheetFetcher(client: client).fetchTable(
            'https://docs.google.com/spreadsheets/d/ABC123/edit'),
        throwsA(isA<ImportFormatException>()),
      );
    });
  });

  test('column mapper understands the real headers', () {
    final mapping = ColumnMapper.suggest(sampleHeaders);

    expect(mapping[ImportField.storeName], 1); // Company
    expect(mapping[ImportField.businessUrl], 4); // Website
    expect(mapping[ImportField.phone], 5); // Published business phone
    expect(mapping[ImportField.contactName], 7); // Decision maker
    expect(mapping[ImportField.contactPersonUrl], isNull);
    // Everything else is kept as extra info, except the "No." column.
    expect(mapping.metadataColumns, {2, 3, 6, 8, 9, 10, 11});
  });

  group('planner and import', () {
    late AppDatabase appDb;
    late ContactRepository contacts;
    late ImportPlanner planner;
    late ImportRepository imports;
    late RawTable table;
    late int oldContactId;

    setUp(() async {
      appDb = await AppDatabase.open(path: inMemoryDatabasePath);
      contacts = ContactRepository(appDb.db);
      imports = ImportRepository(appDb.db);
      planner = ImportPlanner(
        normalizer: const PhoneNormalizer(),
        findExisting: contacts.findByNormalizedPhones,
      );

      // A contact that already exists, with a note we must never lose.
      oldContactId = await contacts.insert(Contact(
        storeName: 'Old Gulf Shop',
        phoneRaw: '971501234567',
        phoneNormalized: '971501234567',
        importedAt: DateTime(2026, 1, 1),
        noteText: 'keep me',
        noteCategory: NoteCategory.orange,
      ));

      table = RawTable([
        sampleHeaders,
        leadRow('ReeVa', '+966 53 845 4228'), // row 2: good
        leadRow('ReeVa again', '00966538454228'), // row 3: same number
        leadRow('Local', '0538454228'), // row 4: no country code
        leadRow('No phone', ''), // row 5: empty phone
        leadRow('Gulf Shop', '+971 50 123 4567'), // row 6: already saved
        List.filled(12, ''), // empty row: ignored
      ]);
    });

    tearDown(() => appDb.close());

    test('classifies every row', () async {
      final preview =
          await planner.plan(table, ColumnMapper.suggest(sampleHeaders));
      final s = preview.summary;

      expect(s.total, 5);
      expect(s.imported, 1);
      expect(s.duplicatesInFile, 1);
      expect(s.duplicatesInDatabase, 1);
      expect(s.invalid, 2);
      expect(s.total,
          s.imported + s.duplicatesInFile + s.duplicatesInDatabase + s.invalid);

      final dupFile = preview.withOutcome(RowOutcome.duplicateInFile).single;
      expect(dupFile.rowNumber, 3);
      expect(dupFile.firstRowNumber, 2);

      final dupDb = preview.withOutcome(RowOutcome.duplicateInDatabase).single;
      expect(dupDb.existing!.storeName, 'Old Gulf Shop');

      final invalid = preview.withOutcome(RowOutcome.invalidPhone);
      expect(invalid.map((r) => r.phoneError), [
        PhoneError.missingCountryCode,
        PhoneError.empty,
      ]);
    });

    test('builds the contact from the columns', () async {
      final preview =
          await planner.plan(table, ColumnMapper.suggest(sampleHeaders));
      final c = preview.withOutcome(RowOutcome.ready).single.contact!;

      expect(c.storeName, 'ReeVa');
      expect(c.phoneNormalized, '966538454228');
      expect(c.phoneCountry, 'SA');
      expect(c.businessUrl, 'https://reeva.sa');
      expect(c.metadata['contact_name'], 'Abdulwahab Sultan (CEO)');
      expect(c.metadata['city'], 'Riyadh');
      expect(c.metadata['category'], 'Marketing / Advertising');
      expect(c.metadata['social_media'], 'LinkedIn: reevamarketing');
      expect(c.metadata.containsKey('no'), isFalse);
    });

    test('a file without a name column uses the phone as the name', () async {
      final simple = RawTable([
        ['Phone'],
        ['+966 53 845 4228'],
      ]);
      final preview =
          await planner.plan(simple, ColumnMapper.suggest(['Phone']));
      expect(preview.withOutcome(RowOutcome.ready).single.storeName,
          '+966538454228');
    });

    test('saving imports once and never touches existing contacts', () async {
      final mapping = ColumnMapper.suggest(sampleHeaders);
      final preview = await planner.plan(table, mapping);

      final saved = await imports.commit(preview,
          sourceName: 'leads.xlsx', sourceType: ImportSourceType.xlsx);
      expect(saved.imported, 1);
      expect((await contacts.query()).length, 2);

      final old = await contacts.getById(oldContactId);
      expect(old!.noteText, 'keep me');
      expect(old.noteCategory, NoteCategory.orange);

      final log = await appDb.db.query('imports');
      expect(log.single['imported_count'], 1);
      expect(log.single['total_rows'], 5);

      // Importing the same file again adds nothing.
      final again = await planner.plan(table, mapping);
      expect(again.summary.imported, 0);
      expect(again.summary.duplicatesInDatabase, 3);
      final savedAgain = await imports.commit(again,
          sourceName: 'leads.xlsx', sourceType: ImportSourceType.xlsx);
      expect(savedAgain.imported, 0);
      expect((await contacts.query()).length, 2);
    });
  });
}