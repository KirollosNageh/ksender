import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../domain/contact.dart';

class ContactRepository {
  ContactRepository(this._db);

  final Database _db;

  Future<int> insert(Contact c) => _db.insert('contacts', c.toMap());

  /// All-or-nothing: if one row is rejected (e.g. duplicate phone), nothing
  /// is saved. The import service checks duplicates first, so this is only
  /// a safety net.
  Future<void> insertMany(List<Contact> contacts) async {
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final c in contacts) {
        batch.insert('contacts', c.toMap());
      }
      await batch.commit(noResult: true);
    });
  }

  Future<Contact?> getById(int id) async {
    final rows = await _db.query('contacts', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Contact.fromMap(rows.first);
  }

  /// The contacts with these ids, oldest first.
  Future<List<Contact>> getByIds(Iterable<int> ids) async {
    final list = ids.toSet().toList();
    final result = <Contact>[];
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, min(i + 500, list.length));
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = await _db.query(
        'contacts',
        where: 'id IN ($marks)',
        whereArgs: chunk,
      );
      result.addAll(rows.map(Contact.fromMap));
    }
    result.sort((a, b) => a.id!.compareTo(b.id!));
    return result;
  }

  /// Used for duplicate detection: returns the EXISTING contact for every
  /// phone already in the database (key = normalized phone).
  Future<Map<String, Contact>> findByNormalizedPhones(
      Iterable<String> phones) async {
    final list = phones.toSet().toList();
    final result = <String, Contact>{};
    // SQLite limits the number of "?" per query, so we work in chunks.
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, min(i + 500, list.length));
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = await _db.query(
        'contacts',
        where: 'phone_normalized IN ($marks)',
        whereArgs: chunk,
      );
      for (final r in rows) {
        final c = Contact.fromMap(r);
        result[c.phoneNormalized] = c;
      }
    }
    return result;
  }

  Future<List<Contact>> query({
    ContactStatus? status,
    NoteCategory? category,
    String? search,
    int? limit,
    int? offset,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (status != null) {
      where.add('status = ?');
      args.add(status.dbValue);
    }
    if (category != null) {
      where.add('note_category = ?');
      args.add(category.dbValue);
    }
    final q = search?.trim();
    if (q != null && q.isNotEmpty) {
      // "+966 53" must match the stored digits "96653...", so the phone
      // search uses only the digits of what the user typed.
      final digits = q.replaceAll(RegExp(r'\D'), '');
      if (digits.isNotEmpty) {
        where.add('(store_name LIKE ? OR phone_normalized LIKE ? '
            'OR note_text LIKE ?)');
        args
          ..add('%$q%')
          ..add('%$digits%')
          ..add('%$q%');
      } else {
        where.add('(store_name LIKE ? OR note_text LIKE ?)');
        args
          ..add('%$q%')
          ..add('%$q%');
      }
    }
    final rows = await _db.query(
      'contacts',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'imported_at DESC, id DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map(Contact.fromMap).toList();
  }

  Future<Map<ContactStatus, int>> countByStatus() async {
    final rows = await _db
        .rawQuery('SELECT status, COUNT(*) AS n FROM contacts GROUP BY status');
    final result = {for (final s in ContactStatus.values) s: 0};
    for (final r in rows) {
      result[ContactStatus.fromDb(r['status'] as String)] = r['n'] as int;
    }
    return result;
  }

  /// Contacts with this status that can be picked automatically for a batch,
  /// oldest first. A contact is left out when it has a send that is still in
  /// progress, or an earlier attempt that could not be confirmed (the message
  /// may already have been sent).
  Future<List<Contact>> eligibleForBatch({
    required ContactStatus status,
    int? limit,
  }) async {
    final limitSql = limit == null ? '' : 'LIMIT $limit';
    final rows = await _db.rawQuery('''
      SELECT c.* FROM contacts c
      WHERE c.status = ?
        AND NOT EXISTS (
          SELECT 1 FROM send_attempts a
          WHERE a.contact_id = c.id
            AND a.status IN ('pending', 'sending', 'unconfirmed')
        )
      ORDER BY c.id ASC
      $limitSql
    ''', [status.dbValue]);
    return rows.map(Contact.fromMap).toList();
  }

  Future<int> countEligibleForBatch(ContactStatus status) async {
    final rows = await _db.rawQuery('''
      SELECT COUNT(*) AS n FROM contacts c
      WHERE c.status = ?
        AND NOT EXISTS (
          SELECT 1 FROM send_attempts a
          WHERE a.contact_id = c.id
            AND a.status IN ('pending', 'sending', 'unconfirmed')
        )
    ''', [status.dbValue]);
    return (rows.first['n'] as int?) ?? 0;
  }

  /// Saves the current note and keeps the old one in note_history.
  /// Passing empty text and no category clears the note.
  Future<void> saveNote(
    int contactId, {
    String? text,
    NoteCategory? category,
  }) async {
    final cleaned = (text == null || text.trim().isEmpty) ? null : text.trim();
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'contacts',
        columns: ['note_text', 'note_category'],
        where: 'id = ?',
        whereArgs: [contactId],
      );
      if (rows.isEmpty) throw StateError('Contact $contactId not found');
      final oldText = rows.first['note_text'] as String?;
      final oldCategory = rows.first['note_category'] as String?;
      if (oldText == cleaned && oldCategory == category?.dbValue) return;

      await txn.update(
        'contacts',
        {'note_text': cleaned, 'note_category': category?.dbValue},
        where: 'id = ?',
        whereArgs: [contactId],
      );
      await txn.insert('note_history', {
        'contact_id': contactId,
        'note_text': cleaned,
        'note_category': category?.dbValue,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  Future<List<Map<String, Object?>>> getNoteHistory(int contactId) =>
      _db.query(
        'note_history',
        where: 'contact_id = ?',
        whereArgs: [contactId],
        orderBy: 'created_at DESC, id DESC',
      );

  /// Every extra-information key found on any contact (e.g. city, category).
  /// The template editor offers them as placeholders.
  Future<Set<String>> metadataKeys() async {
    final rows = await _db.query(
      'contacts',
      columns: ['metadata'],
      where: 'metadata IS NOT NULL',
    );
    final keys = <String>{};
    for (final row in rows) {
      try {
        final decoded = jsonDecode(row['metadata'] as String);
        if (decoded is Map) {
          keys.addAll(decoded.keys.map((k) => k.toString().toLowerCase()));
        }
      } catch (_) {
        // A damaged metadata cell is ignored.
      }
    }
    return keys;
  }

  Future<void> delete(int id) =>
      _db.delete('contacts', where: 'id = ?', whereArgs: [id]);

  /// The list we give to the Kotlin ReplyStore: everyone we have messaged.
  /// Not used while reply tracking is switched off.
  Future<List<Map<String, Object?>>> watchListEntries() async {
    final rows = await _db.query(
      'contacts',
      columns: ['id', 'phone_normalized', 'store_name'],
      where: 'last_contacted_at IS NOT NULL',
    );
    return rows
        .map((r) => {
              'id': r['id'],
              'phone': r['phone_normalized'],
              'name': r['store_name'],
            })
        .toList();
  }
}