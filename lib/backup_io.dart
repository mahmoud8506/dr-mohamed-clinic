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
