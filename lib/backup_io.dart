import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Phone: write a PNG somewhere the share sheet can reach.
Future<String?> writeBytesFile(String name, List<int> bytes) async {
  final dir = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final out = p.join(dir.path, '$name-$stamp.png');
  await File(out).writeAsBytes(bytes, flush: true);
  return out;
}

/// Phone: write a CSV file somewhere the share sheet can reach.
Future<String?> writeTextFile(String name, String content) async {
  final dir = await getTemporaryDirectory();
  final stamp = DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', '');
  final out = p.join(dir.path, '$name-$stamp.csv');
  await File(out).writeAsString(content, flush: true);
  return out;
}

/// Phone: copy the database file somewhere the share sheet can reach.
Future<String?> copyDatabaseFile(String dbName) async {
  final dir = await getDatabasesPath();
  final src = File(p.join(dir, dbName));
  if (!await src.exists()) return null;
  final stamp = DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', '');
  final out = p.join((await getTemporaryDirectory()).path, 'clinic-backup-$stamp.db');
  await src.copy(out);
  return out;
}

/// A restored file can replace the live database on the phone only.
bool get supportsImport => true;

/// A real SQLite file begins with this exact header, and nothing else does.
const _sqliteHeader = 'SQLite format 3';

Future<bool> isSqliteFile(String path) async {
  final f = File(path);
  if (!await f.exists()) return false;
  final raf = await f.open();
  try {
    final head = await raf.read(16);
    if (head.length < 15) return false;
    return String.fromCharCodes(head).startsWith(_sqliteHeader);
  } finally {
    await raf.close();
  }
}

/// Copy the picked file next to the live database, so the swap at the end is a
/// rename inside one folder and never a half-written database.
Future<String?> stageDatabaseCopy(String sourcePath, String dbName) async {
  try {
    final src = File(sourcePath);
    if (!await src.exists()) return null;
    final dir = await getDatabasesPath();
    final dest = p.join(dir, 'import-${DateTime.now().millisecondsSinceEpoch}.db');
    await src.copy(dest);
    return dest;
  } catch (_) {
    return null;
  }
}

/// Put the staged file in place, keeping the old database beside it until the
/// caller has opened the new one. Returns the kept file, or null on failure.
Future<String?> swapDatabaseIn(String stagedPath, String dbName) async {
  try {
    final dir = await getDatabasesPath();
    final live = p.join(dir, dbName);
    final kept = '$live.old';
    final old = File(kept);
    if (await old.exists()) await old.delete();
    final liveFile = File(live);
    if (await liveFile.exists()) await liveFile.rename(kept);
    await File(stagedPath).rename(live);
    return kept;
  } catch (_) {
    return null;
  }
}

/// Undo a swap: the kept file goes back as the live database.
Future<void> restorePreviousDatabase(String dbName) async {
  try {
    final dir = await getDatabasesPath();
    final live = p.join(dir, dbName);
    final kept = File('$live.old');
    final liveFile = File(live);
    if (await liveFile.exists()) await liveFile.delete();
    if (await kept.exists()) await kept.rename(live);
  } catch (_) {}
}

/// The restore worked: the old file is no longer needed.
Future<void> dropPreviousDatabase(String dbName) async {
  try {
    final dir = await getDatabasesPath();
    final kept = File(p.join(dir, '$dbName.old'));
    if (await kept.exists()) await kept.delete();
  } catch (_) {}
}

Future<void> deleteFile(String path) async {
  try {
    final f = File(path);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}

/// Phone: a PDF written where the share sheet can reach it.
Future<String?> writePdfFile(String name, List<int> bytes) async {
  final dir = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final out = p.join(dir.path, '$name-$stamp.pdf');
  await File(out).writeAsBytes(bytes, flush: true);
  return out;
}
