import 'package:sqflite/sqflite.dart';

import '../domain/message_template.dart';

class TemplateRepository {
  TemplateRepository(this._db);

  final Database _db;

  Future<List<MessageTemplate>> getAll() async {
    final rows = await _db.query('templates', orderBy: 'name COLLATE NOCASE');
    return rows.map(MessageTemplate.fromMap).toList();
  }

  Future<MessageTemplate?> getById(int id) async {
    final rows = await _db.query('templates', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : MessageTemplate.fromMap(rows.first);
  }

  Future<int> create({required String name, required String body}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _db.insert('templates', {
      'name': name.trim(),
      'body': body,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> update(int id, {required String name, required String body}) =>
      _db.update(
        'templates',
        {
          'name': name.trim(),
          'body': body,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id],
      );

  /// Old attempts keep their final message text, so deleting is safe.
  Future<void> delete(int id) =>
      _db.delete('templates', where: 'id = ?', whereArgs: [id]);
}