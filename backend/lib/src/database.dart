import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

class FoodAidDatabase {
  FoodAidDatabase._(this.db, this.filePath);

  final Database db;
  final String filePath;

  factory FoodAidDatabase.open({String? filePath}) {
    var root = Directory.current.path;
    if (!File(p.join(root, 'database', 'schema.sql')).existsSync()) {
      root = p.dirname(root);
    }
    final resolvedPath =
        filePath ?? p.join(root, 'backend', 'data', 'food_aid.sqlite');
    Directory(p.dirname(resolvedPath)).createSync(recursive: true);
    final schemaPath = p.join(root, 'database', 'schema.sql');
    if (!File(schemaPath).existsSync()) {
      throw StateError(
        'Could not locate the Food Aid database schema at $schemaPath',
      );
    }

    final db = sqlite3.open(resolvedPath);
    db.execute('PRAGMA foreign_keys = ON;');
    db.execute('PRAGMA journal_mode = WAL;');
    db.execute(File(schemaPath).readAsStringSync());
    _ensureColumn(db, 'users', 'is_active', 'INTEGER NOT NULL DEFAULT 1');
    _ensureColumn(
      db,
      'emergency_requests',
      'food_type',
      "TEXT NOT NULL DEFAULT 'any'",
    );
    _ensureColumn(db, 'notifications', 'emergency_request_id', 'TEXT');
    _ensureColumn(db, 'donations', 'delivery_at', 'TEXT');
    _ensureColumn(
      db,
      'donations',
      'selection_mode',
      "TEXT NOT NULL DEFAULT 'donor'",
    );
    db.execute('''CREATE TABLE IF NOT EXISTS donation_ngo_rejections (
      donation_id TEXT NOT NULL REFERENCES donations(id) ON DELETE CASCADE,
      ngo_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      reason TEXT NOT NULL DEFAULT '',
      rejected_at TEXT NOT NULL,
      PRIMARY KEY (donation_id, ngo_id)
    )''');
    return FoodAidDatabase._(db, resolvedPath);
  }

  static void _ensureColumn(
    Database db,
    String table,
    String column,
    String declaration,
  ) {
    final columns = db
        .select('PRAGMA table_info($table)')
        .map((row) => row['name']);
    if (!columns.contains(column)) {
      db.execute('ALTER TABLE $table ADD COLUMN $column $declaration');
    }
  }

  List<Map<String, Object?>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) {
    return db
        .select(sql, parameters)
        .map((row) => Map<String, Object?>.from(row))
        .toList();
  }

  Map<String, Object?>? first(
    String sql, [
    List<Object?> parameters = const [],
  ]) {
    final rows = select(sql, parameters);
    return rows.isEmpty ? null : rows.first;
  }

  void execute(String sql, [List<Object?> parameters = const []]) {
    db.execute(sql, parameters);
  }

  void transaction(void Function() action) {
    db.execute('BEGIN IMMEDIATE');
    try {
      action();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void close() => db.close();
}
