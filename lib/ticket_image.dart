import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'models.dart';
import 'theme.dart';

/// The booking ticket the clinic sends to the patient: a real image, drawn
/// here so it needs no screenshot of the screen and no font downloads. It
/// carries the clinic name, the booking reference, the day and the time.
Future<Uint8List> buildTicketPng(Booking b, ClinicInfo c) async {
  const w = 1080.0;
  const h = 1440.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final rect = Rect.fromLTWH(0, 0, w, h);

  // Paper.
  canvas.drawRect(rect, Paint()..color = Pal.cream);

  // The card.
  const inset = 48.0;
  final card = RRect.fromRectAndRadius(
    Rect.fromLTWH(inset, inset, w - inset * 2, h - inset * 2),
    const Radius.circular(44),
  );
  canvas.drawRRect(card, Paint()..color = Colors.white);
  canvas.drawRRect(
    card,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Pal.line,
  );

  canvas.save();
  canvas.clipRRect(card);

  // Green header with the clinic and its mark.
  const headerH = 400.0;
  canvas.drawRect(const Rect.fromLTWH(inset, inset, w - inset * 2, headerH), Paint()..color = Pal.green);

  final logo = await _logo();
  if (logo != null) {
    final side = 148.0;
    final r = Rect.fromLTWH((w - side) / 2, inset + 40, side, side);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(r, const Radius.circular(32)));
    canvas.drawImageRect(
      logo,
      Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
      r,
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
  }

  _text(canvas, c.name, size: 48, color: Colors.white, weight: FontWeight.w700, top: inset + 204, width: w - inset * 2);
  _text(canvas, c.doctor, size: 30, color: Colors.white.withValues(alpha: 0.92), weight: FontWeight.w500, top: inset + 268, width: w - inset * 2);
  _text(canvas, 'تأكيد موعد', size: 28, color: Colors.white.withValues(alpha: 0.75), weight: FontWeight.w500, top: inset + 322, width: w - inset * 2);

  // The booking reference, the point of the whole card.
  _text(canvas, 'رقم الحجز', size: 30, color: Pal.muted, weight: FontWeight.w500, top: inset + headerH + 56, width: w - inset * 2);
  _text(canvas, b.ref, size: 104, color: Pal.green, weight: FontWeight.w700, top: inset + headerH + 104, width: w - inset * 2);

  var y = inset + headerH + 280;
  y = _row(canvas, 'اليوم', dayLabel(parseDay(b.day)), y, w);
  y = _row(canvas, 'الساعة', b.time.isEmpty ? 'قائمة انتظار' : timeLabel(b.time), y, w);
  y = _row(canvas, 'الزيارة', b.visitTypeName, y, w);
  y = _row(canvas, 'الاسم', b.patientName, y, w);

  // Footer: how to reach the clinic.
  final footer = Rect.fromLTWH(inset, h - inset - 190, w - inset * 2, 190);
  canvas.drawRect(footer, Paint()..color = Pal.creamDeep);
  _text(canvas, c.phone1, size: 34, color: Pal.ink, weight: FontWeight.w700, top: footer.top + 34, width: w - inset * 2);
  _text(canvas, c.address, size: 24, color: Pal.muted, weight: FontWeight.w500, top: footer.top + 92, width: w - inset * 2, maxLines: 2);
  _text(canvas, 'برجاء الحضور قبل الموعد بعشر دقائق', size: 22, color: Pal.muted, weight: FontWeight.w500, top: footer.top + 148, width: w - inset * 2);

  canvas.restore();

  final picture = recorder.endRecording();
  final image = await picture.toImage(w.toInt(), h.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  return data!.buffer.asUint8List();
}

/// The clinic mark, drawn on the card. Null when the asset is missing, so the
/// card still goes out rather than failing.
Future<ui.Image?> _logo() async {
  try {
    final data = await rootBundle.load('assets/icon/logo_mark.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}

/// One label/value line of the ticket, drawn right-to-left.
double _row(Canvas canvas, String label, String value, double top, double w) {
  const inset = 48.0;
  final labelPainter = _painter(label, size: 30, color: Pal.muted, weight: FontWeight.w500, maxWidth: 240);
  labelPainter.paint(canvas, Offset(inset + 60, top + 8));
  final valuePainter = _painter(value, size: 38, color: Pal.ink, weight: FontWeight.w700, maxWidth: w - inset * 2 - 360);
  valuePainter.paint(canvas, Offset(inset + 320, top));
  // A hair line under each row keeps the values easy to follow.
  canvas.drawRect(
    Rect.fromLTWH(inset + 60, top + 66, w - inset * 2 - 120, 2),
    Paint()..color = Pal.line,
  );
  return top + 96;
}

void _text(
  Canvas canvas,
  String text, {
  required double size,
  required Color color,
  required double top,
  required double width,
  FontWeight weight = FontWeight.w500,
  int maxLines = 1,
}) {
  final painter = _painter(text, size: size, color: color, weight: weight, maxWidth: width, maxLines: maxLines);
  final left = (1080 - painter.width) / 2;
  painter.paint(canvas, Offset(left, top));
}

TextPainter _painter(
  String text, {
  required double size,
  required Color color,
  required FontWeight weight,
  required double maxWidth,
  int maxLines = 1,
}) =>
    TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: size,
          color: color,
          fontWeight: weight,
          height: 1.35,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      maxLines: maxLines,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
