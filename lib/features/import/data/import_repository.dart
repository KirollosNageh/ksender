import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../domain/import_preview.dart';
import '../domain/raw_table.dart';

class ImportRepository {
  ImportRepository(this._db);

  final Database _db;

  /// Saves the "ready" rows of [preview] and records the import.
  /// Duplicates are never saved and existing contacts are never changed.
  Future<ImportSummary> commit(
    ImportPreview preview, {
    required String sourceName,
    required ImportSourceType sourceType,
  }) {
    final summary = preview.summary;
    final ready = preview.withOutcome(RowOutcome.ready);

    return _db.transaction((txn) async {
      final importId = await txn.insert('imports', {
        'source_name': sourceName,
        'source_type': sourceType.dbValue,
        'imported_at': DateTime.now().millisecondsSinceEpoch,
        'total_rows': summary.total,
        'imported_count': 0,
        'duplicate_in_file_count': summary.duplicatesInFile,
        'duplicate_in_db_count': summary.duplicatesInDatabase,
        'invalid_count': summary.invalid,
      });

      // Check again: another import may have added the same number since
      // the preview was made.
      final taken = await _existingPhones(
        txn,
        ready.map((r) => r.contact!.phoneNormalized),
      );

      var imported = 0;
      var lateDuplicates = 0;
      for (final row in ready) {
        final contact = row.contact!;
        if (taken.contains(contact.phoneNormalized)) {
          lateDuplicates++;
          continue;
        }
        await txn.insert('contacts', {
          ...contact.toMap(),
          'import_id': importId,
        });
        imported++;
      }

      final duplicatesInDb = summary.duplicatesInDatabase + lateDuplicates;
      await txn.update(
        'imports',
        {
          'imported_count': imported,
          'duplicate_in_db_count': duplicatesInDb,
        },
        where: 'id = ?',
        whereArgs: [importId],
      );

      return ImportSummary(
        total: summary.total,
        imported: imported,
        duplicatesInFile: summary.duplicatesInFile,
        duplicatesInDatabase: duplicatesInDb,
        invalid: summary.invalid,
      );
    });
  }

  Future<Set<String>> _existingPhones(
    Transaction txn,
    Iterable<String> phones,
  ) async {
    final list = phones.toSet().toList();
    final found = <String>{};
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, min(i + 500, list.length));
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = await txn.query(
        'contacts',
        columns: ['phone_normalized'],
        where: 'phone_normalized IN ($marks)',
        whereArgs: chunk,
      );
      found.addAll(rows.map((r) => r['phone_normalized'] as String));
    }
    return found;
  }
}