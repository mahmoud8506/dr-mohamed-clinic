import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../models.dart';

/// One local SQLite database (`clinic.db`): the platform SQLite file on the
/// phone, and the same SQLite compiled to WebAssembly in the browser. The
/// repository talks only to this, so a Turso-backed remote store can be added
/// beside it later without touching the screens.
class Db {
  static Database? _db;
  static const dbName = 'clinic.db';
  static const schemaVersion = 8;
  static const salt = 'abdelhafez-clinic-v1';

  static String hashPass(String pass) => sha256.convert(utf8.encode('$salt|$pass')).toString();

  /// Closing is what lets a restored file take the place of the live one: the
  /// handle must be gone before the file is replaced.
  static Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null) await db.close();
  }

  static Future<Database> open() async {
    final existing = _db;
    if (existing != null) return existing;

    final Database db;
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
      db = await databaseFactory.openDatabase(
        dbName,
        options: OpenDatabaseOptions(version: schemaVersion, onCreate: _create, onUpgrade: _upgrade),
      );
    } else {
      final dir = await getDatabasesPath();
      db = await openDatabase(p.join(dir, dbName),
          version: schemaVersion, onCreate: _create, onUpgrade: _upgrade);
    }
    _db = db;
    return db;
  }

  /// v2 adds what the doctor's visit sheet needs: financial additions on a
  /// visit, the moment a patient was marked as arrived, and a login username
  /// on a patient record. v3 gives every patient a file number. v6 stores a
  /// patient's password in a form the clinic can read back and send to her.
  static Future<void> _upgrade(Database db, int from, int to) async {
    if (from < 2) {
      await db.execute('ALTER TABLE bookings ADD COLUMN additions INTEGER DEFAULT 0');
      await db.execute('ALTER TABLE bookings ADD COLUMN arrived_at TEXT');
      await db.execute('ALTER TABLE patients ADD COLUMN username TEXT');
    }
    if (from < 3) {
      await db.execute('ALTER TABLE patients ADD COLUMN file_no INTEGER');
      await _backfillFileNos(db);
    }
    if (from < 4) {
      await db.execute('ALTER TABLE bookings ADD COLUMN visit_note TEXT');
      await db.execute(_bookingLogTable);
    }
    if (from < 5) {
      await db.execute('ALTER TABLE bookings ADD COLUMN queue_pos INTEGER');
    }
    if (from < 6) {
      await db.execute('ALTER TABLE patients ADD COLUMN pass_text TEXT');
    }
    if (from < 8) {
      await db.execute(_backupsTable);
    }
    if (from < 7) {
      // Her age, recorded when she registers on the patient web page. The app
      // carries it for the shared copy; it does not use it on any screen.
      await db.execute('ALTER TABLE patients ADD COLUMN age INTEGER');
    }
  }

  /// Every patient the clinic has ever seen gets a file number: first the
  /// records that already exist, in the order they were created, then a record
  /// for each phone that only exists on a booking, in the order of its first
  /// booking. Numbers are handed out once and never reused.
  static Future<void> _backfillFileNos(Database db) async {
    var n = 0;
    final seen = <String>{};
    final rows = await db.query('patients', orderBy: 'created_at ASC, id ASC');
    for (final r in rows) {
      n++;
      final phone = (r['phone'] ?? '') as String;
      if (phone.isNotEmpty) seen.add(phone);
      await db.update('patients', {'file_no': n}, where: 'id = ?', whereArgs: [r['id']]);
    }
    final bookings = await db.query('bookings', orderBy: 'created_at ASC, id ASC');
    for (final b in bookings) {
      final phone = normalizePhone(((b['patient_phone'] ?? '') as String));
      if (phone.isEmpty || seen.contains(phone)) continue;
      seen.add(phone);
      n++;
      final now = nowIso();
      await db.insert('patients', {
        'id': newId('pt'),
        'name': ((b['patient_name'] ?? '') as String).trim(),
        'phone': phone,
        'pass_text': '',
        'pass_hash': '',
        'file_no': n,
        'created_at': (b['created_at'] ?? now) as String,
        'updated_at': now,
        'deleted': 0,
      });
    }
    await db.insert(
      'settings',
      {'key': 'next_file_no', 'value': '${n + 1}', 'updated_at': nowIso(), 'deleted': 0},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<void> _create(Database db, int version) async {
    final batch = db.batch();
    for (final sql in schema) {
      batch.execute(sql);
    }
    await batch.commit(noResult: true);
    await _seed(db);
  }

  static Future<void> _seed(Database db) async {
    final now = nowIso();
    final types = <List<Object?>>[
      ['vt-kashf', 'كشف', 20, null, 1],
      ['vt-eada', 'إعادة', 15, null, 2],
      ['vt-haml', 'متابعة حمل', 20, null, 3],
      ['vt-tabwid', 'متابعة تبويض', 20, null, 4],
    ];
    for (final t in types) {
      await db.insert('visit_types', {
        'id': t[0],
        'name': t[1],
        'duration_min': t[2],
        'price': t[3],
        'sort': t[4],
        'active': 1,
        'updated_at': now,
        'deleted': 0,
      });
    }
    final clinic = ClinicInfo();
    final schedule = WorkingSchedule();
    await db.insert('settings', {'key': 'clinic', 'value': jsonEncode(clinic.toJson()), 'updated_at': now, 'deleted': 0});
    await db.insert('settings', {'key': 'schedule', 'value': jsonEncode(schedule.toJson()), 'updated_at': now, 'deleted': 0});
    await db.insert('settings', {'key': 'doctor_pass', 'value': hashPass('1234'), 'updated_at': now, 'deleted': 0});
  }

  /// Who changed which booking, and when. Append-only.
  static const String _bookingLogTable = '''CREATE TABLE booking_log (
      id TEXT PRIMARY KEY,
      booking_id TEXT,
      patient_name TEXT,
      action TEXT,
      detail TEXT,
      actor TEXT,
      at TEXT
    )''';

  /// The clinic's own daily copy of everything, the way a WhatsApp backup works:
  /// it is made without anyone asking, kept for thirty days, and put back in one
  /// tap. The payload is the whole clinic as JSON, so a restore never depends on
  /// a file the phone lost.
  static const String _backupsTable = '''CREATE TABLE backups (
      id TEXT PRIMARY KEY,
      at TEXT,
      size INTEGER DEFAULT 0,
      counts TEXT,
      payload TEXT,
      auto INTEGER DEFAULT 0
    )''';

  static const List<String> schema = [
    _bookingLogTable,
    _backupsTable,
    '''CREATE TABLE settings (
      key TEXT PRIMARY KEY,
      value TEXT,
      updated_at TEXT,
      deleted INTEGER DEFAULT 0
    )''',
    '''CREATE TABLE visit_types (
      id TEXT PRIMARY KEY,
      name TEXT,
      duration_min INTEGER,
      price INTEGER,
      sort INTEGER,
      active INTEGER DEFAULT 1,
      updated_at TEXT,
      deleted INTEGER DEFAULT 0
    )''',
    '''CREATE TABLE patients (
      id TEXT PRIMARY KEY,
      name TEXT,
      phone TEXT,
      pass_text TEXT,
      pass_hash TEXT,
      age INTEGER,
      username TEXT,
      file_no INTEGER,
      created_at TEXT,
      updated_at TEXT,
      deleted INTEGER DEFAULT 0
    )''',
    '''CREATE TABLE bookings (
      id TEXT PRIMARY KEY,
      ref TEXT,
      patient_id TEXT,
      patient_name TEXT,
      patient_phone TEXT,
      visit_type_id TEXT,
      visit_type_name TEXT,
      day TEXT,
      time TEXT,
      duration_min INTEGER,
      price INTEGER,
      status TEXT,
      note TEXT,
      doctor_note TEXT,
      rating INTEGER,
      proposed_day TEXT,
      proposed_time TEXT,
      additions INTEGER DEFAULT 0,
      arrived_at TEXT,
      visit_note TEXT,
      queue_pos INTEGER,
      created_at TEXT,
      updated_at TEXT,
      deleted INTEGER DEFAULT 0
    )''',
    '''CREATE TABLE notifications (
      id TEXT PRIMARY KEY,
      audience TEXT,
      phone TEXT,
      booking_id TEXT,
      kind TEXT,
      title TEXT,
      body TEXT,
      show_at TEXT,
      created_at TEXT,
      is_read INTEGER DEFAULT 0,
      updated_at TEXT,
      deleted INTEGER DEFAULT 0
    )''',
    'CREATE INDEX idx_bookings_day ON bookings(day)',
    'CREATE INDEX idx_bookings_phone ON bookings(patient_phone)',
    'CREATE INDEX idx_notif_phone ON notifications(phone)',
  ];
}
