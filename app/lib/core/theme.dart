import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class SafarColors {
  static const teal = Color(0xFF0E7C66);
  static const tealDark = Color(0xFF075E4D);
  static const coral = Color(0xFFFF6B4A);
  static const sand = Color(0xFFFBF7F1);
  static const card = Colors.white;
  static const ink = Color(0xFF1D2A2F);
  static const muted = Color(0xFF6B7A80);
  static const line = Color(0xFFE8E2D9);

  static const dayColors = [
    Color(0xFF0E7C66),
    Color(0xFFFF6B4A),
    Color(0xFF3D5AFE),
    Color(0xFFB8860B),
    Color(0xFF8E24AA),
    Color(0xFF00838F),
    Color(0xFFD81B60),
  ];

  static Color forDay(int day) => dayColors[(day - 1).abs() % dayColors.length];
}

TextStyle displayFont({double size = 28, FontWeight weight = FontWeight.w700, Color color = SafarColors.ink}) =>
    GoogleFonts.playfairDisplay(fontSize: size, fontWeight: weight, color: color, height: 1.15);

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: SafarColors.teal,
      primary: SafarColors.teal,
      secondary: SafarColors.coral,
      surface: SafarColors.sand,
    ),
    scaffoldBackgroundColor: SafarColors.sand,
  );
  final text = GoogleFonts.interTextTheme(base.textTheme).apply(
    bodyColor: SafarColors.ink,
    displayColor: SafarColors.ink,
  );
  return base.copyWith(
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: SafarColors.sand,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: displayFont(size: 22),
      foregroundColor: SafarColors.ink,
    ),
    cardTheme: CardThemeData(
      color: SafarColors.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: SafarColors.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: SafarColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: SafarColors.line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      side: const BorderSide(color: SafarColors.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: SafarColors.teal.withValues(alpha: 0.12),
      surfaceTintColor: Colors.transparent,
    ),
  );
}
