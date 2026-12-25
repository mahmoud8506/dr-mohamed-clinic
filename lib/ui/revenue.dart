import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';

/// Clinic revenue for a day, a month, or any range the doctor picks, with a
/// PDF statement he can share. Doctor-side only.
class RevenuePage extends StatefulWidget {
  const RevenuePage({super.key});

  @override
  State<RevenuePage> createState() => _RevenuePageState();
}

class _RevenuePageState extends State<RevenuePage> {
  DateTime _from = DateTime.now();
  DateTime _to = DateTime.now();
  String _label = 'اليوم';
  bool _busy = false;

  void _setToday() => setState(() {
        _from = DateTime.now();
        _to = DateTime.now();
        _label = 'اليوم';
      });

  void _setMonth() => setState(() {
        final now = DateTime.now();
        _from = DateTime(now.year, now.month, 1);
        _to = DateTime(now.year, now.month + 1, 0);
        _label = 'هذا الشهر';
      });

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: _from, end: _to),
      locale: const Locale('ar'),
    );
    if (picked == null) return;
    setState(() {
      _from = picked.start;
      _to = picked.end;
      _label = 'فترة محددة';
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final rows = repo.revenueBetween(dayKey(_from), dayKey(_to));
    final total = rows.fold<int>(0, (s, b) => s + b.total);
    final byType = <String, int>{};
    final byTypeCount = <String, int>{};
    for (final b in rows) {
      byType[b.visitTypeName] = (byType[b.visitTypeName] ?? 0) + b.total;
      byTypeCount[b.visitTypeName] = (byTypeCount[b.visitTypeName] ?? 0) + 1;
    }

    // This month against the one before it, always - whatever range is on
    // screen above, so the doctor sees the trend without picking dates.
    final now = DateTime.now();
    final thisMonth = repo.revenueBetween(dayKey(DateTime(now.year, now.month, 1)), dayKey(DateTime(now.year, now.month + 1, 0)));
    final lastMonth = repo.revenueBetween(dayKey(DateTime(now.year, now.month - 1, 1)), dayKey(DateTime(now.year, now.month, 0)));
    final thisTotal = thisMonth.fold<int>(0, (s, b) => s + b.total);
    final lastTotal = lastMonth.fold<int>(0, (s, b) => s + b.total);
    final diff = thisTotal - lastTotal;
    final pct = lastTotal == 0 ? null : (diff * 100 / lastTotal).round();

    return ScreenFrame(
      title: 'إيراد العيادة',
      subtitle: '${dayLabel(_from)} - ${dayLabel(_to)}',
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardBox(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.trending_up_rounded, size: 18, color: Pal.green),
                    const SizedBox(width: 8),
                    Text('مقارنة الشهرين', style: Txt.h3),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${monthAr[now.month - 1]} (الشهر الحالي)', style: Txt.tiny),
                          const SizedBox(height: 2),
                          Text('${arNum(thisTotal)} ج.م',
                              style: const TextStyle(
                                  fontFamily: 'Cairo', fontSize: 20, fontWeight: FontWeight.w700, color: Pal.green)),
                          Text('${arNum(thisMonth.length)} زيارة', style: Txt.tiny),
                        ],
                      ),
                    ),
                    Container(width: 1, height: 46, color: Pal.line),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${monthAr[now.month == 1 ? 11 : now.month - 2]} (الشهر اللي فات)', style: Txt.tiny),
                          const SizedBox(height: 2),
                          Text('${arNum(lastTotal)} ج.م',
                              style: const TextStyle(
                                  fontFamily: 'Cairo', fontSize: 20, fontWeight: FontWeight.w700, color: Pal.ink)),
                          Text('${arNum(lastMonth.length)} زيارة', style: Txt.tiny),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: diff >= 0 ? Pal.greenSoft : Pal.redSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(diff >= 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                          size: 16, color: diff >= 0 ? Pal.green : Pal.red),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          lastTotal == 0 && thisTotal == 0
                              ? 'مفيش إيراد مسجل في الشهرين'
                              : pct == null
                                  ? 'أول شهر فيه إيراد مسجل'
                                  : diff == 0
                                      ? 'زي الشهر اللي فات بالظبط'
                                      : '${diff >= 0 ? 'زيادة' : 'نقص'} ${arNum(diff.abs())} ج.م (${arNum(pct.abs())}%) عن الشهر اللي فات',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: diff >= 0 ? Pal.green : Pal.red),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                    label: 'اليوم', height: 40, onTap: _setToday, color: _label == 'اليوم' ? Pal.green : Pal.muted),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                    label: 'هذا الشهر', height: 40, onTap: _setMonth, color: _label == 'هذا الشهر' ? Pal.green : Pal.muted),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                    label: 'فترة', height: 40, onTap: _pickRange, color: _label == 'فترة محددة' ? Pal.green : Pal.muted),
              ),
            ],
          ),
          const SizedBox(height: 16),
          CardBox(
            color: Pal.green,
            border: false,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('إجمالي الإيراد',
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: Colors.white.withValues(alpha: 0.85))),
                const SizedBox(height: 6),
                Text('${arNum(total)} ج.م',
                    style: const TextStyle(
                        fontFamily: 'Cairo', fontSize: 28, fontWeight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 4),
                Text('${arNum(rows.length)} زيارة مكتملة',
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: Colors.white.withValues(alpha: 0.85))),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (byType.isNotEmpty) ...[
            Text('حسب نوع الزيارة', style: Txt.h3),
            const SizedBox(height: 8),
            for (final e in byType.entries) ...[
              CardBox(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Expanded(child: Text(e.key, style: Txt.body)),
                    Text('${arNum(byTypeCount[e.key] ?? 0)} زيارة', style: Txt.tiny),
                    const SizedBox(width: 12),
                    Text('${arNum(e.value)} ج.م',
                        style: const TextStyle(
                            fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.w700, color: Pal.green)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 8),
          ],
          PrimaryButton(
            label: _busy ? 'جاري التحضير...' : 'تصدير PDF',
            icon: Icons.picture_as_pdf_outlined,
            onTap: _busy || rows.isEmpty
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      final bytes = await _buildPdf(rows, total, byType, byTypeCount);
                      await Printing.sharePdf(
                        bytes: bytes,
                        filename: 'clinic-revenue-${dayKey(_from)}-${dayKey(_to)}.pdf',
                      );
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
          ),
          if (rows.isEmpty) ...[
            const SizedBox(height: 12),
            Text('مفيش زيارات مكتملة في الفترة دي. الإيراد بيتحسب من الزيارات اللي اتسجلت «تمت الزيارة».',
                style: Txt.small),
          ],
          const SizedBox(height: 18),
          if (rows.isNotEmpty) ...[
            Text('الزيارات', style: Txt.h3),
            const SizedBox(height: 8),
            for (final b in rows) ...[
              CardBox(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(b.patientName, style: Txt.h3),
                          const SizedBox(height: 2),
                          Text('${dayLabel(parseDay(b.day))} - ${timeLabel(b.time)}', style: Txt.tiny),
                          Text('${b.visitTypeName}${b.additions > 0 ? ' + إضافات' : ''} - ${b.ref}', style: Txt.tiny),
                        ],
                      ),
                    ),
                    Text(priceLabel(b.price == null ? null : b.total),
                        style: const TextStyle(
                            fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.w700, color: Pal.green)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }

  Future<Uint8List> _buildPdf(
    List<Booking> rows,
    int total,
    Map<String, int> byType,
    Map<String, int> byTypeCount,
  ) async {
    final data = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
    final font = pw.Font.ttf(data);
    final doc = pw.Document();
    final c = App.repo.clinic;
    const rtl = pw.TextDirection.rtl;

    pw.Widget cell(String text, {bool bold = false, double size = 10}) => pw.Text(
          text,
          textDirection: rtl,
          style: pw.TextStyle(
            font: font,
            fontSize: size,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: rtl,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => [
          cell(c.name, bold: true, size: 18),
          pw.SizedBox(height: 4),
          cell('${c.doctor} - ${c.title2}', size: 10),
          pw.SizedBox(height: 12),
          cell('تقرير الإيراد: ${dayLabel(_from)} - ${dayLabel(_to)}', bold: true, size: 13),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: const ['اليوم', 'المريضة', 'النوع', 'رقم الحجز', 'المبلغ'],
            data: [
              for (final b in rows)
                [
                  dayLabel(parseDay(b.day)),
                  b.patientName,
                  b.visitTypeName,
                  b.ref,
                  '${arNum(b.total)} ج.م',
                ],
            ],
            headerStyle: pw.TextStyle(font: font, fontSize: 10, fontWeight: pw.FontWeight.bold),
            cellStyle: pw.TextStyle(font: font, fontSize: 9.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerRight,
            headerAlignment: pw.Alignment.centerRight,
          ),
          pw.SizedBox(height: 12),
          cell('عدد الزيارات: ${arNum(rows.length)}', size: 11),
          pw.SizedBox(height: 4),
          for (final e in byType.entries)
            cell('${e.key}: ${arNum(byTypeCount[e.key] ?? 0)} زيارة - ${arNum(e.value)} ج.م', size: 10),
          pw.SizedBox(height: 8),
          cell('الإجمالي: ${arNum(total)} ج.م', bold: true, size: 14),
        ],
      ),
    );
    return Uint8List.fromList(await doc.save());
  }
}
