import 'package:flutter/material.dart';

/// Direction D: cream paper, one deep green accent, large Arabic type,
/// one clear action per card.
class Pal {
  static const cream = Color(0xFFF6F6F1);
  static const creamDeep = Color(0xFFEFEFE6);
  static const card = Colors.white;
  static const green = Color(0xFF14603F);
  static const greenDark = Color(0xFF0E4630);
  static const greenSoft = Color(0xFFE8F1EB);
  static const ink = Color(0xFF17211C);
  static const muted = Color(0xFF7C857D);
  static const line = Color(0xFFE4E4DA);
  static const amber = Color(0xFFB7791F);
  static const amberSoft = Color(0xFFFBF1DE);
  static const red = Color(0xFFB03A2E);
  static const redSoft = Color(0xFFFBEAE7);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    fontFamily: 'Tajawal',
    scaffoldBackgroundColor: Pal.cream,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Pal.green,
      primary: Pal.green,
      surface: Pal.card,
      brightness: Brightness.light,
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: Pal.ink, displayColor: Pal.ink),
    appBarTheme: const AppBarTheme(
      backgroundColor: Pal.cream,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: Pal.ink),
      titleTextStyle: TextStyle(fontFamily: 'Tajawal', fontSize: 20, fontWeight: FontWeight.w700, color: Pal.ink),
    ),
    dividerTheme: const DividerThemeData(color: Pal.line, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: const TextStyle(color: Pal.muted, fontFamily: 'Tajawal'),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Pal.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Pal.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Pal.green, width: 1.6)),
    ),
    snackBarTheme: const SnackBarThemeData(backgroundColor: Pal.ink, behavior: SnackBarBehavior.floating),
  );
}

class Txt {
  static const h1 = TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.25, color: Pal.ink);
  static const h2 = TextStyle(fontSize: 21, fontWeight: FontWeight.w700, height: 1.3, color: Pal.ink);
  static const h3 = TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.3, color: Pal.ink);
  static const body = TextStyle(fontSize: 15, height: 1.6, color: Pal.ink);
  static const small = TextStyle(fontSize: 13, height: 1.5, color: Pal.muted);
  static const tiny = TextStyle(fontSize: 11.5, height: 1.4, color: Pal.muted);
  static const num = TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Pal.ink);
}
