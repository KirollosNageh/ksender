import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'schema.dart';

class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  /// SQL to run when upgrading TO a given version.
  /// Example for the future:
  ///   2: ['ALTER TABLE contacts ADD COLUMN email TEXT'],
  static const Map<int, List<String>> migrations = {};

  /// Pass [path] only in tests (use inMemoryDatabasePath).
  static Future<AppDatabase> open({String? path}) async {
    final dbPath = path ?? p.join(await getDatabasesPath(), 'leads.db');
    final db = await openDatabase(
      dbPath,
      version: Schema.version,
      onConfigure: (db) async {
        // SQLite ignores foreign keys unless you turn them on every time.
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        for (final sql in Schema.createStatements) {
          await db.execute(sql);
        }
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        for (var v = oldVersion + 1; v <= newVersion; v++) {
          for (final sql in migrations[v] ?? const <String>[]) {
            await db.execute(sql);
          }
        }
      },
    );
    return AppDatabase._(db);
  }

  Future<void> close() => db.close();
}