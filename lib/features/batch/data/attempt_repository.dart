import 'dart:math';

import 'package:sqflite/sqflite.dart';

enum AttemptStatus {
  pending('pending'),
  sending('sending'),
  sent('sent'),
  failed('failed'),
  unconfirmed('unconfirmed');

  const AttemptStatus(this.dbValue);
  final String dbValue;

  static AttemptStatus fromDb(String value) =>
      values.firstWhere((s) => s.dbValue == value);
}

/// Why a contact should not simply be sent to again.
enum AttemptBlock {
  /// A send for this contact is still pending or running.
  inProgress,

  /// An earlier attempt could not be confirmed: the message may have been sent.
  unconfirmed,
}

class AttemptRepository {
  AttemptRepository(this._db);

  final Database _db;

  int get _now => DateTime.now().millisecondsSinceEpoch;

  Future<int> startBatch({int? templateId}) => _db.insert('send_batches', {
        'template_id': templateId,
        'status': 'running',
        'created_at': _now,
      });

  /// Closes a batch once. Calling it again (a duplicated event) changes nothing.
  Future<void> finishBatch(int batchId, {required bool stopped}) => _db.update(
        'send_batches',
        {'status': stopped ? 'stopped' : 'finished', 'finished_at': _now},
        where: "id = ? AND status = 'running'",
        whereArgs: [batchId],
      );

  Future<List<int>> runningBatchIds() async {
    final rows = await _db.query(
      'send_batches',
      columns: ['id'],
      where: "status = 'running'",
    );
    return rows.map((r) => r['id'] as int).toList();
  }

  /// Creates one "pending" attempt per contact. [message] is the FINAL text
  /// (placeholders already replaced) so we keep exactly what was sent.
  Future<List<int>> createAttempts({
    required int batchId,
    int? templateId,
    required List<({int contactId, String message})> items,
  }) {
    return _db.transaction((txn) async {
      final ids = <int>[];
      for (final item in items) {
        ids.add(await txn.insert('send_attempts', {
          'batch_id': batchId,
          'contact_id': item.contactId,
          'template_id': templateId,
          'message_text': item.message,
          'status': 'pending',
          'created_at': _now,
        }));
      }
      return ids;
    });
  }

  Future<void> markSending(int attemptId) => _db.update(
        'send_attempts',
        {'status': 'sending'},
        where: "id = ? AND status = 'pending'",
        whereArgs: [attemptId],
      );

  /// Records the outcome of one attempt and updates the contact.
  ///
  /// Rules:
  ///  - sent        -> contact becomes "contacted".
  ///  - failed      -> contact becomes "contact_failed" ONLY if it was never
  ///                   contacted. A contact already "contacted" stays so.
  ///  - unconfirmed -> the contact is NOT changed (we are not sure).
  /// A result for an attempt that is already finished is ignored, so a
  /// duplicated event can never flip a result.
  Future<void> recordResult(
    int attemptId,
    AttemptStatus status, {
    String? reason,
  }) async {
    assert(status == AttemptStatus.sent ||
        status == AttemptStatus.failed ||
        status == AttemptStatus.unconfirmed);

    await _db.transaction((txn) async {
      final rows = await txn.query(
        'send_attempts',
        columns: ['contact_id', 'template_id'],
        where: 'id = ?',
        whereArgs: [attemptId],
      );
      if (rows.isEmpty) throw StateError('Attempt $attemptId not found');
      final contactId = rows.first['contact_id'] as int;
      final templateId = rows.first['template_id'] as int?;

      final changed = await txn.update(
        'send_attempts',
        {'status': status.dbValue, 'reason': reason, 'finished_at': _now},
        where: "id = ? AND status IN ('pending', 'sending')",
        whereArgs: [attemptId],
      );
      if (changed == 0) return; // already finished: ignore

      if (status == AttemptStatus.sent) {
        await txn.update(
          'contacts',
          {
            'status': 'contacted',
            'last_contacted_at': _now,
            'last_template_id': templateId,
          },
          where: 'id = ?',
          whereArgs: [contactId],
        );
      } else if (status == AttemptStatus.failed) {
        await txn.update(
          'contacts',
          {'status': 'contact_failed'},
          where: "id = ? AND status = 'not_contacted'",
          whereArgs: [contactId],
        );
      }
    });
  }

  /// Call when nothing is running natively. If the app died while sending, we
  /// do not know if the message left the phone, so we mark it "unconfirmed"
  /// for manual review instead of ever re-sending automatically.
  Future<int> markInterruptedAsUnconfirmed() => _db.update(
        'send_attempts',
        {
          'status': 'unconfirmed',
          'reason': 'interrupted',
          'finished_at': _now,
        },
        where: "status = 'sending'",
      );

  /// Removes the messages of a batch that never started. The contacts are not
  /// touched: they stay exactly as they were.
  Future<int> discardPending(int batchId) => _db.delete(
        'send_attempts',
        where: "batch_id = ? AND status = 'pending'",
        whereArgs: [batchId],
      );

  /// Undo for a batch that could not even start (nothing was sent).
  Future<void> abandonBatch(int batchId) async {
    await _db.transaction((txn) async {
      await txn.delete(
        'send_attempts',
        where: "batch_id = ? AND status = 'pending'",
        whereArgs: [batchId],
      );
      await txn.delete('send_batches', where: 'id = ?', whereArgs: [batchId]);
    });
  }

  /// How many attempts of a batch are in each status (every status is present).
  Future<Map<AttemptStatus, int>> countsForBatch(int batchId) async {
    final rows = await _db.rawQuery(
      'SELECT status, COUNT(*) AS n FROM send_attempts '
      'WHERE batch_id = ? GROUP BY status',
      [batchId],
    );
    final result = {for (final s in AttemptStatus.values) s: 0};
    for (final r in rows) {
      result[AttemptStatus.fromDb(r['status'] as String)] = r['n'] as int;
    }
    return result;
  }

  /// For each of these contacts that has an open attempt: why it is blocked.
  Future<Map<int, AttemptBlock>> blockers(Iterable<int> contactIds) async {
    final list = contactIds.toSet().toList();
    final result = <int, AttemptBlock>{};
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, min(i + 500, list.length));
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = await _db.rawQuery(
        'SELECT contact_id, status FROM send_attempts '
        "WHERE contact_id IN ($marks) "
        "AND status IN ('pending', 'sending', 'unconfirmed')",
        chunk,
      );
      for (final r in rows) {
        final id = r['contact_id'] as int;
        if (r['status'] == 'unconfirmed') {
          result.putIfAbsent(id, () => AttemptBlock.unconfirmed);
        } else {
          result[id] = AttemptBlock.inProgress;
        }
      }
    }
    return result;
  }
}