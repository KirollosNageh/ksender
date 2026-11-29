import 'package:sqflite/sqflite.dart';

class IncomingReply {
  const IncomingReply({
    required this.contactId,
    required this.text,
    required this.receivedAt,
  });

  final int contactId;
  final String text;
  final DateTime receivedAt;
}

class ReplyRepository {
  ReplyRepository(this._db);

  final Database _db;

  /// Safe to call with the same replies twice: duplicates are ignored, and
  /// replies for a contact that no longer exists are skipped.
  Future<void> saveAll(List<IncomingReply> replies) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      for (final r in replies) {
        await txn.rawInsert(
          '''
          INSERT OR IGNORE INTO replies (contact_id, text, received_at, saved_at)
          SELECT ?, ?, ?, ?
          WHERE EXISTS (SELECT 1 FROM contacts WHERE id = ?)
          ''',
          [
            r.contactId,
            r.text,
            r.receivedAt.millisecondsSinceEpoch,
            now,
            r.contactId,
          ],
        );
      }
    });
  }

  Future<List<IncomingReply>> getForContact(int contactId) async {
    final rows = await _db.query(
      'replies',
      where: 'contact_id = ?',
      whereArgs: [contactId],
      orderBy: 'received_at DESC',
    );
    return rows
        .map((m) => IncomingReply(
              contactId: m['contact_id'] as int,
              text: m['text'] as String,
              receivedAt:
                  DateTime.fromMillisecondsSinceEpoch(m['received_at'] as int),
            ))
        .toList();
  }
}