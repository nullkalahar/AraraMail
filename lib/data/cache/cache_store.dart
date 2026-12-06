import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../jmap/models.dart';

/// Cache local (SQLite): pastas e a primeira página de cada lista, para o app
/// abrir na hora e funcionar sem rede. O servidor continua sendo a fonte da
/// verdade; o cache é sobrescrito a cada sincronização.
class CacheStore {
  Database? _db;

  Future<Database> _open() async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'araramail_cache.db'),
      version: 1,
      onCreate: (db, _) => db.execute('CREATE TABLE kv (k TEXT PRIMARY KEY, v TEXT NOT NULL)'),
    );
    return _db!;
  }

  Future<String?> _get(String k) async {
    final db = await _open();
    final r = await db.query('kv', where: 'k = ?', whereArgs: [k], limit: 1);
    return r.isEmpty ? null : r.first['v'] as String;
  }

  Future<void> _put(String k, String v) async {
    final db = await _open();
    await db.insert('kv', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Mailbox>?> mailboxes() async {
    final s = await _get('mailboxes');
    if (s == null) return null;
    return (jsonDecode(s) as List).map((e) => Mailbox.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> saveMailboxes(List<Mailbox> list) =>
      _put('mailboxes', jsonEncode(list.map((m) => m.toJson()).toList()));

  Future<List<EmailSummary>?> list(String mailboxId) async {
    final s = await _get('list:$mailboxId');
    if (s == null) return null;
    return (jsonDecode(s) as List).map((e) => EmailSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> saveList(String mailboxId, List<EmailSummary> emails) =>
      _put('list:$mailboxId', jsonEncode(emails.take(60).map((e) => e.toJson()).toList()));

  Future<void> clear() async {
    final db = await _open();
    await db.delete('kv');
  }
}
