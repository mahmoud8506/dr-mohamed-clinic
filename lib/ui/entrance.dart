import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app.dart';
import '../theme.dart';
import 'common.dart';

/// The code that goes on the clinic door: she points her camera at it, the app
/// opens on her phone, and from there she books or says she has arrived.
class EntranceQrPage extends StatefulWidget {
  const EntranceQrPage({super.key});

  @override
  State<EntranceQrPage> createState() => _EntranceQrPageState();
}

class _EntranceQrPageState extends State<EntranceQrPage> {
  final GlobalKey _qrKey = GlobalKey();
  bool _busy = false;

  String get _url => App.repo.clinic.appUrl.trim().isEmpty
      ? 'https://mahmoud8506.github.io/dr-mohamed-clinic/'
      : App.repo.clinic.appUrl.trim();

  /// The code as it is on screen, captured as a picture - the same pixels he
  /// sees, so the printed sheet cannot differ from the display.
  Future<Uint8List?> _qrPng() async {
    final boundary = _qrKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  Future<void> _print() async {
    setState(() => _busy = true);
    try {
      final qr = await _qrPng();
      if (qr == null) {
        if (mounted) showToast(context, 'تعذر تجهيز الكود للطباعة');
        return;
      }
      final bytes = await _buildPdf(qr);
      await Printing.layoutPdf(onLayout: (format) => bytes);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Uint8List> _buildPdf(Uint8List qr) async {
    final c = App.repo.clinic;
    final data = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Cairo-Bold.ttf');
    final font = pw.Font.ttf(data);
    final bold = pw.Font.ttf(boldData);
    pw.ImageProvider? logo;
    try {
      final l = await rootBundle.load('assets/icon/logo_mark.png');
      logo = pw.MemoryImage(l.buffer.asUint8List());
    } catch (_) {
      logo = null;
    }
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (logo != null) pw.Image(logo, height: 70),
            pw.SizedBox(height: 10),
            pw.Text(c.name, textDirection: pw.TextDirection.rtl, style: pw.TextStyle(font: bold, fontSize: 26)),
            pw.SizedBox(height: 4),
            pw.Text(c.doctor, textDirection: pw.TextDirection.rtl, style: pw.TextStyle(font: font, fontSize: 15)),
            pw.SizedBox(height: 22),
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: const PdfColor.fromInt(0xFF14603F), width: 2),
              ),
              child: pw.Image(pw.MemoryImage(qr), width: 300, height: 300),
            ),
            pw.SizedBox(height: 20),
            pw.Text('امسحي الكود بكاميرا الموبايل',
                textDirection: pw.TextDirection.rtl, style: pw.TextStyle(font: bold, fontSize: 20)),
            pw.SizedBox(height: 8),
            pw.Text('تحجزي ميعادك، أو تسجلي وصولك لو انتي في العيادة.',
                textDirection: pw.TextDirection.rtl, style: pw.TextStyle(font: font, fontSize: 14)),
            pw.Spacer(),
            pw.Text(c.address,
                textDirection: pw.TextDirection.rtl,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: font, fontSize: 11, color: const PdfColor.fromInt(0xFF7C857D))),
          ],
        ),
      ),
    );
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'كود الدخول للعيادة',
      subtitle: 'يتعلق عند الباب - المريضة تمسحه بكاميرا الموبايل',
      onBack: () => Navigator.pop(context),
      maxWidth: 720,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardBox(
            child: Column(
              children: [
                RepaintBoundary(
                  key: _qrKey,
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(10),
                    child: QrImageView(
                      data: _url,
                      size: 240,
                      gapless: true,
                      backgroundColor: Colors.white,
                      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Pal.green),
                      dataModuleStyle:
                          const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Pal.green),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text('امسحي الكود بكاميرا الموبايل', style: Txt.h3, textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text('تقدر تحجزي ميعادك، أو تسجلي وصولك لو انتي في العيادة.', style: Txt.small, textAlign: TextAlign.center),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Pal.creamDeep, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      const Icon(Icons.link_rounded, size: 16, color: Pal.muted),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_url, style: Txt.tiny, textDirection: TextDirection.ltr)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: _busy ? 'جاري التحضير...' : 'طباعة الكود',
            icon: Icons.print_outlined,
            onTap: _busy ? null : _print,
          ),
          const SizedBox(height: 10),
          GhostButton(
            label: 'تغيير رابط التطبيق',
            icon: Icons.edit_outlined,
            onTap: () async {
              final ctrl = TextEditingController(text: _url);
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  title: Text('رابط التطبيق', style: Txt.h3),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('الرابط اللي الكود بيفتحه. غيّره لما يبقى للعيادة دومين أو استضافة نهائية.', style: Txt.small),
                      const SizedBox(height: 12),
                      AppInput(controller: ctrl, hint: 'https://...'),
                    ],
                  ),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo', color: Pal.muted))),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('حفظ',
                            style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700))),
                  ],
                ),
              );
              if (ok != true) return;
              final c = repo.clinic..appUrl = ctrl.text.trim();
              await repo.saveClinic(c);
              if (!context.mounted) return;
              setState(() {});
              showToast(context, 'تم حفظ الرابط');
            },
          ),
          const SizedBox(height: 18),
          CardBox(
            color: Pal.greenSoft,
            border: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline_rounded, size: 18, color: Pal.green),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'الكود بيفتح نسخة الويب من التطبيق. المريضة تسجل دخولها برقم موبايلها، أو تدخل كزائرة وتحجز. '
                    'ولو هي في العيادة، من نفس الصفحة تسجل وصولها فيظهر دورها على شاشة الاستقبال.',
                    style: Txt.small,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
