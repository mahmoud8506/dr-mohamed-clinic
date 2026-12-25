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
