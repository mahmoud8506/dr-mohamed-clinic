import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// The PDFs the clinic prints, drawn with the same header on every page.
///
/// Nothing here touches Flutter: the fonts, the logo and the values arrive as
/// plain bytes and strings, so the whole page can be built off the main thread
/// with `compute` and the screen never freezes while it is drawn.
///
/// Arabic is laid out by the pdf package itself, which joins the letters and
/// reverses the line. Two rules keep it readable: a label and its value are
/// separate widgets (so a colon never jumps to the wrong side), and a value is
/// set right-to-left only when it holds Arabic - a phone number or a reference
/// stays left-to-right.

const PdfColor _green = PdfColor.fromInt(0xFF14603F);

/// Text that is Arabic joins and reads right to left; Latin and digits do not.
bool _isArabic(String value) => RegExp(r'[\u0600-\u06FF]').hasMatch(value);

class _Fonts {
  _Fonts(Uint8List regular, Uint8List bold)
      : regular = pw.Font.ttf(ByteData.sublistView(regular)),
        bold = pw.Font.ttf(ByteData.sublistView(bold));
  final pw.Font regular;
  final pw.Font bold;

  pw.TextStyle style({bool b = false, double size = 11, PdfColor color = PdfColors.black}) =>
      pw.TextStyle(font: b ? bold : regular, fontSize: size, color: color);

  /// An Arabic line: right to left, aligned to the right edge.
  pw.Widget ar(String text, {bool b = false, double size = 11, PdfColor color = PdfColors.black}) => pw.Text(
        text,
        textDirection: pw.TextDirection.rtl,
        textAlign: pw.TextAlign.right,
        style: style(b: b, size: size, color: color),
      );

  /// «الاسم: مريم» as two widgets, so the colon stays beside its label.
  pw.Widget field(String label, String value, {double size = 11.5}) {
    final arabic = _isArabic(value);
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.start,
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        ar('$label:', size: size),
        pw.SizedBox(width: 6),
        pw.Directionality(
          textDirection: arabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
          child: pw.Text(
            value,
            textDirection: arabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
            style: style(size: size),
          ),
        ),
      ],
    );
  }
}

/// The clinic's letterhead: its own logo, name, titles, address and phones.
pw.Widget _header(_Fonts f, Map<String, Object?> p, {double logoSize = 56}) {
  final logo = p['logo'];
  final phones = [p['phone1'], p['phone2']].where((x) => (x as String? ?? '').trim().isNotEmpty).join(' - ');
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          if (logo is Uint8List)
            pw.Container(
              width: logoSize,
              height: logoSize,
              child: pw.Image(pw.MemoryImage(logo), fit: pw.BoxFit.contain),
            ),
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                f.ar('${p['clinicName'] ?? ''}', b: true, size: 17, color: _green),
                if ('${p['title1'] ?? ''}'.isNotEmpty) f.ar('${p['title1']}', size: 9.5),
                if ('${p['title2'] ?? ''}'.isNotEmpty) f.ar('${p['title2']}', size: 9.5),
                if ('${p['address'] ?? ''}'.isNotEmpty) f.ar('${p['address']}', size: 9),
                if (phones.isNotEmpty) f.ar('تليفون: $phones', size: 9),
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 8),
      pw.Divider(color: _green, thickness: 1.2),
    ],
  );
}

pw.Widget _footer(_Fonts f, Map<String, Object?> p) {
  final wa = '${p['whatsapp'] ?? ''}'.trim();
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Divider(color: PdfColors.grey400, thickness: 0.8),
      pw.SizedBox(height: 4),
      if (wa.isNotEmpty) f.ar('واتساب العيادة: $wa', size: 9.5, color: PdfColors.grey700),
    ],
  );
}

/// One booking, one A4 page: who she is, when she is due, and the QR that takes
/// her to the app where her appointments live.
Future<Uint8List> bookingPdfBytes(Map<String, Object?> p) async {
  final f = _Fonts(p['font'] as Uint8List, p['bold'] as Uint8List);
  final appUrl = '${p['appUrl'] ?? ''}'.trim();
  final doc = pw.Document(title: 'تأكيد موعد', author: '${p['clinicName'] ?? ''}');

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (ctx) => pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _header(f, p),
            pw.SizedBox(height: 14),
            f.ar('تأكيد موعد', b: true, size: 15),
            pw.SizedBox(height: 10),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      f.field('الاسم', '${p['name'] ?? ''}'),
                      f.field('الموبايل', '${p['mobile'] ?? ''}'),
                      if ('${p['fileNo'] ?? ''}'.isNotEmpty) f.field('رقم الملف', '${p['fileNo']}'),
                      f.field('اليوم', '${p['day'] ?? ''}'),
                      f.field('الساعة', '${p['time'] ?? ''}'),
                      f.field('نوع الزيارة', '${p['type'] ?? ''}'),
                      f.field('رقم الحجز', '${p['ref'] ?? ''}'),
                      if ('${p['queue'] ?? ''}'.isNotEmpty) f.field('رقم الدور', '${p['queue']}'),
                      if ('${p['username'] ?? ''}'.isNotEmpty) ...[
                        pw.SizedBox(height: 10),
                        f.ar('بيانات الدخول', b: true, size: 11.5),
                        f.field('اسم المستخدم', '${p['username']}'),
                        pw.SizedBox(height: 2),
                        f.ar('من صفحة «حسابي» تقدر تغيّر كلمة المرور.', size: 9, color: PdfColors.grey700),
                      ],
                    ],
                  ),
                ),
                if (appUrl.isNotEmpty) ...[
                  pw.SizedBox(width: 16),
                  pw.Column(
                    children: [
                      pw.Container(
                        width: 110,
                        height: 110,
                        child: pw.BarcodeWidget(
                          barcode: pw.Barcode.qrCode(),
                          data: appUrl,
                          drawText: false,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      pw.SizedBox(
                        width: 118,
                        child: pw.Text(
                          'امسحي الكود وسجّلي دخولك من التطبيق',
                          textDirection: pw.TextDirection.rtl,
                          textAlign: pw.TextAlign.center,
                          style: f.style(size: 7.5, color: PdfColors.grey700),
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.SizedBox(
                        width: 118,
                        child: pw.Text(
                          'وتتابعي مواعيدك من أي موبايل',
                          textDirection: pw.TextDirection.rtl,
                          textAlign: pw.TextAlign.center,
                          style: f.style(size: 7.5, color: PdfColors.grey700),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
            pw.Spacer(),
            _footer(f, p),
          ],
        ),
      ),
    ),
  );
  return doc.save();
}

/// A day's agenda: the date, then one line per booking in the order they will
/// be seen.
Future<Uint8List> agendaPdfBytes(Map<String, Object?> p) async {
  final f = _Fonts(p['font'] as Uint8List, p['bold'] as Uint8List);
  final rows = (p['rows'] as List<Object?>? ?? const []).cast<Map<String, Object?>>();
  final doc = pw.Document(title: 'أجندة اليوم', author: '${p['clinicName'] ?? ''}');

  pw.Widget cell(String text, {bool b = false, double size = 9.5, pw.Alignment align = pw.Alignment.centerRight}) =>
      pw.Container(
        alignment: align,
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        child: pw.Directionality(
          textDirection: _isArabic(text) ? pw.TextDirection.rtl : pw.TextDirection.ltr,
          child: pw.Text(
            text,
            textDirection: _isArabic(text) ? pw.TextDirection.rtl : pw.TextDirection.ltr,
            style: f.style(b: b, size: size),
          ),
        ),
      );

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (ctx) => pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _header(f, p, logoSize: 48),
            pw.SizedBox(height: 12),
            pw.Row(
              children: [
                f.ar('أجندة اليوم', b: true, size: 15),
                pw.SizedBox(width: 8),
                f.ar('${p['date'] ?? ''}', size: 12, color: PdfColors.grey700),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Table(
              border: pw.TableBorder(
                horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.6),
                bottom: pw.BorderSide(color: PdfColors.grey400, width: 0.8),
                top: pw.BorderSide(color: PdfColors.grey400, width: 0.8),
              ),
              // A table lays its columns out left to right whatever the page
              // direction, so the columns are written in reverse: the time ends
              // up on the right, where an Arabic reader starts.
              columnWidths: const {
                0: pw.FlexColumnWidth(1.5),
                1: pw.FlexColumnWidth(1.6),
                2: pw.FlexColumnWidth(1.8),
                3: pw.FlexColumnWidth(2.6),
                4: pw.FlexColumnWidth(0.8),
                5: pw.FlexColumnWidth(1.1),
              },
              children: [
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    cell('الحالة', b: true),
                    cell('النوع', b: true),
                    cell('الموبايل', b: true),
                    cell('الاسم', b: true),
                    cell('الدور', b: true, align: pw.Alignment.center),
                    cell('الوقت', b: true),
                  ],
                ),
                for (final r in rows)
                  pw.TableRow(
                    children: [
                      cell('${r['status'] ?? ''}'),
                      cell('${r['type'] ?? ''}'),
                      cell('${r['phone'] ?? ''}'),
                      cell('${r['name'] ?? ''}'),
                      cell('${r['queue'] ?? ''}', align: pw.Alignment.center),
                      cell('${r['time'] ?? ''}'),
                    ],
                  ),
              ],
            ),
            if (rows.isEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 14),
                child: f.ar('لا مواعيد في هذا اليوم.', size: 11, color: PdfColors.grey700),
              ),
            pw.Spacer(),
            pw.SizedBox(height: 8),
            f.ar('عدد المواعيد: ${rows.length}', size: 9.5, color: PdfColors.grey700),
            pw.SizedBox(height: 4),
            _footer(f, p),
          ],
        ),
      ),
    ),
  );
  return doc.save();
}
