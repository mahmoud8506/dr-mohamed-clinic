import 'dart:convert';
import 'dart:html' as html;

/// The browser has no database file to copy: the data lives in the page's own
/// storage. Exporting a backup is a phone feature.
Future<String?> copyDatabaseFile(String dbName) async => null;

/// In the browser an export is a download, so the file reaches the machine
/// without a share sheet. Returns the marker the screen looks for.
Future<String?> writeTextFile(String name, String content) async {
  final bytes = utf8.encode(content);
  final blob = html.Blob([bytes], 'text/csv;charset=utf-8');
  final url = html.Url.createObjectUrlFromBlob(blob);
  final a = html.AnchorElement(href: url)..download = '$name.csv';
  a.click();
  html.Url.revokeObjectUrl(url);
  return 'download';
}

/// In the browser the image is a download: the page cannot hand a file to
/// WhatsApp, so the picture is saved and the message opens beside it.
Future<String?> writeBytesFile(String name, List<int> bytes) async {
  final blob = html.Blob([bytes], 'image/png');
  final url = html.Url.createObjectUrlFromBlob(blob);
  final a = html.AnchorElement(href: url)..download = '$name.png';
  a.click();
  html.Url.revokeObjectUrl(url);
  return 'download';
}

/// In the browser there is no database file to replace: the data lives in the
/// page's own storage, so a restore is a phone feature.
bool get supportsImport => false;

Future<bool> isSqliteFile(String path) async => false;

Future<String?> stageDatabaseCopy(String sourcePath, String dbName) async => null;

Future<String?> swapDatabaseIn(String stagedPath, String dbName) async => null;

Future<void> restorePreviousDatabase(String dbName) async {}

Future<void> dropPreviousDatabase(String dbName) async {}

Future<void> deleteFile(String path) async {}

/// In the browser a PDF is a download, and the browser's own viewer prints it.
Future<String?> writePdfFile(String name, List<int> bytes) async {
  final blob = html.Blob([bytes], 'application/pdf');
  final url = html.Url.createObjectUrlFromBlob(blob);
  final a = html.AnchorElement(href: url)..download = '$name.pdf';
  a.click();
  html.Url.revokeObjectUrl(url);
  return 'download';
}
